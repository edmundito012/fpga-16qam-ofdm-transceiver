
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use STD.ENV.ALL;

library work;
use work.rom_image_data_pkg.all;

entity tb_rom_fifo_qam_top is
end tb_rom_fifo_qam_top;

architecture Behavioral of tb_rom_fifo_qam_top is

    signal clk_rom  : std_logic := '0';
    signal clk_proc : std_logic := '0';
    signal rst      : std_logic := '1';

    signal symbol_ready : std_logic := '0';
    signal i_out        : signed(3 downto 0);
    signal q_out        : signed(3 downto 0);
    signal symbol_valid : std_logic;

    signal tx_done       : std_logic;
    signal fifo_overflow : std_logic;
    signal fifo_underflow: std_logic;

    signal recibidos : integer range 0 to 2049 := 0;
    signal errores   : integer := 0;

    function nivel(bits : std_logic_vector(1 downto 0))
        return integer is
    begin
        case bits is
            when "00" => return -3;
            when "01" => return -1;
            when "11" => return  1;
            when "10" => return  3;
            when others => return 0;
        end case;
    end function;

begin

    -- P = 6: 56 MHz y 212 MHz aproximadamente
    clk_rom  <= not clk_rom after 8929 ps;
    clk_proc <= not clk_proc after 2358 ps;

    DUT : entity work.rom_fifo_qam_top
        port map (
            clk_rom        => clk_rom,
            clk_proc       => clk_proc,
            rst            => rst,
            symbol_ready   => symbol_ready,
            i_out          => i_out,
            q_out          => q_out,
            symbol_valid   => symbol_valid,
            tx_done        => tx_done,
            fifo_overflow  => fifo_overflow,
            fifo_underflow => fifo_underflow
        );

    -- Pausas periódicas del futuro ensamblador OFDM
    process(clk_proc)
        variable contador : integer := 0;
    begin
        if rising_edge(clk_proc) then
            if rst = '1' then
                contador := 0;
                symbol_ready <= '0';
            else
                contador := contador + 1;

                if (contador mod 13) < 8 then
                    symbol_ready <= '1';
                else
                    symbol_ready <= '0';
                end if;
            end if;
        end if;
    end process;

    -- Verificación automática de cada símbolo I/Q
    process(clk_proc)
        variable byte_esperado   : std_logic_vector(7 downto 0);
        variable nibble_esperado : std_logic_vector(3 downto 0);
        variable i_esperado      : integer;
        variable q_esperado      : integer;
    begin
        if rising_edge(clk_proc) then
            if rst = '1' then
                recibidos <= 0;
                errores <= 0;

            else
                if symbol_valid = '1' and symbol_ready = '1' then

                    assert recibidos < 2048
                        report "ERROR: Mas de 2048 simbolos"
                        severity failure;

                    byte_esperado := IMAGE_ROM(recibidos / 2);

                    if (recibidos mod 2) = 0 then
                        nibble_esperado := byte_esperado(7 downto 4);
                    else
                        nibble_esperado := byte_esperado(3 downto 0);
                    end if;

                    i_esperado := nivel(
                        nibble_esperado(3 downto 2)
                    );

                    q_esperado := nivel(
                        nibble_esperado(1 downto 0)
                    );

                    if to_integer(i_out) /= i_esperado
                       or to_integer(q_out) /= q_esperado then

                        report "ERROR EN SIMBOLO " &
                               integer'image(recibidos) &
                               " I=" & integer'image(to_integer(i_out)) &
                               " Q=" & integer'image(to_integer(q_out))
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

    -- Finalización de la prueba
    process
    begin
        rst <= '1';
        wait for 200 ns;
        rst <= '0';

        wait until recibidos = 2048 for 300 us;

        assert recibidos = 2048
            report "ERROR: No llegaron los 2048 simbolos"
            severity failure;

        assert errores = 0
            report "ERROR: Simbolos QAM incorrectos"
            severity failure;

        assert tx_done = '1'
            report "ERROR: Transmision ROM incompleta"
            severity failure;

        report "TEST INTEGRACION ROM FIFO NIBBLES QAM SUPERADO"
            severity note;

        report "2048 SIMBOLOS 16-QAM CORRECTOS"
            severity note;

        report "0 ERRORES, 0 OVERFLOW, 0 UNDERFLOW"
            severity note;

        stop;
        wait;
    end process;

end Behavioral;
