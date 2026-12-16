
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity tb_bytes_to_nibbles is
end tb_bytes_to_nibbles;

architecture Behavioral of tb_bytes_to_nibbles is

    signal clk : std_logic := '0';
    signal rst : std_logic := '1';

    signal byte_in    : std_logic_vector(7 downto 0)
        := (others => '0');
    signal byte_valid : std_logic := '0';
    signal byte_ready : std_logic;

    signal nibble_out   : std_logic_vector(3 downto 0);
    signal nibble_valid : std_logic;
    signal nibble_ready : std_logic := '1';

    signal recibidos : integer := 0;

begin

    -- Reloj de procesamiento: aproximadamente 212 MHz
    clk <= not clk after 2358 ps;

    DUT : entity work.bytes_to_nibbles
        port map (
            clk          => clk,
            rst          => rst,
            byte_in      => byte_in,
            byte_valid   => byte_valid,
            byte_ready   => byte_ready,
            nibble_out   => nibble_out,
            nibble_valid => nibble_valid,
            nibble_ready => nibble_ready
        );

    -- Comprobacion de los cuatro nibbles esperados:
    -- 0xA5 -> A, 5
    -- 0x3C -> 3, C
    process(clk)
        variable esperado : std_logic_vector(3 downto 0);
    begin
        if rising_edge(clk) then
            if rst = '1' then
                recibidos <= 0;

            elsif nibble_valid = '1'
                  and nibble_ready = '1' then

                case recibidos is
                    when 0 => esperado := x"A";
                    when 1 => esperado := x"5";
                    when 2 => esperado := x"3";
                    when 3 => esperado := x"C";
                    when others =>
                        assert false
                            report "ERROR: Nibble adicional"
                            severity failure;
                        esperado := x"0";
                end case;

                assert nibble_out = esperado
                    report "ERROR EN NIBBLE " &
                           integer'image(recibidos)
                    severity failure;

                recibidos <= recibidos + 1;
            end if;
        end if;
    end process;

    process
    begin
        rst <= '1';
        wait for 50 ns;
        wait until falling_edge(clk);
        rst <= '0';

        -- Primer byte: A5
        wait until falling_edge(clk);
        byte_in <= x"A5";
        byte_valid <= '1';

        wait until rising_edge(clk);
        wait until falling_edge(clk);
        byte_valid <= '0';

        -- Esperar hasta que se pueda aceptar otro byte
        wait until byte_ready = '1';
        wait until falling_edge(clk);

        -- Segundo byte: 3C
        byte_in <= x"3C";
        byte_valid <= '1';

        wait until rising_edge(clk);
        wait until falling_edge(clk);
        byte_valid <= '0';

        wait until recibidos = 4 for 1 us;

        assert recibidos = 4
            report "ERROR: No se recibieron 4 nibbles"
            severity failure;

        report "TEST BYTES A NIBBLES SUPERADO"
            severity note;

        report "4 NIBBLES CORRECTOS: A, 5, 3, C"
            severity note;

        std.env.stop;
        wait;
    end process;

end Behavioral;
