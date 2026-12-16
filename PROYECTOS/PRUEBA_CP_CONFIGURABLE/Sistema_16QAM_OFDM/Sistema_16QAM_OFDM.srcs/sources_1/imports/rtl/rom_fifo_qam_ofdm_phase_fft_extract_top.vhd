library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Jerarquia paralela: TX validado -> canal +0.35 -> CP remover -> FFT -> extractor.
-- No modifica ninguno de los tops anteriores ni anade el demapper sin corregir.
entity rom_fifo_qam_ofdm_phase_fft_extract_top is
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
        phase_done     : out std_logic;
        cp_rem_done    : out std_logic;
        fft_done       : out std_logic;
        extract_done   : out std_logic;
        fifo_overflow  : out std_logic;
        fifo_underflow : out std_logic;
        error_protocol : out std_logic;
        -- Observabilidad para testbench: flujo del canal, sin CP y FFT.
        channel_i      : out signed(23 downto 0);
        channel_q      : out signed(23 downto 0);
        channel_valid  : out std_logic;
        channel_ready  : out std_logic;
        channel_last   : out std_logic;
        time_i         : out signed(23 downto 0);
        time_q         : out signed(23 downto 0);
        time_valid     : out std_logic;
        time_ready     : out std_logic;
        time_last      : out std_logic;
        fft_i          : out signed(23 downto 0);
        fft_q          : out signed(23 downto 0);
        fft_valid      : out std_logic;
        fft_ready      : out std_logic;
        fft_last       : out std_logic
    );
end entity;

architecture Structural of rom_fifo_qam_ofdm_phase_fft_extract_top is
    signal tx_i, tx_q, ch_i, ch_q, td_i, td_q, fd_i, fd_q : signed(23 downto 0);
    signal tx_v, tx_r, tx_l, ch_v, ch_r, ch_l : std_logic;
    signal td_v, td_r, td_l, fd_v, fd_r, fd_l : std_logic;
    signal e_tx, e_phase, e_cp, e_fft, e_extract : std_logic;
begin
    TX : entity work.rom_fifo_qam_ofdm_ifft_cp_top
        port map (
            clk_rom=>clk_rom, clk_proc=>clk_proc, rst=>rst,
            sample_ready=>tx_r, sample_i=>tx_i, sample_q=>tx_q,
            sample_valid=>tx_v, sample_last=>tx_l, tx_done=>tx_done,
            fifo_overflow=>fifo_overflow, fifo_underflow=>fifo_underflow,
            error_protocol=>e_tx
        );
    CHANNEL : entity work.ofdm_phase_channel
        generic map (G_NUM_FRAMES=>43)
        port map (
            clk=>clk_proc, rst=>rst,
            in_i=>tx_i, in_q=>tx_q, in_valid=>tx_v, in_ready=>tx_r, in_last=>tx_l,
            out_i=>ch_i, out_q=>ch_q, out_valid=>ch_v, out_ready=>ch_r,
            out_last=>ch_l, done=>phase_done, error_protocol=>e_phase
        );
    REMOVE_CP : entity work.ofdm_cp_remover
        generic map (G_NUM_FRAMES=>43)
        port map (
            clk=>clk_proc, rst=>rst,
            in_i=>ch_i, in_q=>ch_q, in_valid=>ch_v, in_ready=>ch_r, in_last=>ch_l,
            out_i=>td_i, out_q=>td_q, out_valid=>td_v, out_ready=>td_r,
            out_last=>td_l, done=>cp_rem_done, error_protocol=>e_cp
        );
    FFT_RX : entity work.ofdm_fft64_rx_wrapper
        generic map (G_NUM_FRAMES=>43)
        port map (
            clk=>clk_proc, rst=>rst,
            in_i=>td_i, in_q=>td_q, in_valid=>td_v, in_ready=>td_r, in_last=>td_l,
            out_i=>fd_i, out_q=>fd_q, out_valid=>fd_v, out_ready=>fd_r,
            out_last=>fd_l, done=>fft_done, error_protocol=>e_fft
        );
    EXTRACT : entity work.ofdm_subcarrier_extractor
        generic map (G_NUM_FRAMES=>43)
        port map (
            clk=>clk_proc, rst=>rst,
            in_i=>fd_i, in_q=>fd_q, in_valid=>fd_v, in_ready=>fd_r, in_last=>fd_l,
            out_i=>extract_i, out_q=>extract_q,
            out_valid=>extract_valid, out_ready=>extract_ready,
            out_last=>extract_last, out_is_pilot=>extract_pilot,
            done=>extract_done, error_protocol=>e_extract
        );
    channel_i<=ch_i; channel_q<=ch_q;
    channel_valid<=ch_v; channel_ready<=ch_r; channel_last<=ch_l;
    time_i<=td_i; time_q<=td_q;
    time_valid<=td_v; time_ready<=td_r; time_last<=td_l;
    fft_i<=fd_i; fft_q<=fd_q;
    fft_valid<=fd_v; fft_ready<=fd_r; fft_last<=fd_l;
    error_protocol<=e_tx or e_phase or e_cp or e_fft or e_extract;
end architecture;
