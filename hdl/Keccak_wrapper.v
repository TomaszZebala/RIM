`timescale 1ns / 1ps
module Keccak_wrapper (
    // Do aclk i aresetn dodano parametry zgodnie z UG994. Oznaczają, że sygnały m_axis i s_axis należą do domeny zegara aclk i aresetn jest ich resetem i jest aktywny nisko
    (* X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF s_axis:m_axis, ASSOCIATED_RESET aresetn" *)
    input  wire aclk,
    (* X_INTERFACE_PARAMETER = "POLARITY ACTIVE_LOW" *)
    input  wire aresetn,
    input  wire s_axis_tvalid,
    input  wire [7:0] s_axis_tkeep, 
    input  wire s_axis_tlast,
    input  wire [63:0] s_axis_tdata,
    output wire s_axis_tready,

    output wire [63:0] m_axis_tdata,
    input  wire m_axis_tready,
    output wire m_axis_tvalid,
    output wire m_axis_tlast,
    output wire [7:0] m_axis_tkeep
);

// Sygnał keep dla wyjścia, w tym przypadku ustawiony na stałe na 8'hFF, ponieważ SHAKE zawsze zwraca pełne słowa
assign m_axis_tkeep = 8'hFF;

Keccak1600 keccak_inst (
    .aclk(aclk),
    .aresetn(aresetn),
    .s_axis_tvalid(s_axis_tvalid),
    .s_axis_tkeep(s_axis_tkeep),
    .s_axis_tlast(s_axis_tlast),
    .s_axis_tdata(s_axis_tdata),
    .s_axis_tready(s_axis_tready),
    .m_axis_tdata(m_axis_tdata),
    .m_axis_tready(m_axis_tready),
    .m_axis_tvalid(m_axis_tvalid),
    .m_axis_tlast(m_axis_tlast)
);

endmodule
