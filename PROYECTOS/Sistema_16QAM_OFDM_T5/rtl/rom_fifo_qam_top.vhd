
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity rom_fifo_qam_top is
    port (
        clk_rom       : in  std_logic;
        clk_proc      : in  std_logic;
        rst           : in  std_logic;

        symbol_ready  : in  std_logic;
        i_out         : out signed(3 downto 0);
        q_out         : out signed(3 downto 0);
        symbol_valid  : out std_logic;

        tx_done       : out std_logic;
        fifo_overflow : out std_logic;
        fifo_underflow: out std_logic
    );
end rom_fifo_qam_top;

architecture Behavioral of rom_fifo_qam_top is

    signal nibble_data  : std_logic_vector(3 downto 0);
    signal nibble_valid : std_logic;
    signal nibble_ready : std_logic;

begin

    -- Cadena ROM -> FIFO -> conversor de nibbles
    FRONTEND_U : entity work.rom_fifo_nibbles_top
        port map (
            clk_rom        => clk_rom,
            clk_proc       => clk_proc,
            rst            => rst,
            nibble_ready   => nibble_ready,
            nibble_out     => nibble_data,
            nibble_valid   => nibble_valid,
            tx_done        => tx_done,
            fifo_overflow  => fifo_overflow,
            fifo_underflow => fifo_underflow
        );

    -- Mapeador Gray 16-QAM
    QAM_U : entity work.qam16_mapper
        port map (
            clk          => clk_proc,
            rst          => rst,

            nibble_in    => nibble_data,
            nibble_valid => nibble_valid,
            nibble_ready => nibble_ready,

            i_out        => i_out,
            q_out        => q_out,
            symbol_valid => symbol_valid,
            symbol_ready => symbol_ready
        );

end Behavioral;
