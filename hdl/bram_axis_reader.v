// bram_axis_reader.v
// BRAM_IN (port B, 64-bit) -> AXI-Stream master 64-bit z tkeep.
//
// Po impulsie start wysyla ceil(count/8) slow 64-bit, gdzie count to dlugosc
// ramki w BAJTACH (naglowek + wiadomosc). tlast jest ustawiany na ostatnim
// slowie, a tkeep tego slowa ma tyle jedynek, ile bajtow ramki w nim jest
// (pozostale slowa maja tkeep = 8'hFF).
//
// Odczyt z BRAM ma latencje 1 taktu. Dwuelementowy bufor na wyjsciu pozwala
// wysylac jedno slowo na takt, gdy odbiorca ma tready = 1.
// Jedna domena zegarowa, bez CDC.

`default_nettype none

module bram_axis_reader #(
    parameter integer ADDR_W  = 10,    // adres slowa 64-bit w BRAM_IN (1024 slowa)
    parameter integer COUNT_W = 25     // szerokosc rejestru COUNT (bajty)
)(
    input  wire                 clk,
    input  wire                 rst_n,
    input  wire                 start,
    input  wire [COUNT_W-1:0]   count,
    // port B BRAM_IN
    output wire                 enb,
    output reg  [ADDR_W-1:0]    addrb,
    input  wire [63:0]          doutb,
    // AXI-Stream master
    output wire [63:0]          m_tdata,
    output wire [7:0]           m_tkeep,
    output wire                 m_tvalid,
    output wire                 m_tlast,
    input  wire                 m_tready,
    // status
    output reg                  busy
);

    // ---- parametry biezacej ramki ----
    reg  [COUNT_W-4:0] words_left;     // slowa jeszcze do odczytania z BRAM
    reg  [7:0]         last_keep;      // tkeep ostatniego slowa

    wire [COUNT_W-4:0] n_words = count[COUNT_W-1:3] + (count[2:0] != 3'd0);

    // ---- bufor wyjsciowy: 2 slowa {last, data} ----
    reg  [64:0] fifo [0:1];
    reg         wr_ptr, rd_ptr;
    reg  [1:0]  fifo_cnt;
    reg         inflight;              // odczyt z BRAM w toku, dane w nastepnym takcie
    reg         inflight_last;

    wire pop   = m_tvalid && m_tready;
    wire issue = busy && (words_left != 0) && ((fifo_cnt + inflight - pop) < 2);

    assign enb      = issue;
    assign m_tvalid = (fifo_cnt != 2'd0);
    assign m_tdata  = fifo[rd_ptr][63:0];
    assign m_tlast  = fifo[rd_ptr][64];
    assign m_tkeep  = m_tlast ? last_keep : 8'hFF;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            busy <= 1'b0; words_left <= 0; last_keep <= 8'hFF; addrb <= 0;
            wr_ptr <= 1'b0; rd_ptr <= 1'b0; fifo_cnt <= 2'd0;
            inflight <= 1'b0; inflight_last <= 1'b0;
        end else begin
            // start nowej ramki (ignorowany w trakcie wysylania)
            if (start && !busy && (count != 0)) begin
                busy       <= 1'b1;
                words_left <= n_words;
                last_keep  <= (count[2:0] == 3'd0) ? 8'hFF : (8'hFF >> (4'd8 - count[2:0]));
                addrb      <= 0;
                wr_ptr <= 1'b0; rd_ptr <= 1'b0; fifo_cnt <= 2'd0;
            end

            // odczyt z BRAM: adres jest juz na addrb, dane beda w nastepnym takcie
            inflight <= issue;
            if (issue) begin
                inflight_last <= (words_left == 1);
                words_left    <= words_left - 1'b1;
                addrb         <= addrb + 1'b1;
            end

            // zapis do bufora danych z BRAM / odczyt z bufora
            if (inflight) begin
                fifo[wr_ptr] <= {inflight_last, doutb};
                wr_ptr       <= ~wr_ptr;
            end
            if (pop) begin
                rd_ptr <= ~rd_ptr;
                if (m_tlast) busy <= 1'b0;
            end
            fifo_cnt <= fifo_cnt + inflight - pop;
        end
    end

endmodule

`default_nettype wire
