library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use STD.ENV.ALL;

-- Prueba aislada: 3 tramas x 80 muestras, Q15 exacto,
-- retenciones AXI, reinicio y TLAST en 79, 159 y 239.
entity tb_ofdm_phase_channel is end entity;
architecture TB of tb_ofdm_phase_channel is
    constant HALF : time := 2358 ps;
    signal clk : std_logic := '0';
    signal rst : std_logic := '1';
    signal in_i, in_q, out_i, out_q : signed(23 downto 0) := (others=>'0');
    signal in_valid, in_ready, in_last : std_logic := '0';
    signal out_valid, out_ready, out_last : std_logic := '0';
    signal done, err : std_logic;
    signal sent : natural range 0 to 240 := 0;
    signal received : natural range 0 to 240 := 0;
    signal stalls : natural := 0;
    signal passed : std_logic := '0';

    function value_i(k: integer) return integer is
    begin return ((37*k + 17) mod 401)-200; end function;
    function value_q(k: integer) return integer is
    begin return ((53*k + 11) mod 391)-195; end function;
    function div_floor(n: integer; d: positive) return integer is
    begin
        if n >= 0 then return n/d;
        else return -((-n+d-1)/d);
        end if;
    end function;
    function ref_i(k: integer) return integer is
        variable s: integer;
    begin
        s := value_i(k)*30781 - value_q(k)*11236;
        return div_floor(s+16384, 32768);
    end function;
    function ref_q(k: integer) return integer is
        variable s: integer;
    begin
        s := value_q(k)*30781 + value_i(k)*11236;
        return div_floor(s+16384, 32768);
    end function;
begin
    clk <= not clk after HALF;
    DUT : entity work.ofdm_phase_channel
        generic map (G_NUM_FRAMES=>3)
        port map (
            clk=>clk, rst=>rst,
            in_i=>in_i, in_q=>in_q, in_valid=>in_valid,
            in_ready=>in_ready, in_last=>in_last,
            out_i=>out_i, out_q=>out_q, out_valid=>out_valid,
            out_ready=>out_ready, out_last=>out_last,
            done=>done, error_protocol=>err
        );
    READY_STIM : process(clk)
        variable c : natural := 0;
    begin
        if rising_edge(clk) then
            if rst='1' then c:=0; out_ready<='0';
            else
                c:=c+1;
                if (c mod 19)<7 then out_ready<='0';
                else out_ready<='1'; end if;
            end if;
        end if;
    end process;
    SENDER : process
    begin
        wait for 100 ns;
        wait until falling_edge(clk);
        rst <= '0';
        for k in 0 to 239 loop
            wait until falling_edge(clk);
            -- Inserta huecos de VALID entre algunas muestras.
            if (k mod 11)=0 then
                in_valid <= '0';
                wait until falling_edge(clk);
            end if;
            in_i <= to_signed(value_i(k),24);
            in_q <= to_signed(value_q(k),24);
            if (k mod 80)=79 then in_last<='1';
            else in_last<='0'; end if;
            in_valid <= '1';
            loop
                wait until rising_edge(clk);
                exit when in_ready='1';
            end loop;
            -- Se conserva VALID y el dato hasta ese flanco de handshake.
        end loop;
        wait until falling_edge(clk);
        in_valid<='0';
        in_last<='0';
        wait;
    end process;
    MONITOR : process(clk)
        variable held: boolean := false;
        variable hi,hq: signed(23 downto 0) := (others=>'0');
        variable hl: std_logic := '0';
    begin
        if rising_edge(clk) then
            if rst='1' then
                sent<=0; received<=0; stalls<=0; held:=false;
            else
                if in_valid='1' and in_ready='1' then
                    assert sent<240 report "Entrada extra de canal" severity failure;
                    sent<=sent+1;
                end if;
                if held then
                    assert out_valid='1' and out_i=hi and out_q=hq and out_last=hl
                        report "Salida no estable mientras READY=0" severity failure;
                end if;
                held := (out_valid='1' and out_ready='0');
                if held then
                    hi:=out_i; hq:=out_q; hl:=out_last;
                    stalls<=stalls+1;
                end if;
                if out_valid='1' and out_ready='1' then
                    assert received<240 report "Salida extra de canal" severity failure;
                    assert to_integer(out_i)=ref_i(received)
                        report "I rotada incorrecta en muestra " & integer'image(received)
                        severity failure;
                    assert to_integer(out_q)=ref_q(received)
                        report "Q rotada incorrecta en muestra " & integer'image(received)
                        severity failure;
                    if (received mod 80)=79 then
                        assert out_last='1' report "TLAST ausente" severity failure;
                    else
                        assert out_last='0' report "TLAST prematuro" severity failure;
                    end if;
                    received<=received+1;
                end if;
            end if;
        end if;
    end process;
    STIMULUS : process
    begin
        wait until done='1' for 80 us;
        assert done='1' report "TIMEOUT canal aislado" severity failure;
        wait until falling_edge(clk);
        assert sent=240 and received=240 report "Recuento de muestras incorrecto" severity failure;
        assert stalls>0 report "No se probaron pausas de READY" severity failure;
        assert err='0' report "Error de protocolo del canal" severity failure;
        passed<='1';
        report "TEST CANAL DE FASE +0.35 RAD AISLADO SUPERADO" severity note;
        report "3 TRAMAS, 240 ENTRADAS Y SALIDAS Q15 EXACTAS" severity note;
        report "TLAST, BACKPRESSURE Y ESTABILIDAD AXI OK" severity note;
        stop;
        wait;
    end process;
end architecture;