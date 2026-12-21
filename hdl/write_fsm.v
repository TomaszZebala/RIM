// write_fsm.v
// AXI-Stream slave 64-bit (wynik modulu SHAKE) -> BRAM_OUT port A.
// Po impulsie START zapisuje kolejne slowa od adresu 0, liczy je i po slowie
// z tlast ustawia status_done. Slowa ponad pojemnosc BRAM_OUT (DEPTH) nie sa
// zapisywane, a ustawiana jest flaga overflow.
// stu_tready = 1 zawsze (wyjscie modulu SHAKE nie jest wstrzymywane).
// stu_tkeep nie jest uzywany: modul SHAKE zawsze wysyla pelne slowa.

module write_fsm #(
    parameter integer ADDR_W = 10,              // adres slowa 64-bit w BRAM_OUT
    parameter integer DEPTH  = (1 << ADDR_W)    // 1024 slowa
)(
    input  wire clk, resetn,
    input  wire start_pulse,
    // AXI-Stream od modulu SHAKE
    input  wire [63:0] stu_tdata,
    input  wire [7:0]  stu_tkeep,
    input  wire        stu_tvalid,
    output wire        stu_tready,
    input  wire        stu_tlast,
    // status
    output reg               status_done,
    output reg               overflow,
    output reg  [11:0]       out_count,          // liczba zapisanych slow 64-bit
    // port A BRAM_OUT
    output reg  [ADDR_W-1:0] bram_addr_a,
    output reg  [63:0]       bram_din_a,
    output reg               bram_we_a,
    output reg               bram_en_a
);
    localparam S_IDLE = 2'd0, S_WRITE = 2'd1, S_DONE = 2'd2;
    reg [1:0]      state;
    reg [ADDR_W:0] cnt;      // o 1 bit szerszy niz adres, zeby wykryc przepelnienie

    assign stu_tready = 1'b1;

    always @(posedge clk) begin
        if (!resetn) begin
            state <= S_IDLE; cnt <= 0; status_done <= 1'b0; overflow <= 1'b0; out_count <= 12'd0;
            bram_addr_a <= 0; bram_din_a <= 64'd0; bram_we_a <= 1'b0; bram_en_a <= 1'b0;
        end else begin
            bram_we_a <= 1'b0;
            bram_en_a <= 1'b0;
            case (state)
            S_IDLE: begin
                if (start_pulse) begin
                    cnt <= 0; status_done <= 1'b0; overflow <= 1'b0; out_count <= 12'd0;
                    state <= S_WRITE;
                end
            end
            S_WRITE: begin
                if (stu_tvalid) begin
                    if (cnt < DEPTH) begin
                        bram_addr_a <= cnt[ADDR_W-1:0];
                        bram_din_a  <= stu_tdata;
                        bram_we_a   <= 1'b1;
                        bram_en_a   <= 1'b1;
                        cnt         <= cnt + 1'b1;
                        out_count   <= cnt + 1'b1;
                    end else begin
                        overflow <= 1'b1;
                    end
                    if (stu_tlast) state <= S_DONE;
                end
            end
            S_DONE: begin
                status_done <= 1'b1;
                state       <= S_IDLE;
            end
            default: state <= S_IDLE;
            endcase
        end
    end
endmodule
