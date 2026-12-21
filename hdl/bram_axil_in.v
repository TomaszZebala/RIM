// bram_axil_in.v
// BRAM_IN: pamiec ramki wejsciowej (naglowek + wiadomosc), DEPTH x 64 bit.
//   Port AXI-Lite (PS): odczyt i zapis 32-bit; adres bajtowy, bit [2] wybiera
//                       mlodsza (0) lub starsza (1) polowe slowa 64-bit.
//                       Z punktu widzenia PS pamiec jest ciaglym buforem bajtow
//                       w kolejnosci little-endian.
//   Port B native (PL): tylko odczyt przez bram_axis_reader, 64-bit,
//                       latencja 1 takt (doutb aktualizowane, gdy enb = 1).
// Jedna domena zegarowa (S_AXI_ACLK == zegar readera), bez CDC.

`default_nettype none

module bram_axil_in #(
    parameter integer DEPTH  = 1024,   // liczba slow 64-bit (8 KB)
    parameter integer ADDR_W = 10      // log2(DEPTH), adres slowa 64-bit
)(
    // ---- AXI-Lite (PS) ----
    input  wire                     S_AXI_ACLK,
    input  wire                     S_AXI_ARESETN,
    input  wire [ADDR_W+3-1 : 0]    S_AXI_AWADDR,   // bajtowy: [ADDR_W+2:3] = slowo, [2] = polowa
    input  wire [2 : 0]             S_AXI_AWPROT,
    input  wire                     S_AXI_AWVALID,
    output reg                      S_AXI_AWREADY,
    input  wire [31 : 0]            S_AXI_WDATA,
    input  wire [3 : 0]             S_AXI_WSTRB,
    input  wire                     S_AXI_WVALID,
    output reg                      S_AXI_WREADY,
    output reg  [1 : 0]             S_AXI_BRESP,
    output reg                      S_AXI_BVALID,
    input  wire                     S_AXI_BREADY,
    input  wire [ADDR_W+3-1 : 0]    S_AXI_ARADDR,
    input  wire [2 : 0]             S_AXI_ARPROT,
    input  wire                     S_AXI_ARVALID,
    output reg                      S_AXI_ARREADY,
    output reg  [31 : 0]            S_AXI_RDATA,
    output reg  [1 : 0]             S_AXI_RRESP,
    output reg                      S_AXI_RVALID,
    input  wire                     S_AXI_RREADY,

    // ---- Port B native (PL, tylko odczyt) ----
    input  wire                     enb,
    input  wire [ADDR_W-1 : 0]      addrb,
    output reg  [63 : 0]            doutb
);

    (* ram_style = "block" *)
    reg [63:0] mem [0:DEPTH-1];

    // =========================================================
    // Zapis AXI-Lite: adres i dane moga przyjsc w roznych taktach,
    // kazde jest zapamietywane osobno, zapis nastepuje, gdy sa oba.
    // =========================================================
    reg [ADDR_W:0] aw_addr;     // {slowo, polowa}
    reg            aw_full;
    reg [31:0]     w_data;
    reg [3:0]      w_strb;
    reg            w_full;

    wire do_write = aw_full && w_full && !S_AXI_BVALID;

    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            S_AXI_AWREADY <= 1'b0; S_AXI_WREADY <= 1'b0;
            aw_full <= 1'b0; w_full <= 1'b0; aw_addr <= 0; w_data <= 0; w_strb <= 0;
            S_AXI_BVALID <= 1'b0; S_AXI_BRESP <= 2'b00;
        end else begin
            S_AXI_AWREADY <= 1'b0;
            S_AXI_WREADY  <= 1'b0;

            if (!aw_full && S_AXI_AWVALID && !S_AXI_AWREADY) begin
                S_AXI_AWREADY <= 1'b1;
                aw_addr       <= S_AXI_AWADDR[ADDR_W+2:2];
                aw_full       <= 1'b1;
            end
            if (!w_full && S_AXI_WVALID && !S_AXI_WREADY) begin
                S_AXI_WREADY <= 1'b1;
                w_data       <= S_AXI_WDATA;
                w_strb       <= S_AXI_WSTRB;
                w_full       <= 1'b1;
            end

            if (do_write) begin
                aw_full      <= 1'b0;
                w_full       <= 1'b0;
                S_AXI_BVALID <= 1'b1;
                S_AXI_BRESP  <= 2'b00;
            end else if (S_AXI_BVALID && S_AXI_BREADY) begin
                S_AXI_BVALID <= 1'b0;
            end
        end
    end

    // zapis do pamieci z maska bajtow (8 bajtow slowa 64-bit),
    // dane 32-bit powielone na obie polowy, maska wybiera wlasciwa
    wire [7:0]  we_bytes = aw_addr[0] ? {w_strb, 4'b0000} : {4'b0000, w_strb};
    wire [63:0] w_data64 = {w_data, w_data};
    integer i;
    always @(posedge S_AXI_ACLK) begin
        for (i = 0; i < 8; i = i + 1)
            if (do_write && we_bytes[i]) mem[aw_addr[ADDR_W:1]][8*i +: 8] <= w_data64[8*i +: 8];
    end

    // =========================================================
    // Odczyt AXI-Lite: synchroniczny odczyt calego slowa 64-bit
    // (jeden port odczytu BRAM), wybor polowy w nastepnym takcie
    // =========================================================
    reg [ADDR_W:0] ar_addr;    // {slowo, polowa}
    reg [63:0]     rd_word;
    reg            rd_half, rd_pend;

    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            S_AXI_ARREADY <= 1'b0; ar_addr <= 0;
        end else if (!S_AXI_ARREADY && S_AXI_ARVALID && !S_AXI_RVALID && !rd_pend) begin
            S_AXI_ARREADY <= 1'b1;
            ar_addr       <= S_AXI_ARADDR[ADDR_W+2:2];
        end else begin
            S_AXI_ARREADY <= 1'b0;
        end
    end

    always @(posedge S_AXI_ACLK) begin
        if (S_AXI_ARREADY) rd_word <= mem[ar_addr[ADDR_W:1]];
    end

    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            rd_pend <= 1'b0; rd_half <= 1'b0;
            S_AXI_RVALID <= 1'b0; S_AXI_RRESP <= 2'b00; S_AXI_RDATA <= 32'd0;
        end else begin
            if (S_AXI_ARREADY) begin
                rd_pend <= 1'b1;
                rd_half <= ar_addr[0];
            end
            if (rd_pend && !S_AXI_RVALID) begin
                rd_pend      <= 1'b0;
                S_AXI_RVALID <= 1'b1;
                S_AXI_RRESP  <= 2'b00;
                S_AXI_RDATA  <= rd_half ? rd_word[63:32] : rd_word[31:0];
            end else if (S_AXI_RVALID && S_AXI_RREADY) begin
                S_AXI_RVALID <= 1'b0;
            end
        end
    end

    // =========================================================
    // Port B: odczyt przez bram_axis_reader
    // =========================================================
    always @(posedge S_AXI_ACLK) begin
        if (enb) doutb <= mem[addrb];
    end

endmodule

`default_nettype wire
