library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Nueva jerarquia: top FFT RX VALIDADO + extractor de 4 pilotos y 48 datos.
-- Los bloques de TX, CP, CP remover y FFT permanecen sin modificaciones.
entity rom_fifo_qam_ofdm_ifft_cp_fft_extract_rx_top is
    port (
        clk_rom        : in  std_logic;
        clk_proc       : in  std_logic;
        rst            : in  std_logic;
        extract_ready  : in  std_logic;
        extract_i      : out signed(23 downto 0);
        extract_q      : out signed(23 downto 0);
        extract_valid  : out std_logic;
        extract_last   : out std_logic;
        extract_pilot  : out std_logic;
        tx_done        : out std_logic;
        cp_rem_done    : out std_logic;
        fft_done       : out std_logic;
        extract_done   : out std_logic;
        fifo_overflow  : out std_logic;
        fifo_underflow : out std_logic;
        error_protocol : out std_logic;
        fft_i          : out signed(23 downto 0);
        fft_q          : out signed(23 downto 0);
        fft_valid      : out std_logic;
        fft_ready      : out std_logic;
        fft_last       : out std_logic
    );
end entity;

architecture Structural of rom_fifo_qam_ofdm_ifft_cp_fft_extract_rx_top is
    signal fft_i_s, fft_q_s : signed(23 downto 0);
    signal fft_v_s, fft_r_s, fft_l_s : std_logic;
    signal err_fft, err_extr : std_logic;
begin
    PREVIOUS_TX_RX_FFT : entity work.rom_fifo_qam_ofdm_ifft_cp_fft_rx_top
        port map (
            clk_rom        => clk_rom,
            clk_proc       => clk_proc,
            rst            => rst,
            fft_ready      => fft_r_s,
            fft_i          => fft_i_s,
            fft_q          => fft_q_s,
            fft_valid      => fft_v_s,
            fft_last       => fft_l_s,
            tx_done        => tx_done,
            cp_rem_done    => cp_rem_done,
            fft_done       => fft_done,
            fifo_overflow  => fifo_overflow,
            fifo_underflow => fifo_underflow,
            error_protocol => err_fft,
            time_i         => open,
            time_q         => open,
            time_valid     => open,
            time_ready     => open,
            time_last      => open
        );

    RX_EXTRACT : entity work.ofdm_subcarrier_extractor
        generic map (G_NUM_FRAMES => 43)
        port map (
            clk            => clk_proc,
            rst            => rst,
            in_i           => fft_i_s,
            in_q           => fft_q_s,
            in_valid       => fft_v_s,
            in_ready       => fft_r_s,
            in_last        => fft_l_s,
            out_i          => extract_i,
            out_q          => extract_q,
            out_valid      => extract_valid,
            out_ready      => extract_ready,
            out_last       => extract_last,
            out_is_pilot   => extract_pilot,
            done           => extract_done,
            error_protocol => err_extr
        );

    fft_i <= fft_i_s;
    fft_q <= fft_q_s;
    fft_valid <= fft_v_s;
    fft_ready <= fft_r_s;
    fft_last <= fft_l_s;
    error_protocol <= err_fft or err_extr;
end architecture;
