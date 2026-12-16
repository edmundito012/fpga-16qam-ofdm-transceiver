
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity rom_fifo_qam_ofdm_ifft_top is
    port (
        clk_rom        : in  std_logic;
        clk_proc       : in  std_logic;
        rst            : in  std_logic;

        -- Control de salida de muestras IFFT
        sample_ready   : in  std_logic;

        -- Muestras complejas de 24 bits
        sample_i       : out signed(23 downto 0);
        sample_q       : out signed(23 downto 0);
        sample_valid   : out std_logic;
        sample_last    : out std_logic;

        -- Diagnostico
        tx_done        : out std_logic;
        fifo_overflow  : out std_logic;
        fifo_underflow : out std_logic;
        error_protocol : out std_logic
    );
end rom_fifo_qam_ofdm_ifft_top;

architecture Structural of rom_fifo_qam_ofdm_ifft_top is

    --------------------------------------------------------
    -- CONEXIONES OFDM -> IFFT
    --------------------------------------------------------

    signal sc_i     : signed(3 downto 0);
    signal sc_q     : signed(3 downto 0);
    signal sc_index : unsigned(5 downto 0);

    signal sc_valid : std_logic;
    signal sc_ready : std_logic;

    signal frame_last_internal  : std_logic;
    signal packet_last_internal : std_logic;

begin

    --------------------------------------------------------
    -- BLOQUE 1:
    -- ROM -> FIFO -> NIBBLES -> QAM -> OFDM
    --------------------------------------------------------

    U_TX_OFDM : entity work.rom_fifo_qam_ofdm_top
        port map (
            clk_rom          => clk_rom,
            clk_proc         => clk_proc,
            rst              => rst,

            subcarrier_ready => sc_ready,

            subcarrier_i     => sc_i,
            subcarrier_q     => sc_q,
            subcarrier_index => sc_index,
            subcarrier_valid => sc_valid,

            frame_last       => frame_last_internal,
            packet_last      => packet_last_internal,

            tx_done          => tx_done,
            fifo_overflow    => fifo_overflow,
            fifo_underflow   => fifo_underflow
        );

    --------------------------------------------------------
    -- BLOQUE 2:
    -- IFFT DE 64 PUNTOS
    --------------------------------------------------------

    U_IFFT_WRAPPER : entity work.ofdm_ifft64_wrapper
        port map (
            clk => clk_proc,
            rst => rst,

            bin_i     => sc_i,
            bin_q     => sc_q,
            bin_index => sc_index,
            bin_valid => sc_valid,
            bin_ready => sc_ready,

            sample_i     => sample_i,
            sample_q     => sample_q,
            sample_valid => sample_valid,
            sample_ready => sample_ready,
            sample_last  => sample_last,

            error_protocol => error_protocol
        );

end Structural;
