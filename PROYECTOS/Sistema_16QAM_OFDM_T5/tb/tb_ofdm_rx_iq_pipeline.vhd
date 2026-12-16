library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use STD.ENV.ALL;

-- Test aislado del registro IQ: dos tramas de 52 simbolos, con pausas.
-- Verifica cada I/Q, LAST y PILOT por orden de handshake.
entity tb_ofdm_rx_iq_pipeline is end entity;

architecture TB of tb_ofdm_rx_iq_pipeline is
    constant HALF : time := 2358 ps;
    constant N : integer := 104;
    signal clk : std_logic := '0';
    signal rst : std_logic := '1';
    signal in_i, in_q, out_i, out_q : signed(23 downto 0) := (others=>'0');
    signal in_valid, in_ready, in_last, in_is_pilot : std_logic := '0';
    signal out_valid, out_ready, out_last, out_is_pilot : std_logic := '0';
    signal received : integer range 0 to N := 0;
    signal test_done : std_logic := '0';
begin
    clk <= not clk after HALF;

    DUT : entity work.ofdm_rx_iq_pipeline
        port map (
            clk=>clk, rst=>rst,
            in_i=>in_i, in_q=>in_q,
            in_valid=>in_valid, in_ready=>in_ready,
            in_last=>in_last, in_is_pilot=>in_is_pilot,
            out_i=>out_i, out_q=>out_q,
            out_valid=>out_valid, out_ready=>out_ready,
            out_last=>out_last, out_is_pilot=>out_is_pilot
        );

    READY_DRIVER : process
        variable n : integer := 0;
    begin
        wait until falling_edge(clk);
        if rst='1' then
            n:=0;
            out_ready<='0';
        else
            n:=n+1;
            if (n mod 19)<9 then out_ready<='0';
            else out_ready<='1'; end if;
        end if;
    end process;

    STIMULUS : process
    begin
        wait for 50 ns;
        wait until falling_edge(clk);
        rst<='0';
        for k in 0 to N-1 loop
            wait until falling_edge(clk);
            in_i<=to_signed(k*3-120,24);
            in_q<=to_signed(95-2*k,24);
            in_valid<='1';
            if (k mod 52)=51 then in_last<='1'; else in_last<='0'; end if;
            if (k mod 52)<4 then in_is_pilot<='1';
            else in_is_pilot<='0'; end if;
            loop
                wait until rising_edge(clk);
                exit when in_ready='1';
            end loop;
        end loop;
        wait until falling_edge(clk);
        in_valid<='0';
        in_last<='0';
        in_is_pilot<='0';

        wait until received=N for 10 us;
        assert received=N report "TIMEOUT: faltan muestras RX IQ PIPELINE" severity failure;
        wait until falling_edge(clk);
        test_done<='1';
        report "TEST REGISTRO AXI IQ SUPERADO: 104/104, TLAST, PILOTOS, BACKPRESSURE OK" severity note;
        stop;
        wait;
    end process;

    CHECKER : process(clk)
        variable idx : integer := 0;
        variable stalled : boolean := false;
        variable held_i, held_q : signed(23 downto 0);
        variable held_last, held_pilot : std_logic;
        variable exp_last, exp_pilot : std_logic;
    begin
        if rising_edge(clk) then
            if rst='1' then
                idx:=0;
                received<=0;
                stalled:=false;
            else
                if stalled then
                    assert out_valid='1' and
                           out_i=held_i and out_q=held_q and
                           out_last=held_last and out_is_pilot=held_pilot
                        report "Se altero salida mientras OUT_READY=0" severity failure;
                end if;

                stalled:=(out_valid='1' and out_ready='0');
                if stalled then
                    held_i:=out_i; held_q:=out_q;
                    held_last:=out_last; held_pilot:=out_is_pilot;
                end if;

                if out_valid='1' and out_ready='1' then
                    assert idx<N report "Muestras extra" severity failure;
                    if (idx mod 52)=51 then exp_last:='1';
                    else exp_last:='0'; end if;
                    if (idx mod 52)<4 then exp_pilot:='1';
                    else exp_pilot:='0'; end if;
                    assert out_i=to_signed(idx*3-120,24) and
                           out_q=to_signed(95-2*idx,24) and
                           out_last=exp_last and out_is_pilot=exp_pilot
                        report "Diferencia en muestra " & integer'image(idx)
                        severity failure;
                    idx:=idx+1;
                    received<=idx;
                end if;
            end if;
        end if;
    end process;

    WATCHDOG : process
    begin
        wait for 15 us;
        assert test_done='1' report "TIMEOUT general del registro AXI IQ" severity failure;
        wait;
    end process;
end architecture;
