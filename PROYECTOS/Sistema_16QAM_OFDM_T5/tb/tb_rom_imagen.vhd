
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity tb_rom_imagen is
end tb_rom_imagen;

architecture Behavioral of tb_rom_imagen is

    signal clk      : std_logic := '0';
    signal rst      : std_logic := '1';
    signal en       : std_logic := '0';
    signal addr     : std_logic_vector(9 downto 0)
                      := (others => '0');
    signal data_out : std_logic_vector(7 downto 0);
    signal valid    : std_logic;

    constant T_CLK : time := 20 ns;

begin

    clk <= not clk after T_CLK/2;

    uut: entity work.rom_imagen
        port map (
            clk      => clk,
            rst      => rst,
            en       => en,
            addr     => addr,
            data_out => data_out,
            valid    => valid
        );

    stim: process
    begin
        wait until rising_edge(clk);
        wait for 1 ns;
        rst <= '0';
        en  <= '1';

        for i in 0 to 1023 loop
            wait until falling_edge(clk);
            addr <= std_logic_vector(to_unsigned(i, 10));

            wait until rising_edge(clk);
            wait for 1 ns;

            assert valid = '1'
                report "Error: valid no activo"
                severity failure;

            assert unsigned(data_out) =
                   to_unsigned(i mod 256, 8)
                report "Error en lectura ROM, direccion "
                       & integer'image(i)
                severity failure;
        end loop;

        report "TEST ROM SUPERADO: 1024 bytes correctos"
            severity note;

        wait;
    end process;

end Behavioral;
