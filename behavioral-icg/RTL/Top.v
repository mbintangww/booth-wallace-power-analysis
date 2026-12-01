// behavioral multiplier with clock gating
`timescale 1ns / 1ps

module Top (
    input              clk,
    input              reset,
    input  [15:0]      A,
    input  [15:0]      B,
    output reg [31:0]  Output
);

    wire [15:0] A_ff, B_ff;

    wire clock_enable = !((A == 16'b0) || (B == 16'b0));

    // A_del/B_del track previous inputs for the output mux (always-on)
    reg [15:0] A_del, B_del;
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            A_del <= 16'b0;
            B_del <= 16'b0;
        end else begin
            A_del <= A;
            B_del <= B;
        end
    end

    DFF D_ff (
        .clk(clk),
        .reset(reset),
        .clock_enable(clock_enable),
        .A(A),
        .B(B),
        .A_ff(A_ff),
        .B_ff(B_ff)
    );

    wire zero_out = (A_del == 16'b0) || (B_del == 16'b0);

    always @(posedge clk or posedge reset) begin
        if (reset)
            Output <= 32'b0;
        else if (zero_out)
            Output <= 32'b0;
        else
            Output <= $signed(A_ff) * $signed(B_ff);
    end

endmodule
