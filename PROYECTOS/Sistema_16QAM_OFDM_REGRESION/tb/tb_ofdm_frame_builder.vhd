
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use STD.ENV.ALL;

entity tb_ofdm_frame_builder is
end tb_ofdm_frame_builder;

architecture Behavioral of tb_ofdm_frame_builder is

    constant CLK_PERIOD : time := 4717 ps;

    signal clk : std_logic := '0';
    signal rst : std_logic := '1';

    signal symbol_i     : signed(3 downto 0) := (others => '0');
    signal symbol_q     : signed(3 downto 0) := (others => '0');
    signal symbol_valid : std_logic := '0';
    signal symbol_ready : std_logic;

    signal subcarrier_i     : signed(3 downto 0);
    signal subcarrier_q     : signed(3 downto 0);
    signal subcarrier_index : unsigned(5 downto 0);
    signal subcarrier_valid : std_logic;
    signal subcarrier_ready : std_logic := '1';

    signal frame_last  : std_logic;
    signal packet_last : std_logic;

    signal enviados  : integer := 0;
    signal recibidos : integer := 0;
    signal tramas    : integer := 0;
    signal errores   : integer := 0;

    function is_null(k : integer) return boolean is
    begin
        return k <= 5 or k = 32 or k >= 59;
    end function;

    function is_pilot(k : integer) return boolean is
    begin
        return k = 12 or k = 26 or k = 38 or k = 52;
    end function;

    function data_position(k : integer) return integer is
        variable n : integer := 0;
    begin
        for j in 0 to 63 loop
            if not is_null(j) and not is_pilot(j) then
                if j = k then
                    return n;
                end if;
                n := n + 1;
            end if;
        end loop;
        return 0;
    end function;

    function test_level(n : integer) return integer is
    begin
        case n mod 4 is
            when 0 => return -3;
            when 1 => return -1;
            when 2 => return  1;
            when others => return 3;
        end case;
    end function;

begin

    clk <= not clk after CLK_PERIOD / 2;

    DUT : entity work.ofdm_frame_builder
        port map (
            clk              => clk,
            rst              => rst,
            symbol_i         => symbol_i,
            symbol_q         => symbol_q,
            symbol_valid     => symbol_valid,
            symbol_ready     => symbol_ready,
            subcarrier_i     => subcarrier_i,
            subcarrier_q     => subcarrier_q,
            subcarrier_index => subcarrier_index,
            subcarrier_valid => subcarrier_valid,
            subcarrier_ready => subcarrier_ready,
            frame_last       => frame_last,
            packet_last      => packet_last
        );


    -- Productor de simbolos 16-QAM
    -- Mantiene los datos estables hasta que el DUT los acepta.
    process(clk)
    begin
        if falling_edge(clk) then
            if rst = '1' then
                symbol_valid <= '0';
                symbol_i <= (others => '0');
                symbol_q <= (others => '0');

            elsif enviados < 2048 then
                symbol_valid <= '1';
                symbol_i <= to_signed(test_level(enviados), 4);
                symbol_q <= to_signed(test_level(enviados + 1), 4);

            else
                symbol_valid <= '0';
            end if;
        end if;
    end process;

    -- Contador de simbolos realmente aceptados
    -- Un unico proceso controla la senal enviados.
    process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                enviados <= 0;

            elsif symbol_valid = '1' and symbol_ready = '1' then
                enviados <= enviados + 1;
            end if;
        end if;
    end process;


    -- Comprobador de las 2752 posiciones OFDM
    process(clk)
        variable k          : integer;
        variable f          : integer;
        variable p          : integer;
        variable global_idx : integer;
        variable ei         : integer;
        variable eq         : integer;
    begin
        if rising_edge(clk) then
            if rst = '1' then
                recibidos <= 0;
                tramas <= 0;
                errores <= 0;

            elsif subcarrier_valid = '1' and
                  subcarrier_ready = '1' then

                assert recibidos < 2752
                    report "Demasiadas subportadoras"
                    severity failure;

                f := recibidos / 64;
                k := recibidos mod 64;

                assert to_integer(subcarrier_index) = k
                    report "Indice de subportadora incorrecto"
                    severity failure;

                ei := 0;
                eq := 0;

                if is_pilot(k) then
                    ei := 1;
                    eq := 1;

                elsif not is_null(k) then
                    p := data_position(k);
                    global_idx := f * 48 + p;

                    if global_idx < 2048 then
                        ei := test_level(global_idx);
                        eq := test_level(global_idx + 1);
                    end if;
                end if;

                if to_integer(subcarrier_i) /= ei or
                   to_integer(subcarrier_q) /= eq then
                    errores <= errores + 1;
                    report "ERROR EN SUBPORTADORA " &
                           integer'image(recibidos)
                           severity error;
                end if;

                if k = 63 then
                    assert frame_last = '1'
                        report "Falta frame_last"
                        severity failure;
                    tramas <= tramas + 1;
                else
                    assert frame_last = '0'
                        report "frame_last adelantado"
                        severity failure;
                end if;

                if recibidos = 2751 then
                    assert packet_last = '1'
                        report "Falta packet_last"
                        severity failure;
                else
                    assert packet_last = '0'
                        report "packet_last adelantado"
                        severity failure;
                end if;

                recibidos <= recibidos + 1;
            end if;
        end if;
    end process;

    -- Pausas de salida
    process(clk)
        variable count : integer := 0;
    begin
        if falling_edge(clk) then
            if rst = '1' then
                count := 0;
                subcarrier_ready <= '0';
            else
                count := count + 1;
                if count mod 11 < 7 then
                    subcarrier_ready <= '1';
                else
                    subcarrier_ready <= '0';
                end if;
            end if;
        end if;
    end process;

    process
    begin
        rst <= '1';
        wait for 100 ns;
        wait until falling_edge(clk);
        rst <= '0';

        wait until recibidos = 2752 for 500 us;

        assert recibidos = 2752
            report "No llegaron las 2752 subportadoras"
            severity failure;

        assert enviados = 2048
            report "No se consumieron 2048 simbolos"
            severity failure;

        assert tramas = 43
            report "Numero de tramas incorrecto"
            severity failure;

        assert errores = 0
            report "Errores de datos OFDM"
            severity failure;

        report "TEST ENSAMBLADOR OFDM SUPERADO"
            severity note;

        report "43 TRAMAS, 2752 SUBPORTADORAS"
            severity note;

        report "2048 DATOS, 16 PADDING, 0 ERRORES"
            severity note;

        stop;
        wait;
    end process;

end Behavioral;
