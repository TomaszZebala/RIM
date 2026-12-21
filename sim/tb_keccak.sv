`timescale 1ns / 1ps
// Testbench Keccak_wrapper (SHAKE128/256, AXI-Stream 64 bit): ramki z vectors.hex,
// losowe przerwy na wejsciu i losowe m_axis_tready (RANDOM_READY = 1),
// porownanie wyniku z hashlib.
module tb_keccak #(parameter int RANDOM_READY = 1);
    logic clk = 0, aresetn = 0;
    always #10 clk = ~clk;   // 50 MHz

    logic [63:0] s_tdata;  logic [7:0] s_tkeep;  logic s_tvalid = 0, s_tlast = 0;  wire s_tready;
    wire  [63:0] m_tdata;  wire  [7:0] m_tkeep;  wire  m_tvalid, m_tlast;           logic m_tready = 1;

    Keccak_wrapper dut (
        .aclk(clk), .aresetn(aresetn),
        .s_axis_tvalid(s_tvalid), .s_axis_tkeep(s_tkeep), .s_axis_tlast(s_tlast),
        .s_axis_tdata(s_tdata), .s_axis_tready(s_tready),
        .m_axis_tdata(m_tdata), .m_axis_tready(m_tready), .m_axis_tvalid(m_tvalid),
        .m_axis_tlast(m_tlast), .m_axis_tkeep(m_tkeep));

    logic [63:0] mem [0:100000];
    int errors = 0, ntests, ptr;

    always @(posedge clk) if (RANDOM_READY) m_tready <= ($urandom % 4) != 0;

    task automatic send(int base, int nwords, int nbytes);
        for (int i = 0; i < nwords; i++) begin
            while (RANDOM_READY && ($urandom % 5) == 0) @(posedge clk);
            s_tdata  <= mem[base + i];
            s_tlast  <= (i == nwords - 1);
            s_tkeep  <= (i == nwords - 1 && nbytes % 8 != 0) ? 8'hFF >> (8 - nbytes % 8) : 8'hFF;
            s_tvalid <= 1;
            do @(posedge clk); while (!s_tready);
            s_tvalid <= 0; s_tlast <= 0;
        end
    endtask

    task automatic recv(int t, int base, int n);
        int k = 0, cyc = 0;
        while (k < n) begin
            @(posedge clk);
            if (++cyc > 1000000) begin $display("TEST %0d: TIMEOUT", t); errors++; return; end
            if (m_tvalid && m_tready) begin
                if (m_tdata !== mem[base + k]) begin
                    if (errors < 20) $display("TEST %0d: slowo %0d = %016h, oczekiwano %016h", t, k, m_tdata, mem[base + k]);
                    errors++;
                end
                if (m_tlast !== (k == n - 1) || m_tkeep !== 8'hFF) begin
                    $display("TEST %0d: tlast=%0b tkeep=%02h na slowie %0d/%0d", t, m_tlast, m_tkeep, k, n); errors++;
                end
                k++;
            end
        end
    endtask

    initial begin
        $readmemh("vectors.hex", mem);
        ntests = mem[0]; ptr = 1;
        repeat (5) @(posedge clk); aresetn <= 1; @(posedge clk);
        for (int t = 0; t < ntests; t++) begin
            automatic int nb = mem[ptr], nin = mem[ptr + 1], inb = ptr + 2;
            automatic int nout = mem[inb + nin], outb = inb + nin + 1;
            ptr = outb + nout;
            fork send(inb, nin, nb); recv(t, outb, nout); join
        end
        repeat (10) @(posedge clk);
        if (m_tvalid) begin $display("Nadmiarowe dane na wyjsciu"); errors++; end
        if (errors == 0) $display("PASS: Keccak_wrapper, %0d testow OK (RANDOM_READY=%0d)", ntests, RANDOM_READY);
        else             $display("FAIL: %0d bledow", errors);
        $finish;
    end
endmodule
