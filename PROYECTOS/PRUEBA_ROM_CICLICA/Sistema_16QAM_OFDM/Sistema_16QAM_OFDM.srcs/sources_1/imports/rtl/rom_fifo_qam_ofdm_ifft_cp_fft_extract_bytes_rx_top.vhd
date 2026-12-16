library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Extiende el top TX -> CP remover -> FFT -> extractor YA VALIDADO.
-- No sustituye ninguno de los bloques anteriores.
entity rom_fifo_qam_ofdm_ifft_cp_fft_extract_bytes_rx_top is
    port (
        clk_rom        : in  std_logic;
        clk_proc       : in  std_logic;
        rst            : in  std_logic;
        byte_ready     : in  std_logic;
        byte_data      : out std_logic_vector(7 downto 0);
        byte_valid     : out std_logic;
        byte_last      : out std_logic;
        tx_done        : out std_logic;
        cp_rem_done    : out std_logic;
        fft_done       : out std_logic;
        extract_done   : out std_logic;
        qam_done       : out std_logic;
        bytes_done     : out std_logic;
        fifo_overflow  : out std_logic;
        fifo_underflow : out std_logic;
        error_protocol : out std_logic;
        -- Puntos de observacion para testbench/depuracion:
        extract_valid  : out std_logic;
        extract_ready  : out std_logic;
        extract_pilot  : out std_logic;
        nibble_data    : out std_logic_vector(3 downto 0);
        nibble_valid   : out std_logic;
        nibble_ready   : out std_logic;
        nibble_last    : out std_logic
    );
end entity;

architecture Structural of rom_fifo_qam_ofdm_ifft_cp_fft_extract_bytes_rx_top is
    signal ex_i, ex_q : signed(23 downto 0);
    signal ex_v, ex_r, ex_last, ex_pilot : std_logic;
    signal nib_s : std_logic_vector(3 downto 0);
    signal nib_v, nib_r, nib_l : std_logic;
    signal err_previous, err_qam, err_bytes : std_logic;
begin
    PREVIOUS_TX_RX_EXTRACTOR : entity work.rom_fifo_qam_ofdm_ifft_cp_fft_extract_rx_top
        port map (
            clk_rom        => clk_rom,
            clk_proc       => clk_proc,
            rst            => rst,
            extract_ready  => ex_r,
            extract_i      => ex_i,
            extract_q      => ex_q,
            extract_valid  => ex_v,
            extract_last   => ex_last,
            extract_pilot  => ex_pilot,
            tx_done        => tx_done,
            cp_rem_done    => cp_rem_done,
            fft_done       => fft_done,
            extract_done   => extract_done,
            fifo_overflow  => fifo_overflow,
            fifo_underflow => fifo_underflow,
            error_protocol => err_previous,
            fft_i          => open,
            fft_q          => open,
            fft_valid      => open,
            fft_ready      => open,
            fft_last       => open
        );

    RX_DEMAPPER : entity work.qam16_demapper
        generic map (G_NUM_FRAMES => 43, G_NUM_USEFUL_QAM => 2048)
        port map (
            clk            => clk_proc,
            rst            => rst,
            in_i           => ex_i,
            in_q           => ex_q,
            in_valid       => ex_v,
            in_ready       => ex_r,
            in_last        => ex_last,
            in_is_pilot    => ex_pilot,
            nibble_out     => nib_s,
            nibble_valid   => nib_v,
            nibble_ready   => nib_r,
            nibble_last    => nib_l,
            done           => qam_done,
            error_protocol => err_qam
        );

    RX_BYTES : entity work.nibbles_to_bytes
        generic map (G_NUM_BYTES => 1024)
        port map (
            clk            => clk_proc,
            rst            => rst,
            in_nibble      => nib_s,
            in_valid       => nib_v,
            in_ready       => nib_r,
            in_last        => nib_l,
            out_byte       => byte_data,
            out_valid      => byte_valid,
            out_ready      => byte_ready,
            out_last       => byte_last,
            done           => bytes_done,
            error_protocol => err_bytes
        );

    extract_valid <= ex_v;
    extract_ready <= ex_r;
    extract_pilot <= ex_pilot;
    nibble_data   <= nib_s;
    nibble_valid  <= nib_v;
    nibble_ready  <= nib_r;
    nibble_last   <= nib_l;
    error_protocol <= err_previous or err_qam or err_bytes;
end architecture;
