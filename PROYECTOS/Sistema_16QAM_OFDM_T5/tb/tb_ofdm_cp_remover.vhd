library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use STD.ENV.ALL;

entity tb_ofdm_cp_remover is
end entity;

architecture TB of tb_ofdm_cp_remover is
    constant HALF       : time := 2358 ps;
    constant NUM_TRAMAS : integer := 3;
    constant ENTRADAS   : integer := NUM_TRAMAS * 80;
    constant SALIDAS    : integer := NUM_TRAMAS * 64;

    signal clk, rst              : std_logic := '0';
    signal in_valid, in_ready    : std_logic := '0';
    signal in_last               : std_logic := '0';
    signal out_valid, out_ready  : std_logic := '0';
    signal out_last              : std_logic := '0';
    signal in_i, in_q            : signed(23 downto 0) := (others => '0');
    signal out_i, out_q          : signed(23 downto 0);
    signal done, error_protocol  : std_logic;
    signal recibidos, enviados  : integer := 0;
    signal pausas_entrada        : integer := 0;
    signal pausas_salida         : integer := 0;
begin
    clk <= not clk after HALF;

    DUT : entity work.ofdm_cp_remover
        generic map(G_NUM_FRAMES => NUM_TRAMAS)
        port map (
            clk => clk, rst => rst,
            in_i => in_i, in_q => in_q,
            in_valid => in_valid, in_ready => in_ready, in_last => in_last,
            out_i => out_i, out_q => out_q,
            out_valid => out_valid, out_ready => out_ready, out_last => out_last,
            done => done, error_protocol => error_protocol
        );

    -- El consumidor detiene periodicamente la transferencia.
    READY_STIM : process(clk)
        variable ciclo : natural := 0;
    begin
        if rising_edge(clk) then
            if rst = '1' then
                ciclo := 0;
                out_ready <= '0';
            else
                ciclo := ciclo + 1;
                if (ciclo mod 11) < 4 then
                    out_ready <= '0';
                else
                    out_ready <= '1';
                end if;
            end if;
        end if;
    end process;

    STIMULUS : process
        variable v : integer;
    begin
        rst <= '1';
        wait for 100 ns;
        wait until falling_edge(clk);
        rst <= '0';

        for t in 0 to NUM_TRAMAS - 1 loop
            for pos in 0 to 79 loop
                wait until falling_edge(clk);
                in_valid <= '1';
                -- Durante CP se transmiten muestras arbitrarias/distingibles.
                -- En datos utiles, v identifica de manera univoca trama y muestra.
                if pos < 16 then
                    v := -(10000 + 100*t + pos);
                else
                    v := 1000*t + (pos - 16);
                end if;
                in_i <= to_signed(v, 24);
                in_q <= to_signed(-v, 24);
                if pos = 79 then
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
        assert done = '1' report "TIMEOUT CP REMOVER" severity failure;
        wait until falling_edge(clk);
        assert enviados = ENTRADAS report "Faltan muestras de entrada" severity failure;
        assert recibidos = SALIDAS report "Faltan muestras utiles de salida" severity failure;
        assert error_protocol = '0' report "TLAST de entrada incorrecto" severity failure;
        assert pausas_salida > 0 and pausas_entrada > 0
            report "No se han ejercitado todas las pausas AXI" severity failure;
        report "============================================" severity note;
        report "TEST CP REMOVER AISLADO SUPERADO" severity note;
        report "3 TRAMAS: 240 ENTRADAS -> 192 SALIDAS" severity note;
        report "CP=16 DESCARTADO, I/Q Y TLAST CORRECTOS" severity note;
        report "BACKPRESSURE VERIFICADO, 0 ERRORES" severity note;
        report "============================================" severity note;
        stop;
        wait;
    end process;

    MONITOR : process(clk)
        variable t, p, v : integer;
    begin
        if rising_edge(clk) then
            if rst = '1' then
                enviados <= 0;
                recibidos <= 0;
                pausas_entrada <= 0;
                pausas_salida  <= 0;
            else
                if in_valid = '1' and in_ready = '0' then
                    pausas_entrada <= pausas_entrada + 1;
                end if;
                if out_valid = '1' and out_ready = '0' then
                    pausas_salida <= pausas_salida + 1;
                end if;
                if in_valid = '1' and in_ready = '1' then
                    assert enviados < ENTRADAS report "Entrada sobrante" severity failure;
                    enviados <= enviados + 1;
                end if;
                if out_valid = '1' and out_ready = '1' then
                    assert recibidos < SALIDAS report "Salida sobrante" severity failure;
                    t := recibidos / 64;
                    p := recibidos mod 64;
                    v := t * 1000 + p;
                    assert out_i = to_signed(v, 24)
                        report "ERROR I: trama=" & integer'image(t) &
                               " indice=" & integer'image(p) severity failure;
                    assert out_q = to_signed(-v, 24)
                        report "ERROR Q: trama=" & integer'image(t) &
                               " indice=" & integer'image(p) severity failure;
                    if p = 63 then
                        assert out_last = '1' report "Falta TLAST en muestra 63" severity failure;
                    else
                        assert out_last = '0' report "TLAST adelantado" severity failure;
                    end if;
                    recibidos <= recibidos + 1;
                end if;
            end if;
        end if;
    end process;

    WATCHDOG : process
    begin
        wait for 110 us;
        assert done = '1' report "TIMEOUT GENERAL CP REMOVER" severity failure;
        wait;
    end process;
end architecture TB;
