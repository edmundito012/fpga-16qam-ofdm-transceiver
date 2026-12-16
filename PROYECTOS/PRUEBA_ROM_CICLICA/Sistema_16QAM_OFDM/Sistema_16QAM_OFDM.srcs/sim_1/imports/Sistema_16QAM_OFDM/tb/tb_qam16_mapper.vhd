
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use STD.ENV.ALL;

entity tb_qam16_mapper is
end tb_qam16_mapper;

architecture Behavioral of tb_qam16_mapper is

    constant CLK_PERIOD : time := 4717 ps;

    signal clk : std_logic := '0';
    signal rst : std_logic := '1';

    signal nibble_in    : std_logic_vector(3 downto 0) := (others => '0');
    signal nibble_valid : std_logic := '0';
    signal nibble_ready : std_logic;

    signal i_out        : signed(3 downto 0);
    signal q_out        : signed(3 downto 0);
    signal symbol_valid : std_logic;
    signal symbol_ready : std_logic := '0';

    signal recibidos : integer := 0;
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

    clk <= not clk after CLK_PERIOD / 2;

    DUT : entity work.qam16_mapper
        port map (
            clk          => clk,
            rst          => rst,
            nibble_in    => nibble_in,
            nibble_valid => nibble_valid,
            nibble_ready => nibble_ready,
            i_out        => i_out,
            q_out        => q_out,
            symbol_valid => symbol_valid,
            symbol_ready => symbol_ready
        );

    -- Estímulos: 16 nibbles en orden 0..15.
    process
    begin
        rst <= '1';
        wait for 40 ns;
        wait until falling_edge(clk);
        rst <= '0';

        for n in 0 to 15 loop
            nibble_in <= std_logic_vector(to_unsigned(n, 4));
            nibble_valid <= '1';

            loop
                wait until rising_edge(clk);
                exit when nibble_ready = '1';
            end loop;

            wait until falling_edge(clk);
            nibble_valid <= '0';
        end loop;

        wait;
    end process;

    -- Introducimos pausas periódicas.
    process(clk)
        variable contador : integer := 0;
    begin
        if rising_edge(clk) then
            if rst = '1' then
                contador := 0;
                symbol_ready <= '0';
            else
                contador := contador + 1;

                if (contador mod 7) < 4 then
                    symbol_ready <= '1';
                else
                    symbol_ready <= '0';
                end if;
            end if;
        end if;
    end process;

    -- Verificación de los 16 símbolos.
    process(clk)
        variable esperado : std_logic_vector(3 downto 0);
    begin
        if rising_edge(clk) then
            if rst = '1' then
                recibidos <= 0;
                errores <= 0;

            elsif symbol_valid = '1' and symbol_ready = '1' then

                assert recibidos < 16
                    report "ERROR: Simbolos adicionales"
                    severity failure;

                esperado := std_logic_vector(
                    to_unsigned(recibidos, 4)
                );

                if to_integer(i_out) /= nivel(esperado(3 downto 2))
                   or
                   to_integer(q_out) /= nivel(esperado(1 downto 0)) then

                    report "ERROR EN SIMBOLO " &
                           integer'image(recibidos)
                           severity error;

                    errores <= errores + 1;
                end if;

                recibidos <= recibidos + 1;
            end if;
        end if;
    end process;

    process
    begin
        wait until recibidos = 16 for 10 us;

        assert recibidos = 16
            report "ERROR: No llegaron los 16 simbolos"
            severity failure;

        assert errores = 0
            report "ERROR: Mapeo Gray incorrecto"
            severity failure;

        report "TEST MAPEADOR GRAY 16-QAM SUPERADO"
            severity note;

        report "16 SIMBOLOS CORRECTOS, 0 ERRORES"
            severity note;

        stop;
        wait;
    end process;

end Behavioral;
