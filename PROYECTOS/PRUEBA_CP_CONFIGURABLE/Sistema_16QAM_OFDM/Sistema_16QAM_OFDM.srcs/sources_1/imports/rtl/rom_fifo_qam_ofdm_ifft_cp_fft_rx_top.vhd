library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Nueva jerarquia TX -> inserta CP -> quita CP -> FFT RX.
-- Reutiliza intacto el top validado en el paso anterior.
entity rom_fifo_qam_ofdm_ifft_cp_fft_rx_top is
    port (
        clk_rom          : in  std_logic;
        clk_proc         : in  std_logic;
        rst              : in  std_logic;
        fft_ready        : in  std_logic;
        fft_i            : out signed(23 downto 0);
        fft_q            : out signed(23 downto 0);
        fft_valid        : out std_logic;
        fft_last         : out std_logic;
        tx_done          : out std_logic;
        cp_rem_done      : out std_logic;
        fft_done         : out std_logic;
        fifo_overflow    : out std_logic;
        fifo_underflow   : out std_logic;
        error_protocol   : out std_logic;
        time_i           : out signed(23 downto 0);
        time_q           : out signed(23 downto 0);
        time_valid       : out std_logic;
        time_ready       : out std_logic;
        time_last        : out std_logic
    );
end entity;

architecture Structural of rom_fifo_qam_ofdm_ifft_cp_fft_rx_top is
    signal time_i_s, time_q_s : signed(23 downto 0);
    signal time_v_s, time_r_s, time_l_s : std_logic;
    signal err_before_fft, err_fft : std_logic;
    signal cp_i_unused, cp_q_unused : signed(23 downto 0);
    signal cp_v_unused, cp_r_unused, cp_l_unused : std_logic;
begin
    PREVIOUS_TX_RX_CP : entity work.rom_fifo_qam_ofdm_ifft_cp_rx_top
        port map (
            clk_rom        => clk_rom,
            clk_proc       => clk_proc,
            rst            => rst,
            sample_ready   => time_r_s,
            sample_i       => time_i_s,
            sample_q       => time_q_s,
            sample_valid   => time_v_s,
            sample_last    => time_l_s,
            tx_done        => tx_done,
            rx_done        => cp_rem_done,
            fifo_overflow  => fifo_overflow,
            fifo_underflow => fifo_underflow,
            error_protocol => err_before_fft,
            cp_i           => cp_i_unused,
            cp_q           => cp_q_unused,
            cp_valid       => cp_v_unused,
            cp_ready       => cp_r_unused,
            cp_last        => cp_l_unused
        );

    RX_FFT : entity work.ofdm_fft64_rx_wrapper
        generic map (G_NUM_FRAMES => 43)
        port map (
            clk            => clk_proc,
            rst            => rst,
            in_i           => time_i_s,
            in_q           => time_q_s,
            in_valid       => time_v_s,
            in_ready       => time_r_s,
            in_last        => time_l_s,
            out_i          => fft_i,
            out_q          => fft_q,
            out_valid      => fft_valid,
            out_ready      => fft_ready,
            out_last       => fft_last,
            done           => fft_done,
            error_protocol => err_fft
        );

    time_i <= time_i_s;
    time_q <= time_q_s;
    time_valid <= time_v_s;
    time_ready <= time_r_s;
    time_last <= time_l_s;
    error_protocol <= err_before_fft or err_fft;
end architecture;
