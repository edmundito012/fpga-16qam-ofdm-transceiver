library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Nuevo top: reutiliza el TX ya comprobado y anade el prefijo ciclico.
entity rom_fifo_qam_ofdm_ifft_cp_top is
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
        fifo_overflow  : out std_logic;
        fifo_underflow : out std_logic;
        error_protocol : out std_logic
    );
end entity rom_fifo_qam_ofdm_ifft_cp_top;

architecture Structural of rom_fifo_qam_ofdm_ifft_cp_top is
    signal ifft_i, ifft_q   : signed(23 downto 0);
    signal ifft_valid       : std_logic;
    signal ifft_ready       : std_logic;
    signal ifft_last        : std_logic;
    signal ifft_tx_done     : std_logic;
    signal ifft_error       : std_logic;
    signal cp_error         : std_logic;
    signal cp_done          : std_logic;
begin
    TX_IFFT : entity work.rom_fifo_qam_ofdm_ifft_top
        port map (
            clk_rom        => clk_rom,
            clk_proc       => clk_proc,
            rst            => rst,
            sample_ready   => ifft_ready,
            sample_i       => ifft_i,
            sample_q       => ifft_q,
            sample_valid   => ifft_valid,
            sample_last    => ifft_last,
            tx_done        => ifft_tx_done,
            fifo_overflow  => fifo_overflow,
            fifo_underflow => fifo_underflow,
            error_protocol => ifft_error
        );

    CP : entity work.ofdm_cp_inserter
        generic map (
            G_NUM_FRAMES => 43
        )
        port map (
            clk            => clk_proc,
            rst            => rst,
            in_i           => ifft_i,
            in_q           => ifft_q,
            in_valid       => ifft_valid,
            in_ready       => ifft_ready,
            in_last        => ifft_last,
            out_i          => sample_i,
            out_q          => sample_q,
            out_valid      => sample_valid,
            out_ready      => sample_ready,
            out_last       => sample_last,
            done           => cp_done,
            error_protocol => cp_error
        );

    -- Fin real del TX con CP: ultima de las 3440 muestras aceptada.
    tx_done        <= cp_done;
    error_protocol <= ifft_error or cp_error;
end architecture Structural;
