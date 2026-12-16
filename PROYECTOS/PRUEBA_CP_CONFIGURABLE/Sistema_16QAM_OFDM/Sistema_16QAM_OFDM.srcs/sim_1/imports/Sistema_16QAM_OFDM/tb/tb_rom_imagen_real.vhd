
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

library work;
use work.rom_image_data_pkg.all;

entity tb_rom_imagen_real is
end tb_rom_imagen_real;

architecture Behavioral of tb_rom_imagen_real is

    constant T_CLK : time := 20 ns;

    signal clk : std_logic := '0';
    signal rst : std_logic := '1';
    signal en  : std_logic := '0';

    signal addr : std_logic_vector(9 downto 0)
        := (others => '0');

    signal data_out : std_logic_vector(7 downto 0);
    signal valid    : std_logic;

begin

    -- Reloj de 50 MHz
    clk <= not clk after T_CLK/2;

    -- Instancia de la ROM
    uut: entity work.rom_imagen
        port map (
            clk      => clk,
            rst      => rst,
            en       => en,
            addr     => addr,
            data_out => data_out,
            valid    => valid
        );

    -- Prueba de las 1024 direcciones
    stim: process
    begin

        wait until rising_edge(clk);
        wait for 1 ns;

        rst <= '0';
        en  <= '1';

        for i in 0 to 1023 loop

            wait until falling_edge(clk);

            addr <= std_logic_vector(
                to_unsigned(i, 10)
            );

            wait until rising_edge(clk);
            wait for 1 ns;

            assert valid = '1'
                report "ERROR: valid no activo"
                severity failure;

            assert data_out = IMAGE_ROM(i)
                report "ERROR en direccion "
                       & integer'image(i)
                severity failure;

        end loop;

        report "TEST ROM REAL SUPERADO: 1024 bytes correctos"
            severity note;

        wait;

    end process;

end Behavioral;
