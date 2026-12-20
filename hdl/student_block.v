`timescale 1ns / 1ps
// =============================================================================
//  student_block - SHAKE128 / SHAKE256 (Keccak1600) w otoczce 16-bit AXIS
//
//  Otoczka podaje i odbiera probki 16-bit, a rdzen Keccak1600 pracuje na
//  slowach 64-bit. Blok zawiera dwa przelaczniki szerokosci:
//    wejscie : 4 probki 16-bit -> 1 slowo 64-bit (mlodsza probka pierwsza)
//    wyjscie : 1 slowo 64-bit  -> 4 probki 16-bit (mlodsza probka pierwsza)
//  Dzieki temu BRAM_IN/BRAM_OUT widziane z PS to zwykly bufor bajtow
//  (little-endian), a interfejs bloku pozostaje zgodny z README otoczki.
//
//  Ramka wejsciowa (N probek, tlast na ostatniej):
//    probka 0      : L    - liczba 64-bit slow wyniku (1..1024, wynik = 4*L probek)
//    probka 1 [0]  : M    - 1 = SHAKE128, 0 = SHAKE256
//    probka 1 [1]  : ODD  - 1 = starszy bajt ostatniej probki wiadomosci nie
//                           nalezy do wiadomosci (wiadomosc o nieparzystej
//                           dlugosci w bajtach)
//    probki 2..3   : zarezerwowane (0)
//    probki 4..N-1 : wiadomosc, bajty little-endian (bajt 0 = probka[7:0])
//
//  Wyjscie: 4*L probek, tlast na ostatniej.
// =============================================================================
module student_block (
    input  wire        clk,
    input  wire        resetn,

    // ---- wejscie: ramka N probek z otoczki ----
    input  wire [15:0] s_axis_tdata,
    input  wire        s_axis_tvalid,
    output wire        s_axis_tready,
    input  wire        s_axis_tlast,

    // ---- wyjscie: wynik do write_fsm ----
    output wire [15:0] m_axis_tdata,
    output wire        m_axis_tvalid,
    input  wire        m_axis_tready,
    output wire        m_axis_tlast
);

    // -------------------------------------------------------------------------
    //  Wejscie: pakowanie 4 x 16 bit -> 64 bit
    // -------------------------------------------------------------------------
    reg  [63:0] in_word;
    reg  [1:0]  in_cnt;      // ktora probka slowa jest teraz zbierana
    reg         in_full;     // slowo gotowe, czeka na rdzen
    reg         in_last;
    reg  [7:0]  in_keep;
    reg         in_hdr;      // zbierane slowo jest naglowkiem ramki
    reg         odd_q;       // flaga ODD z naglowka biezacej ramki

    wire        k_s_tready;
    wire        s_hs = s_axis_tvalid && s_axis_tready;

    assign s_axis_tready = !in_full;

    // tkeep dla n = in_cnt+1 probek w slowie; przy ODD ostatni bajt odpada
    reg  [7:0]  keep_calc;
    always @(*) begin
        case (in_cnt)
            2'd0:    keep_calc = 8'h03;
            2'd1:    keep_calc = 8'h0F;
            2'd2:    keep_calc = 8'h3F;
            default: keep_calc = 8'hFF;
        endcase
        if (s_axis_tlast && !in_hdr && odd_q)
            keep_calc = keep_calc >> 1;
    end

    always @(posedge clk) begin
        if (!resetn) begin
            in_word <= 64'd0;
            in_cnt  <= 2'd0;
            in_full <= 1'b0;
            in_last <= 1'b0;
            in_keep <= 8'h00;
            in_hdr  <= 1'b1;
            odd_q   <= 1'b0;
        end else begin
            if (in_full && k_s_tready)
                in_full <= 1'b0;

            if (s_hs) begin
                // nowa probka; przy pierwszej probce slowa reszta jest zerowana
                if (in_cnt == 2'd0)
                    in_word <= {48'd0, s_axis_tdata};
                else
                    in_word[16*in_cnt +: 16] <= s_axis_tdata;

                if (in_hdr && in_cnt == 2'd1)
                    odd_q <= s_axis_tdata[1];

                if (in_cnt == 2'd3 || s_axis_tlast) begin
                    in_full <= 1'b1;
                    in_last <= s_axis_tlast;
                    in_keep <= keep_calc;
                    in_cnt  <= 2'd0;
                    in_hdr  <= s_axis_tlast;   // po koncu ramki znow naglowek
                end else begin
                    in_cnt  <= in_cnt + 2'd1;
                end
            end
        end
    end

    // -------------------------------------------------------------------------
    //  Rdzen SHAKE
    // -------------------------------------------------------------------------
    wire [63:0] k_m_tdata;
    wire        k_m_tvalid;
    wire        k_m_tlast;
    wire        k_m_tready;

    Keccak1600 keccak_inst (
        .aclk          (clk),
        .aresetn       (resetn),
        .s_axis_tvalid (in_full),
        .s_axis_tkeep  (in_keep),
        .s_axis_tlast  (in_last),
        .s_axis_tdata  (in_word),
        .s_axis_tready (k_s_tready),
        .m_axis_tdata  (k_m_tdata),
        .m_axis_tready (k_m_tready),
        .m_axis_tvalid (k_m_tvalid),
        .m_axis_tlast  (k_m_tlast)
    );

    // -------------------------------------------------------------------------
    //  Wyjscie: rozpakowanie 64 bit -> 4 x 16 bit
    // -------------------------------------------------------------------------
    reg  [63:0] out_word;
    reg  [1:0]  out_cnt;
    reg         out_have;
    reg         out_last;

    wire        m_hs     = m_axis_tvalid && m_axis_tready;
    wire        out_done = m_hs && (out_cnt == 2'd3);   // ostatnia probka slowa wychodzi

    assign k_m_tready    = !out_have || out_done;
    assign m_axis_tdata  = out_word[16*out_cnt +: 16];
    assign m_axis_tvalid = out_have;
    assign m_axis_tlast  = out_have && out_last && (out_cnt == 2'd3);

    always @(posedge clk) begin
        if (!resetn) begin
            out_word <= 64'd0;
            out_cnt  <= 2'd0;
            out_have <= 1'b0;
            out_last <= 1'b0;
        end else begin
            if (m_hs)
                out_cnt <= out_cnt + 2'd1;      // 3 -> 0 przez przepelnienie
            if (out_done)
                out_have <= 1'b0;
            if (k_m_tvalid && k_m_tready) begin
                out_word <= k_m_tdata;
                out_last <= k_m_tlast;
                out_have <= 1'b1;
                out_cnt  <= 2'd0;
            end
        end
    end

endmodule
