// bram_axil_out.v
// BRAM_OUT: pamiec wyniku, DEPTH x 64 bit.
//   Port A native (PL): zapis slow 64-bit od write_fsm (ena/wea/addra/dina).
//   Port AXI-Lite (PS): odczyt 32-bit; adres bajtowy, bit [2] wybiera
//                       mlodsza (0) lub starsza (1) polowe slowa 64-bit.
//                       Zapisy z PS sa przyjmowane (zeby transakcja sie nie
//                       zawiesila), ale ignorowane.
// Jedna domena zegarowa, bez CDC.

`default_nettype none

module bram_axil_out #(
    parameter integer DEPTH  = 1024,   // liczba slow 64-bit (8 KB)
    parameter integer ADDR_W = 10      // log2(DEPTH), adres slowa 64-bit
)(
    // ---- AXI-Lite (PS) ----
    input  wire                     S_AXI_ACLK,
    input  wire                     S_AXI_ARESETN,
    input  wire [ADDR_W+3-1 : 0]    S_AXI_AWADDR,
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

    // ---- Port A native (PL): zapis od write_fsm ----
    input  wire                     ena,
    input  wire                     wea,
    input  wire [ADDR_W-1 : 0]      addra,
    input  wire [63 : 0]            dina
);

    (* ram_style = "block" *)
    reg [63:0] mem [0:DEPTH-1];

    // ---- Port A: zapis slowa wyniku ----
    always @(posedge S_AXI_ACLK) begin
        if (ena && wea) mem[addra] <= dina;
    end

    // ---- Zapis AXI-Lite: tylko odpowiedz, dane ignorowane ----
    reg aw_full, w_full;
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            S_AXI_AWREADY <= 1'b0; S_AXI_WREADY <= 1'b0;
            S_AXI_BVALID  <= 1'b0; S_AXI_BRESP  <= 2'b00;
            aw_full <= 1'b0; w_full <= 1'b0;
        end else begin
            S_AXI_AWREADY <= 1'b0;
            S_AXI_WREADY  <= 1'b0;
            if (!aw_full && S_AXI_AWVALID && !S_AXI_AWREADY) begin S_AXI_AWREADY <= 1'b1; aw_full <= 1'b1; end
            if (!w_full  && S_AXI_WVALID  && !S_AXI_WREADY)  begin S_AXI_WREADY  <= 1'b1; w_full  <= 1'b1; end
            if (aw_full && w_full && !S_AXI_BVALID) begin
                S_AXI_BVALID <= 1'b1; S_AXI_BRESP <= 2'b00;
                aw_full <= 1'b0; w_full <= 1'b0;
            end else if (S_AXI_BVALID && S_AXI_BREADY) begin
                S_AXI_BVALID <= 1'b0;
            end
        end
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

endmodule

`default_nettype wire
