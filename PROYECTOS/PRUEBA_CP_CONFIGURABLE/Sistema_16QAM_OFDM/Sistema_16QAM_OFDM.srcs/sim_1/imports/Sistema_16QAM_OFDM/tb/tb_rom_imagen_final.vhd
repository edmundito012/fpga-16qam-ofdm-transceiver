
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

library work;
use work.rom_image_data_pkg.all;

entity tb_rom_imagen_final is
end tb_rom_imagen_final;

architecture Behavioral of tb_rom_imagen_final is

    constant T_CLK : time := 20 ns;

    signal clk : std_logic := '0';
    signal rst : std_logic := '1';
    signal en  : std_logic := '0';

    signal addr : std_logic_vector(9 downto 0)
        := (others => '0');

    signal data_out : std_logic_vector(7 downto 0);
    signal valid : std_logic;

begin

    -- Reloj de 50 MHz
    clk <= not clk after T_CLK/2;

    uut : entity work.rom_imagen
        port map (
            clk      => clk,
            rst      => rst,
            en       => en,
            addr     => addr,
            data_out => data_out,
            valid    => valid
        );

    stim : process
        variable ultimo_dato :
            std_logic_vector(7 downto 0);
    begin

        -- PRUEBA 1: RESET
        wait until falling_edge(clk);
        rst <= '1';
        en <= '0';

        wait until rising_edge(clk);
        wait for 1 ns;

        assert data_out = x"00"
            report "ERROR: reset no limpia data_out"
            severity failure;

        assert valid = '0'
            report "ERROR: reset no limpia valid"
            severity failure;

        report "TEST RESET SUPERADO"
            severity note;

        -- PRUEBA 2: LECTURA COMPLETA
        wait until falling_edge(clk);
        rst <= '0';
        en <= '1';

        for i in 0 to 1023 loop

            wait until falling_edge(clk);

            addr <= std_logic_vector(
                to_unsigned(i, 10)
            );

            wait until rising_edge(clk);
            wait for 1 ns;

            assert valid = '1'
                report "ERROR: valid en direccion "
                       & integer'image(i)
                severity failure;

            assert data_out = IMAGE_ROM(i)
                report "ERROR: dato en direccion "
                       & integer'image(i)
                severity failure;

        end loop;

        report "TEST ROM SUPERADO: 1024 BYTES"
            severity note;

        -- PRUEBA 3: ENABLE DESACTIVADO
        ultimo_dato := data_out;

        wait until falling_edge(clk);
        en <= '0';
        addr <= (others => '0');

        wait until rising_edge(clk);
        wait for 1 ns;

        assert valid = '0'
            report "ERROR: valid con enable=0"
            severity failure;

        assert data_out = ultimo_dato
            report "ERROR: dato cambia con enable=0"
            severity failure;

        report "TEST ENABLE SUPERADO"
            severity note;

        -- PRUEBA 4: REACTIVAR ENABLE
        wait until falling_edge(clk);
        en <= '1';
        addr <= (others => '0');

        wait until rising_edge(clk);
        wait for 1 ns;

        assert valid = '1'
            report "ERROR: valid al reactivar"
            severity failure;

        assert data_out = IMAGE_ROM(0)
            report "ERROR: primera direccion"
            severity failure;

        report "TEST REACTIVACION SUPERADO"
            severity note;

        report "TODAS LAS PRUEBAS ROM SUPERADAS"
            severity note;

        wait;

    end process;

end Behavioral;
