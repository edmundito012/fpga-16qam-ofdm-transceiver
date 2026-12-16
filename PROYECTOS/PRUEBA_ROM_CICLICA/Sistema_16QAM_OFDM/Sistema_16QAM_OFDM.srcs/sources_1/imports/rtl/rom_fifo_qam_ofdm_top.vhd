
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity rom_fifo_qam_ofdm_top is
    port (
        clk_rom          : in  std_logic;
        clk_proc         : in  std_logic;
        rst              : in  std_logic;

        subcarrier_ready : in  std_logic;

        subcarrier_i     : out signed(3 downto 0);
        subcarrier_q     : out signed(3 downto 0);
        subcarrier_index : out unsigned(5 downto 0);
        subcarrier_valid : out std_logic;

        frame_last       : out std_logic;
        packet_last      : out std_logic;

        tx_done          : out std_logic;
        fifo_overflow    : out std_logic;
        fifo_underflow   : out std_logic
    );
end rom_fifo_qam_ofdm_top;

architecture Structural of rom_fifo_qam_ofdm_top is

    signal qam_i       : signed(3 downto 0);
    signal qam_q       : signed(3 downto 0);
    signal qam_valid   : std_logic;
    signal qam_ready   : std_logic;

begin

    -- Cadena ya validada:
    -- ROM -> FIFO -> nibbles -> Gray 16-QAM
    U_ROM_FIFO_QAM : entity work.rom_fifo_qam_top
        port map (
            clk_rom        => clk_rom,
            clk_proc       => clk_proc,
            rst            => rst,

            symbol_ready   => qam_ready,
            i_out          => qam_i,
            q_out          => qam_q,
            symbol_valid   => qam_valid,

            tx_done        => tx_done,
            fifo_overflow  => fifo_overflow,
            fifo_underflow => fifo_underflow
        );

    -- Nuevo bloque:
    -- 48 datos + 4 pilotos + 12 nulas
    U_OFDM_BUILDER : entity work.ofdm_frame_builder
        port map (
            clk              => clk_proc,
            rst              => rst,

            symbol_i         => qam_i,
            symbol_q         => qam_q,
            symbol_valid     => qam_valid,
            symbol_ready     => qam_ready,

            subcarrier_i     => subcarrier_i,
            subcarrier_q     => subcarrier_q,
            subcarrier_index => subcarrier_index,
            subcarrier_valid => subcarrier_valid,
            subcarrier_ready => subcarrier_ready,

            frame_last       => frame_last,
            packet_last      => packet_last
        );

end Structural;
