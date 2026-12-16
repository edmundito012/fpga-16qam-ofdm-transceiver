
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

library work;
use work.rom_image_data_pkg.all;

entity tb_rom_fifo_nibbles_top is
end tb_rom_fifo_nibbles_top;

architecture Behavioral of tb_rom_fifo_nibbles_top is

    signal clk_rom  : std_logic := '0';
    signal clk_proc : std_logic := '0';
    signal rst      : std_logic := '1';

    signal nibble_ready : std_logic := '0';
    signal nibble_out   : std_logic_vector(3 downto 0);
    signal nibble_valid : std_logic;

    signal tx_done : std_logic;

    signal fifo_overflow  : std_logic;
    signal fifo_underflow : std_logic;

    signal recibidos : integer range 0 to 2049 := 0;
    signal errores   : integer := 0;

begin

    -- Relojes correspondientes a P = 6
    clk_rom  <= not clk_rom after 8929 ps;
    clk_proc <= not clk_proc after 2358 ps;

    DUT : entity work.rom_fifo_nibbles_top
        port map (
            clk_rom        => clk_rom,
            clk_proc       => clk_proc,
            rst            => rst,
            nibble_ready   => nibble_ready,
            nibble_out     => nibble_out,
            nibble_valid   => nibble_valid,
            tx_done        => tx_done,
            fifo_overflow  => fifo_overflow,
            fifo_underflow => fifo_underflow
        );

    -- Comprobacion de los 2048 nibbles.
    process(clk_proc)
        variable byte_esperado : std_logic_vector(7 downto 0);
        variable nibble_esperado : std_logic_vector(3 downto 0);
    begin
        if rising_edge(clk_proc) then
            if rst = '1' then
                recibidos <= 0;
                errores <= 0;
            else
                if nibble_valid = '1' and nibble_ready = '1' then

                    assert recibidos < 2048
                        report "ERROR: Mas de 2048 nibbles"
                        severity failure;

                    byte_esperado := IMAGE_ROM(recibidos / 2);

                    if (recibidos mod 2) = 0 then
                        nibble_esperado := byte_esperado(7 downto 4);
                    else
                        nibble_esperado := byte_esperado(3 downto 0);
                    end if;

                    if nibble_out /= nibble_esperado then
                        report "ERROR EN NIBBLE " &
                            integer'image(recibidos)
                            severity error;
                        errores <= errores + 1;
                    end if;

                    recibidos <= recibidos + 1;
                end if;

                assert fifo_overflow = '0'
                    report "ERROR: FIFO OVERFLOW"
                    severity failure;

                assert fifo_underflow = '0'
                    report "ERROR: FIFO UNDERFLOW"
                    severity failure;
            end if;
        end if;
    end process;

    -- Generacion de pausas en el receptor.
    process(clk_proc)
        variable contador : integer := 0;
    begin
        if rising_edge(clk_proc) then
            if rst = '1' then
                contador := 0;
                nibble_ready <= '0';
            else
                contador := contador + 1;

                -- 7 ciclos disponible y 5 ciclos detenido.
                if (contador mod 12) < 7 then
                    nibble_ready <= '1';
                else
                    nibble_ready <= '0';
                end if;
            end if;
        end if;
    end process;

    process
    begin
        rst <= '1';
        wait for 200 ns;
        rst <= '0';

        wait until recibidos = 2048 for 300 us;

        assert recibidos = 2048
            report "ERROR: No llegaron los 2048 nibbles"
            severity failure;

        assert errores = 0
            report "ERROR: Nibbles incorrectos"
            severity failure;

        assert tx_done = '1'
            report "ERROR: La ROM no ha terminado"
            severity failure;

        report "TEST INTEGRACION ROM + FIFO + NIBBLES SUPERADO"
            severity note;

        report "2048 NIBBLES CORRECTOS"
            severity note;

        report "0 ERRORES, 0 OVERFLOW, 0 UNDERFLOW"
            severity note;

        std.env.stop;
        wait;
    end process;

end Behavioral;
