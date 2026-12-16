library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Top de integracion temporal TX -> CP inserter -> CP remover (RX).
-- Mantiene intactos todos los bloques del transmisor comprobado.
entity rom_fifo_qam_ofdm_ifft_cp_rx_top is
    port (
        clk_rom        : in  std_logic;
        clk_proc       : in  std_logic;
        rst            : in  std_logic;
        sample_ready   : in  std_logic;
        sample_i       : out signed(23 downto 0);
        sample_q       : out signed(23 downto 0);
        sample_valid   : out std_logic;
        sample_last    : out std_logic;
        tx_done        : out std_logic;
        rx_done        : out std_logic;
        fifo_overflow  : out std_logic;
        fifo_underflow : out std_logic;
        error_protocol : out std_logic;
        -- Monitor de salida del CP, para validar 3440 -> 2752 en testbench
        cp_i           : out signed(23 downto 0);
        cp_q           : out signed(23 downto 0);
        cp_valid       : out std_logic;
        cp_ready       : out std_logic;
        cp_last        : out std_logic
    );
end entity rom_fifo_qam_ofdm_ifft_cp_rx_top;

architecture Structural of rom_fifo_qam_ofdm_ifft_cp_rx_top is
    signal mid_i, mid_q   : signed(23 downto 0);
    signal mid_valid      : std_logic;
    signal mid_ready      : std_logic;
    signal mid_last       : std_logic;
    signal tx_err         : std_logic;
    signal rx_err         : std_logic;
begin
    TX : entity work.rom_fifo_qam_ofdm_ifft_cp_top
        port map (
            clk_rom        => clk_rom,
            clk_proc       => clk_proc,
            rst            => rst,
            sample_ready   => mid_ready,
            sample_i       => mid_i,
            sample_q       => mid_q,
            sample_valid   => mid_valid,
            sample_last    => mid_last,
            tx_done        => tx_done,
            fifo_overflow  => fifo_overflow,
            fifo_underflow => fifo_underflow,
            error_protocol => tx_err
        );

    RX_CP : entity work.ofdm_cp_remover
        generic map (G_NUM_FRAMES => 43)
        port map (
            clk            => clk_proc,
            rst            => rst,
            in_i           => mid_i,
            in_q           => mid_q,
            in_valid       => mid_valid,
            in_ready       => mid_ready,
            in_last        => mid_last,
            out_i          => sample_i,
            out_q          => sample_q,
            out_valid      => sample_valid,
            out_ready      => sample_ready,
            out_last       => sample_last,
            done           => rx_done,
            error_protocol => rx_err
        );

    cp_i           <= mid_i;
    cp_q           <= mid_q;
    cp_valid       <= mid_valid;
    cp_ready       <= mid_ready;
    cp_last        <= mid_last;
    error_protocol <= tx_err or rx_err;
end architecture Structural;
