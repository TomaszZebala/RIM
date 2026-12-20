`timescale 1ns / 1ps
// Testbench student_block (SHAKE): ramki z vectors.hex, losowe przerwy na
// wejsciu i losowe m_axis_tready (gdy RANDOM_READY=1), porownanie z hashlib.
module tb_student_block #(parameter int RANDOM_READY = 1);
    logic clk = 0, resetn = 0;
    always #10 clk = ~clk;   // 50 MHz

    logic [15:0] s_tdata;  logic s_tvalid = 0, s_tlast = 0; wire s_tready;
    wire  [15:0] m_tdata;  wire  m_tvalid, m_tlast;        logic m_tready = 1;

    student_block dut (
        .clk(clk), .resetn(resetn),
        .s_axis_tdata(s_tdata), .s_axis_tvalid(s_tvalid), .s_axis_tready(s_tready), .s_axis_tlast(s_tlast),
        .m_axis_tdata(m_tdata), .m_axis_tvalid(m_tvalid), .m_axis_tready(m_tready), .m_axis_tlast(m_tlast));

    logic [31:0] mem [0:200000];
    int errors = 0, ntests, ptr;

    always @(posedge clk) if (RANDOM_READY) m_tready <= ($urandom % 4) != 0;

    task automatic send(int base, int n);
        for (int i = 0; i < n; i++) begin
            while (RANDOM_READY && ($urandom % 5) == 0) @(posedge clk);
            s_tdata <= mem[base + i][15:0]; s_tlast <= (i == n - 1); s_tvalid <= 1;
            do @(posedge clk); while (!s_tready);
            s_tvalid <= 0; s_tlast <= 0;
        end
    endtask

    task automatic recv(int t, int base, int n);
        int k = 0, cyc = 0;
        while (k < n) begin
            @(posedge clk);
            if (++cyc > 2000000) begin $display("TEST %0d: TIMEOUT", t); errors++; return; end
            if (m_tvalid && m_tready) begin
                if (m_tdata !== mem[base + k][15:0]) begin
                    if (errors < 20) $display("TEST %0d: probka %0d = %04h, oczekiwano %04h", t, k, m_tdata, mem[base + k][15:0]);
                    errors++;
                end
                if (m_tlast !== (k == n - 1)) begin
                    $display("TEST %0d: tlast=%0b na probce %0d/%0d", t, m_tlast, k, n); errors++;
                end
                k++;
            end
        end
    endtask

    initial begin
        $readmemh("vectors.hex", mem);
        ntests = mem[0]; ptr = 1;
        repeat (5) @(posedge clk); resetn <= 1; @(posedge clk);
        for (int t = 0; t < ntests; t++) begin
            automatic int nin = mem[ptr], inb = ptr + 1, nout = mem[ptr + 1 + nin], outb = ptr + 2 + nin;
            ptr = outb + nout;
            fork send(inb, nin); recv(t, outb, nout); join
        end
        repeat (10) @(posedge clk);
        if (m_tvalid) begin $display("Nadmiarowe dane na wyjsciu"); errors++; end
        if (errors == 0) $display("PASS: %0d testow OK (RANDOM_READY=%0d)", ntests, RANDOM_READY);
        else             $display("FAIL: %0d bledow", errors);
        $finish;
    end
endmodule
