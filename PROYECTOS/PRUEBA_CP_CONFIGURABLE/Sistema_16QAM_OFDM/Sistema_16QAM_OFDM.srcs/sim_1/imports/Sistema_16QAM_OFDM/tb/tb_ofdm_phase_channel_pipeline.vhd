library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use STD.ENV.ALL;

-- Prueba autocheck del canal con pipeline: 3 tramas de 80 muestras.
-- Scoreboard numerico exacto respecto a la funcion original, incluyendo
-- saturacion, TLAST, pausas de salida, estabilidad de datos y drenaje final.
entity tb_ofdm_phase_channel_pipeline is
end entity;

architecture TEST of tb_ofdm_phase_channel_pipeline is
    constant HALF : time := 2358 ps;
    constant N_FRAMES : positive := 3;
    constant TOTAL : natural := N_FRAMES * 80;
    constant COS_Q15 : signed(15 downto 0) := to_signed(30781, 16);
    constant SIN_Q15 : signed(15 downto 0) := to_signed(11236, 16);
    constant HALF_Q15 : signed(40 downto 0) := to_signed(16384, 41);

    function test_i(k : natural) return signed is
        variable x : integer;
    begin
        case k mod 13 is
            when 0 => x :=  8388607;
            when 1 => x := -8388608;
            when 2 => x :=  8388607;
            when 3 => x := -8388608;
            when others => x := (integer(k) * 7919) mod 120001 - 60000;
        end case;
        return to_signed(x, 24);
    end function;

    function test_q(k : natural) return signed is
        variable x : integer;
    begin
        case k mod 13 is
            when 0 => x :=  8388607;
            when 1 => x := -8388608;
            when 2 => x := -8388608;
            when 3 => x :=  8388607;
            when others => x := (integer(k) * 3557) mod 100003 - 50000;
        end case;
        return to_signed(x, 24);
    end function;

    -- Referencia COPIADA de la aritmetica de la version sin pipeline.
    function rotate_ref(a, b : signed(23 downto 0); minus : boolean)
        return signed is
        variable pc, ps : signed(39 downto 0);
        variable accum, scaled : signed(40 downto 0);
    begin
        pc := a * COS_Q15;
        ps := b * SIN_Q15;
        if minus then
            accum := resize(pc, 41) - resize(ps, 41);
        else
            accum := resize(pc, 41) + resize(ps, 41);
        end if;
        scaled := shift_right(accum + HALF_Q15, 15);
        if scaled > to_signed(8388607, 41) then
            return to_signed(8388607, 24);
        elsif scaled < to_signed(-8388608, 41) then
            return to_signed(-8388608, 24);
        else
            return resize(scaled, 24);
        end if;
    end function;

    signal clk : std_logic := '0';
    signal rst : std_logic := '1';
    signal in_i, in_q : signed(23 downto 0) := (others => '0');
    signal in_valid, in_ready, in_last : std_logic := '0';
    signal out_i, out_q : signed(23 downto 0);
    signal out_valid, out_ready, out_last : std_logic := '0';
    signal done, error_protocol : std_logic;
    signal sent, received, stalls : natural := 0;
begin
    clk <= not clk after HALF;

    DUT : entity work.ofdm_phase_channel
        generic map (G_NUM_FRAMES => N_FRAMES)
        port map (
            clk => clk, rst => rst,
            in_i => in_i, in_q => in_q,
            in_valid => in_valid, in_ready => in_ready, in_last => in_last,
            out_i => out_i, out_q => out_q,
            out_valid => out_valid, out_ready => out_ready, out_last => out_last,
            done => done, error_protocol => error_protocol
        );

    RESET_PROC : process
    begin
        wait for 10 * HALF * 2;
        wait until falling_edge(clk);
        rst <= '0';
        wait;
    end process;

    -- Los datos permanecen estables durante cualquier bloqueo de entrada.
    INPUT_DRIVE : process(clk)
        variable tick : natural := 0;
    begin
        if falling_edge(clk) then
            if rst = '1' then
                in_i <= (others => '0');
                in_q <= (others => '0');
                in_valid <= '0';
                in_last <= '0';
                out_ready <= '0';
                tick := 0;
            else
                if sent < TOTAL then
                    in_i <= test_i(sent);
                    in_q <= test_q(sent);
                    in_valid <= '1';
                    if sent mod 80 = 79 then
                        in_last <= '1';
                    else
                        in_last <= '0';
                    end if;
                else
                    in_valid <= '0';
                    in_last <= '0';
                end if;

                -- Bloqueos periodicos del destino: 6 ciclos de cada 17.
                if tick mod 17 < 6 then
                    out_ready <= '0';
                else
                    out_ready <= '1';
                end if;
                tick := tick + 1;
            end if;
        end if;
    end process;

    SCOREBOARD : process(clk)
        variable was_stalled_out : boolean := false;
        variable hold_i, hold_q : signed(23 downto 0) := (others => '0');
        variable hold_last : std_logic := '0';
        variable was_stalled_in : boolean := false;
        variable hold_in_i, hold_in_q : signed(23 downto 0) := (others => '0');
        variable hold_in_last : std_logic := '0';
    begin
        if rising_edge(clk) then
            if rst = '1' then
                sent <= 0;
                received <= 0;
                stalls <= 0;
                was_stalled_out := false;
                was_stalled_in := false;
            else
                if was_stalled_out then
                    assert out_valid = '1' and out_i = hold_i and
                           out_q = hold_q and out_last = hold_last
                      report "Salida AXI cambia mientras OUT_READY=0" severity failure;
                end if;
                was_stalled_out := (out_valid = '1' and out_ready = '0');
                if was_stalled_out then
                    hold_i := out_i;
                    hold_q := out_q;
                    hold_last := out_last;
                    stalls <= stalls + 1;
                end if;

                if was_stalled_in then
                    assert in_valid = '1' and in_i = hold_in_i and
                           in_q = hold_in_q and in_last = hold_in_last
                      report "Entrada AXI cambia mientras IN_READY=0" severity failure;
                end if;
                was_stalled_in := (in_valid = '1' and in_ready = '0');
                if was_stalled_in then
                    hold_in_i := in_i;
                    hold_in_q := in_q;
                    hold_in_last := in_last;
                end if;

                if in_valid = '1' and in_ready = '1' then
                    assert sent < TOTAL report "Entrada adicional" severity failure;
                    assert in_i = test_i(sent) and in_q = test_q(sent)
                      report "Datos de entrada no esperados" severity failure;
                    if sent mod 80 = 79 then
                        assert in_last = '1'
                          report "TLAST entrada ausente" severity failure;
                    else
                        assert in_last = '0'
                          report "TLAST entrada adelantado" severity failure;
                    end if;
                    sent <= sent + 1;
                end if;

                if out_valid = '1' and out_ready = '1' then
                    assert received < TOTAL report "Salida adicional" severity failure;
                    assert out_i = rotate_ref(test_i(received), test_q(received), true)
                      report "ERROR EXACTITUD I en muestra " & integer'image(received)
                      severity failure;
                    assert out_q = rotate_ref(test_q(received), test_i(received), false)
                      report "ERROR EXACTITUD Q en muestra " & integer'image(received)
                      severity failure;
                    if received mod 80 = 79 then
                        assert out_last = '1'
                          report "TLAST salida ausente" severity failure;
                    else
                        assert out_last = '0'
                          report "TLAST salida adelantado" severity failure;
                    end if;
                    received <= received + 1;
                end if;

                assert error_protocol = '0'
                  report "Error protocolo indicado por el DUT" severity failure;
                if done = '1' then
                    assert sent = TOTAL and received = TOTAL
                      report "DONE prematuro, faltan muestras" severity failure;
                    assert out_valid = '0' and in_ready = '0'
                      report "DONE no coincide con pipeline vacio" severity failure;
                    assert stalls > 0 report "No hubo backpressure" severity failure;
                    report "TEST CANAL FASE PIPELINE SUPERADO: 3 TRAMAS, 240 MUESTRAS EXACTAS" severity note;
                    report "SATURACION, TLAST, READY, BACKPRESSURE Y DONE OK" severity note;
                    stop;
                end if;
            end if;
        end if;
    end process;

    WATCHDOG : process
    begin
        wait for 100 us;
        assert false report "TIMEOUT TEST CANAL FASE PIPELINE" severity failure;
        finish;
    end process;
end architecture;
