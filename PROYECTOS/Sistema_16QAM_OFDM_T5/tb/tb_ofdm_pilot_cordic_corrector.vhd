library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use IEEE.MATH_REAL.ALL;
use STD.ENV.ALL;

-- Testbench aislado: 2 tramas, pilotos y 16QAM rotados +0.35 rad.
-- Las funciones trigonométricas se usan SOLO en el testbench.
entity tb_ofdm_pilot_cordic_corrector is end entity;
architecture TB of tb_ofdm_pilot_cordic_corrector is
    constant HALF : time := 2358 ps;
    constant PHI : real := 0.35;
    signal clk : std_logic := '0';
    signal rst : std_logic := '1';
    signal in_i, in_q, out_i, out_q : signed(23 downto 0) := (others=>'0');
    signal in_valid, in_ready, in_last, in_is_pilot : std_logic := '0';
    signal out_valid, out_ready, out_last, out_is_pilot : std_logic := '0';
    signal phase_q16 : signed(31 downto 0);
    signal phase_valid, done, error_protocol : std_logic;
    signal sent, received, phases, stalls : integer := 0;
    signal test_done : std_logic := '0';

    function level(i : integer) return integer is
    begin
        case i mod 4 is
            when 0 => return -3;
            when 1 => return -1;
            when 2 => return 1;
            when others => return 3;
        end case;
    end function;
    function orig_i(pos : integer) return integer is
    begin
        if pos < 4 then return 64; end if;
        return 64*level(pos-4);
    end function;
    function orig_q(pos : integer) return integer is
    begin
        if pos < 4 then return 64; end if;
        return 64*level((pos-4)/4);
    end function;
begin
    clk <= not clk after HALF;
    DUT : entity work.ofdm_pilot_cordic_corrector
        generic map (G_NUM_FRAMES=>2)
        port map (
            clk=>clk, rst=>rst, in_i=>in_i, in_q=>in_q,
            in_valid=>in_valid, in_ready=>in_ready, in_last=>in_last,
            in_is_pilot=>in_is_pilot,
            out_i=>out_i, out_q=>out_q, out_valid=>out_valid,
            out_ready=>out_ready, out_last=>out_last,
            out_is_pilot=>out_is_pilot,
            phase_q16=>phase_q16, phase_valid=>phase_valid,
            done=>done, error_protocol=>error_protocol
        );

    READY_DRIVER : process(clk)
        variable tick : natural := 0;
    begin
        if rising_edge(clk) then
            if rst='1' then tick:=0; out_ready<='0';
            else
                tick:=tick+1;
                if tick mod 29 < 10 then out_ready<='0';
                else out_ready<='1'; end if;
            end if;
        end if;
    end process;

    MONITOR : process(clk)
        variable pos : integer;
        variable stalled : boolean := false;
        variable hi,hq : signed(23 downto 0);
        variable hl,hp : std_logic;
    begin
        if rising_edge(clk) then
            if rst='1' then
                received<=0; phases<=0; stalls<=0; stalled:=false;
            else
                if phase_valid='1' then
                    assert abs(to_integer(phase_q16)-22938) < 2500
                      report "Fase CORDIC fuera de tolerancia (Q16)" severity failure;
                    phases<=phases+1;
                end if;
                if stalled then
                    assert out_valid='1' and out_i=hi and out_q=hq and
                        out_last=hl and out_is_pilot=hp
                      report "Violacion AXI: muestra cambio con READY=0"
                      severity failure;
                end if;
                stalled:=(out_valid='1' and out_ready='0');
                if stalled then
                    hi:=out_i; hq:=out_q; hl:=out_last; hp:=out_is_pilot;
                    stalls<=stalls+1;
                end if;
                if out_valid='1' and out_ready='1' then
                    assert received<104 report "Salidas extra" severity failure;
                    pos:=received mod 52;
                    assert abs(to_integer(out_i)-orig_i(pos)) <= 12
                      report "CORDIC I incorrecta: salida=" & integer'image(received)
                      severity failure;
                    assert abs(to_integer(out_q)-orig_q(pos)) <= 12
                      report "CORDIC Q incorrecta: salida=" & integer'image(received)
                      severity failure;
                    if pos<4 then
                        assert out_is_pilot='1' report "Piloto no marcado" severity failure;
                    else
                        assert out_is_pilot='0' report "Dato marcado como piloto" severity failure;
                    end if;
                    if pos=51 then
                        assert out_last='1' report "Falta TLAST" severity failure;
                    else
                        assert out_last='0' report "TLAST adelantado" severity failure;
                    end if;
                    received<=received+1;
                end if;
            end if;
        end if;
    end process;

    STIMULUS : process
        variable i0, q0 : integer;
    begin
        wait for 200 ns;
        wait until falling_edge(clk);
        rst<='0';
        for frame in 0 to 1 loop
            for p in 0 to 51 loop
                i0:=orig_i(p);
                q0:=orig_q(p);
                wait until falling_edge(clk);
                in_i<=to_signed(integer(round(real(i0)*cos(PHI)-real(q0)*sin(PHI))),24);
                in_q<=to_signed(integer(round(real(i0)*sin(PHI)+real(q0)*cos(PHI))),24);
                if p<4 then in_is_pilot<='1'; else in_is_pilot<='0'; end if;
                if p=51 then in_last<='1'; else in_last<='0'; end if;
                in_valid<='1';
                loop
                    wait until rising_edge(clk);
                    exit when in_ready='1';
                end loop;
                sent<=sent+1;
            end loop;
        end loop;
        wait until falling_edge(clk);
        in_valid<='0'; in_last<='0'; in_is_pilot<='0';
        wait until done='1' for 100 us;
        assert done='1' report "Timeout CORDIC aislado" severity failure;
        wait until falling_edge(clk);
        assert sent=104 and received=104 report "Contadores CORDIC aislado" severity failure;
        assert phases=2 report "Faltan las dos estimaciones de fase" severity failure;
        assert stalls>0 report "No se ejercito backpressure" severity failure;
        assert error_protocol='0' report "Error de protocolo del CORDIC" severity failure;
        test_done<='1';
        report "TEST CORDIC AISLADO SUPERADO: 2 TRAMAS, 104 SIMBOLOS" severity note;
        report "FASE +0.35 ESTIMADA Y CORREGIDA; I/Q +/-12, TLAST/READY OK" severity note;
        stop;
        wait;
    end process;
    WATCHDOG : process
    begin
        wait for 120 us;
        assert test_done='1' report "TIMEOUT GENERAL CORDIC" severity failure;
        wait;
    end process;
end architecture;
