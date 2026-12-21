`timescale 1ns / 1ps
// Testbench calej czesci PL (polaczenia jak w bd/rim_proj_hw.tcl):
//   AXI-Lite -> axis_ctrl / BRAM_IN -> bram_axis_reader -> Keccak_wrapper
//            -> write_fsm -> BRAM_OUT -> AXI-Lite   (sciezka danych 64 bit)
// Dla kazdej ramki z vectors.hex: zapis do BRAM_IN, COUNT, START, czekanie na
// done, sprawdzenie out_count i odczyt wyniku z BRAM_OUT - tak jak robi to PS.
module tb_system;
    logic clk = 0, resetn = 0;
    always #10 clk = ~clk;   // 50 MHz

    // ---------------- wspolna magistrala AXI-Lite (adres bajtowy) -----------
    localparam int SEL_CTRL = 0, SEL_IN = 1, SEL_OUT = 2;
    logic [31:0] awaddr, araddr, wdata;
    logic        awvalid [3], wvalid [3], arvalid [3];
    wire         awready [3], wready [3], bvalid [3], arready [3], rvalid [3];
    wire  [31:0] rdata   [3];
    logic        bready = 1, rready = 1;
    initial for (int i = 0; i < 3; i++) begin awvalid[i] = 0; wvalid[i] = 0; arvalid[i] = 0; end

    // ---------------- sygnaly PL ----------------
    wire        start_pulse, running, done, overflow;
    wire [24:0] count;
    wire [11:0] out_count;
    wire        enb;   wire [9:0] addrb;  wire [63:0] doutb;
    wire [63:0] r_tdata, s_tdata;  wire [7:0] r_tkeep, s_tkeep;
    wire        r_tvalid, r_tready, r_tlast, s_tvalid, s_tready, s_tlast;
    wire        bram_en, bram_we;  wire [9:0] bram_addr;  wire [63:0] bram_din;

    axis_ctrl_v3_0 ctrl (
        .start_pulse(start_pulse), .count(count), .status_running(running),
        .status_done(done), .overflow(overflow), .out_count(out_count),
        .s00_axi_aclk(clk), .s00_axi_aresetn(resetn),
        .s00_axi_awaddr(awaddr[3:0]), .s00_axi_awprot(3'b0), .s00_axi_awvalid(awvalid[0]), .s00_axi_awready(awready[0]),
        .s00_axi_wdata(wdata), .s00_axi_wstrb(4'hF), .s00_axi_wvalid(wvalid[0]), .s00_axi_wready(wready[0]),
        .s00_axi_bresp(), .s00_axi_bvalid(bvalid[0]), .s00_axi_bready(bready),
        .s00_axi_araddr(araddr[3:0]), .s00_axi_arprot(3'b0), .s00_axi_arvalid(arvalid[0]), .s00_axi_arready(arready[0]),
        .s00_axi_rdata(rdata[0]), .s00_axi_rresp(), .s00_axi_rvalid(rvalid[0]), .s00_axi_rready(rready));

    bram_axil_in bin (
        .S_AXI_ACLK(clk), .S_AXI_ARESETN(resetn),
        .S_AXI_AWADDR(awaddr[12:0]), .S_AXI_AWPROT(3'b0), .S_AXI_AWVALID(awvalid[1]), .S_AXI_AWREADY(awready[1]),
        .S_AXI_WDATA(wdata), .S_AXI_WSTRB(4'hF), .S_AXI_WVALID(wvalid[1]), .S_AXI_WREADY(wready[1]),
        .S_AXI_BRESP(), .S_AXI_BVALID(bvalid[1]), .S_AXI_BREADY(bready),
        .S_AXI_ARADDR(araddr[12:0]), .S_AXI_ARPROT(3'b0), .S_AXI_ARVALID(arvalid[1]), .S_AXI_ARREADY(arready[1]),
        .S_AXI_RDATA(rdata[1]), .S_AXI_RRESP(), .S_AXI_RVALID(rvalid[1]), .S_AXI_RREADY(rready),
        .enb(enb), .addrb(addrb), .doutb(doutb));

    bram_axis_reader rd (
        .clk(clk), .rst_n(resetn), .start(start_pulse), .count(count),
        .enb(enb), .addrb(addrb), .doutb(doutb),
        .m_tdata(r_tdata), .m_tkeep(r_tkeep), .m_tvalid(r_tvalid), .m_tlast(r_tlast), .m_tready(r_tready), .busy(running));

    Keccak_wrapper keccak (
        .aclk(clk), .aresetn(resetn),
        .s_axis_tvalid(r_tvalid), .s_axis_tkeep(r_tkeep), .s_axis_tlast(r_tlast), .s_axis_tdata(r_tdata), .s_axis_tready(r_tready),
        .m_axis_tdata(s_tdata), .m_axis_tready(s_tready), .m_axis_tvalid(s_tvalid), .m_axis_tlast(s_tlast), .m_axis_tkeep(s_tkeep));

    write_fsm wr (
        .clk(clk), .resetn(resetn), .start_pulse(start_pulse),
        .stu_tdata(s_tdata), .stu_tkeep(s_tkeep), .stu_tvalid(s_tvalid), .stu_tready(s_tready), .stu_tlast(s_tlast),
        .status_done(done), .overflow(overflow), .out_count(out_count),
        .bram_addr_a(bram_addr), .bram_din_a(bram_din), .bram_we_a(bram_we), .bram_en_a(bram_en));

    bram_axil_out bout (
        .S_AXI_ACLK(clk), .S_AXI_ARESETN(resetn),
        .S_AXI_AWADDR(awaddr[12:0]), .S_AXI_AWPROT(3'b0), .S_AXI_AWVALID(awvalid[2]), .S_AXI_AWREADY(awready[2]),
        .S_AXI_WDATA(wdata), .S_AXI_WSTRB(4'hF), .S_AXI_WVALID(wvalid[2]), .S_AXI_WREADY(wready[2]),
        .S_AXI_BRESP(), .S_AXI_BVALID(bvalid[2]), .S_AXI_BREADY(bready),
        .S_AXI_ARADDR(araddr[12:0]), .S_AXI_ARPROT(3'b0), .S_AXI_ARVALID(arvalid[2]), .S_AXI_ARREADY(arready[2]),
        .S_AXI_RDATA(rdata[2]), .S_AXI_RRESP(), .S_AXI_RVALID(rvalid[2]), .S_AXI_RREADY(rready),
        .ena(bram_en), .wea(bram_we), .addra(bram_addr), .dina(bram_din));

    // ---------------- pomiar: takty od START do done ----------------
    longint cyc = 0, t_start = 0, t_done = 0;
    always @(posedge clk) begin
        cyc <= cyc + 1;
        if (start_pulse) t_start <= cyc;
        if (wr.state == 2'd2) t_done <= cyc + 1;      // S_DONE -> done w nastepnym takcie
    end

    // ---------------- AXI-Lite master ----------------
    task automatic axil_write(int sel, logic [31:0] addr, logic [31:0] data);
        bit aw_done = 0, w_done = 0;
        awaddr <= addr; wdata <= data; awvalid[sel] <= 1; wvalid[sel] <= 1;
        while (!(aw_done && w_done)) begin
            @(posedge clk);
            if (awvalid[sel] && awready[sel]) begin awvalid[sel] <= 0; aw_done = 1; end
            if (wvalid[sel]  && wready[sel])  begin wvalid[sel]  <= 0; w_done  = 1; end
        end
        while (!bvalid[sel]) @(posedge clk);
        @(posedge clk);
    endtask

    task automatic axil_read(int sel, logic [31:0] addr, output logic [31:0] data);
        araddr <= addr; arvalid[sel] <= 1;
        do @(posedge clk); while (!arready[sel]);
        arvalid[sel] <= 0;
        while (!rvalid[sel]) @(posedge clk);
        data = rdata[sel];
        @(posedge clk);
    endtask

    // ---------------- testy ----------------
    logic [63:0] mem [0:100000];
    int errors = 0, ntests, ptr;

    initial begin
        logic [31:0] st, w, id;
        $readmemh("vectors.hex", mem);
        ntests = mem[0]; ptr = 1;
        repeat (5) @(posedge clk); resetn <= 1; repeat (2) @(posedge clk);

        axil_read(SEL_CTRL, 32'hC, id);
        if (id !== 32'hC0FFEE04) begin $display("ID = %08h", id); errors++; end

        for (int t = 0; t < ntests; t++) begin
            automatic int nb = mem[ptr], nin = mem[ptr + 1], inb = ptr + 2;
            automatic int nout = mem[inb + nin], outb = inb + nin + 1;
            automatic int to = 0;
            ptr = outb + nout;
            // PS zapisuje ramke jako ciag slow 32-bit (bajty little-endian)
            for (int k = 0; k < (nb + 3) / 4; k++)
                axil_write(SEL_IN, k * 4, mem[inb + k / 2][32 * (k % 2) +: 32]);
            axil_write(SEL_CTRL, 32'h4, nb);                 // COUNT w bajtach
            axil_write(SEL_CTRL, 32'h0, 1);
            do begin
                axil_read(SEL_CTRL, 32'h8, st);
                if (++to > 20000) begin $display("TEST %0d: brak done", t); errors++; break; end
            end while (!st[1]);
            if (st[15:4] !== nout[11:0]) begin
                $display("TEST %0d: out_count = %0d, oczekiwano %0d", t, st[15:4], nout); errors++;
            end
            $display("TEST %0d: %0d B -> %0d slow, %0d taktow START->done", t, nb, nout, t_done - t_start);
            if (st[2]) begin $display("TEST %0d: overflow", t); errors++; end
            for (int k = 0; k < 2 * nout; k++) begin
                axil_read(SEL_OUT, k * 4, w);
                if (w !== mem[outb + k / 2][32 * (k % 2) +: 32]) begin
                    if (errors < 20) $display("TEST %0d: slowo %0d = %08h", t, k, w);
                    errors++;
                end
            end
        end
        if (errors == 0) $display("PASS: system, %0d ramek OK", ntests);
        else             $display("FAIL: %0d bledow", errors);
        $finish;
    end
endmodule
