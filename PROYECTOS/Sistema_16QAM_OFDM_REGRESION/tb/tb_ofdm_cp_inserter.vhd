library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use STD.ENV.ALL;

entity tb_ofdm_cp_inserter is
end entity;

architecture TB of tb_ofdm_cp_inserter is
    constant HALF          : time := 2358 ps;
    constant NUM_TRAMAS    : integer := 3;
    constant TOTAL_SALIDAS : integer := NUM_TRAMAS * 80;
    signal clk          : std_logic := '0';
    signal rst          : std_logic := '1';
    signal in_i, in_q   : signed(23 downto 0) := (others => '0');
    signal in_valid     : std_logic := '0';
    signal in_ready     : std_logic;
    signal in_last      : std_logic := '0';
    signal out_i, out_q : signed(23 downto 0);
    signal out_valid    : std_logic;
    signal out_ready    : std_logic := '0';
    signal out_last     : std_logic;
    signal done         : std_logic;
    signal error_proto  : std_logic;
    signal recibidos    : integer range 0 to TOTAL_SALIDAS := 0;
begin
    clk <= not clk after HALF;

    DUT : entity work.ofdm_cp_inserter
        generic map (G_NUM_FRAMES => NUM_TRAMAS)
        port map (
            clk => clk, rst => rst,
            in_i => in_i, in_q => in_q,
            in_valid => in_valid, in_ready => in_ready, in_last => in_last,
            out_i => out_i, out_q => out_q,
            out_valid => out_valid, out_ready => out_ready,
            out_last => out_last,
            done => done, error_protocol => error_proto
        );

    -- Pausas periodicas en el consumidor para probar backpressure.
    READY_STIM : process (clk)
        variable ciclo : integer := 0;
    begin
        if rising_edge(clk) then
            if rst = '1' then
                ciclo := 0;
                out_ready <= '0';
            else
                ciclo := ciclo + 1;
                if (ciclo mod 9) < 3 then
                    out_ready <= '0';
                else
                    out_ready <= '1';
                end if;
            end if;
        end if;
    end process;

    STIMULUS : process
    begin
        wait for 100 ns;
        wait until falling_edge(clk);
        rst <= '0';

        for trama in 0 to NUM_TRAMAS - 1 loop
            for n in 0 to 63 loop
                wait until falling_edge(clk);
                in_valid <= '1';
                in_i <= to_signed(1000 * trama + n, 24);
                in_q <= to_signed(-(1000 * trama + n), 24);
                if n = 63 then
                    in_last <= '1';
                else
                    in_last <= '0';
                end if;
                loop
                    wait until rising_edge(clk);
                    exit when in_ready = '1';
                end loop;
            end loop;
        end loop;

        wait until falling_edge(clk);
        in_valid <= '0';
        in_last  <= '0';

        wait until done = '1' for 100 us;
        assert done = '1' report "TIMEOUT CP" severity failure;
        wait until falling_edge(clk);
        assert recibidos = TOTAL_SALIDAS
            report "ERROR: no hay 240 muestras en salida" severity failure;
        assert error_proto = '0'
            report "ERROR: TLAST de entrada incorrecto" severity failure;
        report "TEST CP AISLADO SUPERADO: 3 tramas, 240 muestras, CP=16, backpressure OK"
            severity note;
        stop;
        wait;
    end process;

    MONITOR : process (clk)
        variable trama : integer;
        variable pos   : integer;
        variable src   : integer;
        variable valor : integer;
    begin
        if rising_edge(clk) then
            if rst = '1' then
                recibidos <= 0;
            elsif out_valid = '1' and out_ready = '1' then
                assert recibidos < TOTAL_SALIDAS
                    report "ERROR: muestras CP sobrantes" severity failure;
                trama := recibidos / 80;
                pos   := recibidos mod 80;
                if pos < 16 then
                    src := 48 + pos;
                else
                    src := pos - 16;
                end if;
                valor := 1000 * trama + src;
                assert out_i = to_signed(valor, 24)
                    report "ERROR NUMERICO EN I: trama=" & integer'image(trama) &
                           " pos=" & integer'image(pos) severity failure;
                assert out_q = to_signed(-valor, 24)
                    report "ERROR NUMERICO EN Q: trama=" & integer'image(trama) &
                           " pos=" & integer'image(pos) severity failure;
                if pos = 79 then
                    assert out_last = '1' report "ERROR: falta TLAST CP" severity failure;
                else
                    assert out_last = '0' report "ERROR: TLAST CP adelantado" severity failure;
                end if;
                recibidos <= recibidos + 1;
            end if;
        end if;
    end process;

    WATCHDOG : process
    begin
        wait for 110 us;
        assert done = '1' report "TIMEOUT GENERAL CP" severity failure;
        wait;
    end process;
end architecture TB;
