// baud generator + uart_tx in one block (8N1, LSB first)
// byte is taken when valid && ready, sender must hold data and valid until then
module uart_transmitter #(
    parameter int CLK_HZ = 100_000_000,
    parameter int BAUD   = 115_200
) (
    input  logic       clk, reset,   // reset active high
    input  logic [7:0] data,
    input  logic       valid,
    output logic       ready,
    output logic       tx            // serial line, idle high
);
    logic baud;

    // restart baud counter when the byte is accepted, so the start bit is a full bit period
    uart_baud_gen #(.clock_rate(CLK_HZ), .baud_rate(BAUD)) u_baud (
        .clk    (clk),
        .reset  (reset),
        .restart(valid && ready),
        .baud   (baud)
    );

    uart_tx u_tx (
        .tx_data_input (data),
        .reset         (reset),
        .clk           (clk),
        .baud          (baud),
        .tx_valid      (valid),
        .tx_data_output(tx),
        .tx_ready      (ready)
    );
endmodule
