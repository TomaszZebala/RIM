`timescale 1ns / 1ps

module Keccak1600 (
    input  wire aclk,
    input  wire aresetn,
    input  wire s_axis_tvalid,
    input  wire [7:0] s_axis_tkeep, // Sygnał informujący moduł ile bajtów należy odczytać w ostatniej wiadomości
    input  wire s_axis_tlast,
    input  wire [63:0] s_axis_tdata,
    output wire s_axis_tready,

    output wire [63:0] m_axis_tdata,
    input  wire m_axis_tready,
    output wire m_axis_tvalid,
    output wire m_axis_tlast
);

/*
    Zadeklarowane stałe jako parametry
*/

localparam bit [5:0] RHO [0:4][0:4] = '{
    '{ 6'd0,  6'd1,  6'd62, 6'd28, 6'd27 },
    '{ 6'd36, 6'd44, 6'd6,  6'd55, 6'd20 },
    '{ 6'd3,  6'd10, 6'd43, 6'd25, 6'd39 },
    '{ 6'd41, 6'd45, 6'd15, 6'd21, 6'd8  },
    '{ 6'd18, 6'd2,  6'd61, 6'd56, 6'd14 }
};

localparam bit [63:0] RC [0:23] = '{
    64'h0000000000000001,
    64'h0000000000008082,
    64'h800000000000808A,
    64'h8000000080008000,
    64'h000000000000808B,
    64'h0000000080000001,
    64'h8000000080008081,
    64'h8000000000008009,
    64'h000000000000008A,
    64'h0000000000000088,
    64'h0000000080008009,
    64'h000000008000000A,
    64'h000000008000808B,
    64'h800000000000008B,
    64'h8000000000008089,
    64'h8000000000008003,
    64'h8000000000008002,
    64'h8000000000000080,
    64'h000000000000800A,
    64'h800000008000000A,
    64'h8000000080008081,
    64'h8000000000008080,
    64'h0000000080000001,
    64'h8000000080008008
};

/*
    Poszczególne stany i rejestry
*/

localparam IDLE = 0, ABSORB = 1, PAD = 2, ROUNDS = 3, SQUEEZE = 4;
reg [3:0]  state;

reg [63:0] lines [0:24] = '{default: 64'b0}; // rejestry przechowujące dane

// Rejestry pomocniczne
reg [63:0] theta_lines [0:24],  iota_lines [0:24];
reg [63:0] C_lines [0:4], D_lines [0:4], B_lines [0:4][0:4], chi_lines [0:4][0:4];

// Rejestry pomocnicze do fsm
reg [7:0]  keep_bytes;
reg [5:0]  input_index, input_max_index, rounds;
reg [63:0] padding_mask;
reg [5:0]  target_index;
reg [15:0] squeeze_len;

wire [3:0] keep_bytes_numeric;

reg padding_added; // Zmienna informująca czy dodano padding
reg squeeze_active; // Zmienna przechowująca informację o tym czy algorytm znajduje się w stanie squeeze czy absorb

reg [15:0] out_len_q;      // zadana liczba slow wyjsciowych (L z naglowka)

// Funkcja pomocnicza
function automatic [63:0] rot64(input [63:0] val, input [5:0] r);
    rot64 = (r == 0) ? val : ((val << r) | (val >> (64 - r)));
endfunction

/*
    Logika wyboru maski paddingu
*/

assign keep_bytes_numeric = keep_bytes[7] + keep_bytes[6] + keep_bytes[5] + keep_bytes[4] + keep_bytes[3] + keep_bytes[2] + keep_bytes[1] + keep_bytes[0];

always@(*) begin
    if(keep_bytes != 8'hFF) begin
        padding_mask = 64'h1F << (keep_bytes_numeric * 8);
        target_index = input_index - 1;
    end else begin
        padding_mask = {56'd0, 8'h1F};
        target_index = input_index;
    end
end

/*
    Wszystkie kroki zostały zaimplementowane w logice kombinacyjnej, żeby mogły zostać wykonane w jednej rundzie
*/

always@(*) begin : keccak_round
    integer index, index_y;
    // Theta
    for (index = 0; index < 5; index = index + 1) begin
        C_lines[index] = lines[index] ^ lines[index + 5] ^ lines[index + 10] ^ lines[index + 15] ^ lines[index + 20];
    end

    for (index = 0; index < 5; index = index + 1) begin
        D_lines[index] = C_lines[(index + 4)% 5] ^ {C_lines[(index + 1)% 5][62:0], C_lines[(index + 1)% 5][63]};
    end

    for (index = 0; index < 25; index = index + 1) begin
        theta_lines[index] = lines[index] ^ D_lines[index%5];
    end

    // Rho i Pi
    for (index = 0; index < 5; index = index + 1) begin
        for (index_y = 0; index_y < 5; index_y = index_y + 1) begin
            B_lines[index_y][(2*index+3*index_y)%5] =  rot64(theta_lines[index + 5*index_y], RHO[index_y][index]);
        end
    end

    // Chi
    for (index = 0; index < 5; index = index + 1) begin
        for (index_y = 0; index_y < 5; index_y = index_y + 1) begin
            chi_lines[index][index_y] =  B_lines[index][index_y] ^ ((~B_lines[(index+1)%5][index_y]) & B_lines[(index+2)%5][index_y]);
        end
    end

    // Iota
    for (index = 0; index < 5; index = index + 1) begin
        for (index_y = 0; index_y < 5; index_y = index_y + 1) begin
                iota_lines[index + 5 * index_y] = chi_lines[index][index_y];
        end
    end

    iota_lines[0] = chi_lines[0][0] ^ RC[rounds];

end

wire [63:0] keep_mask = { {8{s_axis_tkeep[7]}}, {8{s_axis_tkeep[6]}}, {8{s_axis_tkeep[5]}}, {8{s_axis_tkeep[4]}},
                          {8{s_axis_tkeep[3]}}, {8{s_axis_tkeep[2]}}, {8{s_axis_tkeep[1]}}, {8{s_axis_tkeep[0]}} };
wire [63:0] data_masked = s_axis_tlast ? (s_axis_tdata & keep_mask) : s_axis_tdata;

/*
    Konfiguracja kontrolnych sygnałów wyjściowych
*/
assign m_axis_tlast = (state == SQUEEZE && (squeeze_len + 1 == out_len_q));
assign s_axis_tready = (state ==  IDLE) || (state == ABSORB);
assign m_axis_tvalid = (state == SQUEEZE);
assign m_axis_tdata  = lines[input_index];

/*
    FSM
*/

always_ff @(posedge aclk) begin
    if (!aresetn) begin
        padding_added   <=  1'b0;
        squeeze_active  <=  1'b0;
        rounds          <=  6'b0;
        input_index     <=  6'b0;
        input_max_index <=  6'b0;
        keep_bytes      <=  8'b0;
        state           <=  IDLE;
        squeeze_len     <=  16'b0;
        lines           <= '{default: 64'b0};
    end else begin
        case (state)

            IDLE: begin
                /*
                    Obsługa nagłówka
                    +-+-+-+-+-+-+-+-+-+-+-+-+-+
                    |  L  |M|       PAD       |
                    +-+-+-+-+-+-+-+-+-+-+-+-+-+

                    L - Długość danych na wyjściu w 64 bitowych słowach - 16 bitów
                    M - Bit regulujący, czy moduł ma działać w trybie SHAKE128 (domyślnie SHAKE256)
                    PAD - Wyzerowane
                */
                if (s_axis_tvalid && s_axis_tready) begin
                    out_len_q       <= s_axis_tdata[15:0];
                    input_max_index <= s_axis_tdata[16] ? 20 : 16;
                    lines           <= '{default: 64'b0};        
                    input_index     <= 0;
                    squeeze_len     <= 0;
                    padding_added   <= 1'b0;
                    if (s_axis_tlast) begin
                        if (s_axis_tdata[15:0]==16'd0)
                            state <= IDLE;
                        else begin
                        squeeze_active <= 1'b1;
                        keep_bytes     <= 8'hFF;
                        state          <= PAD;
                        end
                    end else begin
                        squeeze_active <= 1'b0;
                        state          <= ABSORB;
                    end
                end
            end

            ABSORB: begin 
                if (s_axis_tvalid && s_axis_tready) begin
                    lines[input_index] <= data_masked ^ lines[input_index];   
                    input_index         <=  input_index + 1;
                    state <= (s_axis_tlast) ? PAD :
                           (input_index == input_max_index) ? ROUNDS : ABSORB;
                    if (s_axis_tlast) begin
                        squeeze_active <= 1'b1;
                        keep_bytes     <= s_axis_tkeep;
                    end
                end
            end

            ROUNDS: begin
                if (rounds < 24) begin
                    lines <= iota_lines;
                    rounds <= rounds + 1;
                    if (rounds == 23) begin
                        rounds      <= 0;
                        input_index <= 0;
                        state <= (padding_added)?SQUEEZE:
                                (squeeze_active)?PAD:ABSORB;
                    end
                end
            end

            PAD: begin
                if (out_len_q == 16'd0)
                    state <= IDLE;   
                else if (keep_bytes == 8'hFF && target_index > input_max_index)
                    state <= ROUNDS;
                else begin
                    input_index  <= 0;
                    if (target_index != input_max_index) begin
                        lines[target_index] <= lines[target_index] ^ padding_mask;
                        lines[input_max_index] <= lines[input_max_index] ^ {8'h80, 56'd0};
                    end else begin
                        lines[target_index] <= lines[target_index] ^ padding_mask ^ {8'h80, 56'd0};
                    end
                    padding_added <= 1'b1;
                    state <= ROUNDS;
                end
            end

            SQUEEZE: begin
                if (m_axis_tready && m_axis_tvalid) begin
                input_index <= input_index + 1;
                squeeze_len <= squeeze_len + 1;
                if (squeeze_len + 1 == out_len_q) begin
                    state <= IDLE;
                end else if (input_index == input_max_index) 
                    state <= ROUNDS;
                    
                end
            end
        endcase

    end
end

endmodule 