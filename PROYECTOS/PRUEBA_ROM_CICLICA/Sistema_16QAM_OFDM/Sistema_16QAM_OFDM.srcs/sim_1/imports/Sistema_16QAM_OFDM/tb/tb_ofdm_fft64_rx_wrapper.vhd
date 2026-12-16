library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use STD.ENV.ALL;

-- Dos tramas de 64 puntos:
-- 0: impulso 16 en n=0 -> FFT = 16 en todas las 64 subportadoras.
-- 1: senal constante 1+j -> DC = 64+64j; resto = 0.
-- La salida esta en orden fftshift: DC en posicion 32 (base 0).
entity tb_ofdm_fft64_rx_wrapper is end entity;

architecture TB of tb_ofdm_fft64_rx_wrapper is
    constant HALF : time := 2358 ps;
    signal clk : std_logic := '0';
    signal rst : std_logic := '1';
    signal in_i, in_q : signed(23 downto 0) := (others => '0');
    signal in_valid, in_ready, in_last : std_logic := '0';
    signal out_i, out_q : signed(23 downto 0);
    signal out_valid, out_ready, out_last : std_logic;
    signal done, error_protocol : std_logic;
    signal sent : integer range 0 to 128 := 0;
    signal received : integer range 0 to 128 := 0;
    signal pauses : integer := 0;
    signal test_done : std_logic := '0';
begin
    clk <= not clk after HALF;

    DUT : entity work.ofdm_fft64_rx_wrapper
        generic map (G_NUM_FRAMES => 2)
        port map (
            clk => clk, rst => rst,
            in_i => in_i, in_q => in_q,
            in_valid => in_valid, in_ready => in_ready, in_last => in_last,
            out_i => out_i, out_q => out_q,
            out_valid => out_valid, out_ready => out_ready, out_last => out_last,
            done => done, error_protocol => error_protocol
        );

    -- El estimulo permanece estable mientras la FFT desactiva READY.
    in_valid <= '1' when sent < 128 and rst = '0' else '0';
    in_last  <= '1' when sent < 128 and (sent mod 64) = 63 else '0';
    in_i     <= to_signed(16,24) when sent = 0 else
                to_signed(1,24) when sent >= 64 and sent < 128 else
                (others => '0');
    in_q     <= to_signed(1,24) when sent >= 64 and sent < 128 else
                (others => '0');

    PROCESS_READY : process(clk)
        variable tick : integer := 0;
    begin
        if rising_edge(clk) then
            if rst = '1' then
                tick := 0;
                out_ready <= '0';
            else
                tick := tick + 1;
                if (tick mod 13) < 4 then
                    out_ready <= '0';
                else
                    out_ready <= '1';
                end if;
            end if;
        end if;
    end process;

    MONITOR : process(clk)
        variable pos, f : integer;
        variable exp_i, exp_q : integer;
        variable prev_stall : boolean := false;
        variable old_i, old_q : signed(23 downto 0);
        variable old_last : std_logic;
    begin
        if rising_edge(clk) then
            if rst = '1' then
                sent <= 0;
                received <= 0;
                pauses <= 0;
                prev_stall := false;
            else
                if prev_stall then
                    assert out_valid = '1' and out_i = old_i and
                           out_q = old_q and out_last = old_last
                        report "AXI: FFT cambia su salida estando bloqueada" severity failure;
                end if;
                prev_stall := (out_valid = '1' and out_ready = '0');
                if prev_stall then
                    old_i := out_i;
                    old_q := out_q;
                    old_last := out_last;
                    pauses <= pauses + 1;
                end if;
                if in_valid = '1' and in_ready = '1' then
                    sent <= sent + 1;
                end if;
                if out_valid = '1' and out_ready = '1' then
                    assert received < 128 report "FFT entrega muestras extra" severity failure;
                    f := received / 64;
                    pos := received mod 64;
                    exp_i := 0;
                    exp_q := 0;
                    if f = 0 then
                        exp_i := 16;
                    elsif f = 1 and pos = 32 then
                        exp_i := 64;
                        exp_q := 64;
                    end if;
                    -- Margen numerico reducido: la FFT IP opera en punto fijo.
                    assert abs(to_integer(out_i) - exp_i) <= 2
                        report "FFT I incorrecta en salida " & integer'image(received) &
                               "; obtenido " & integer'image(to_integer(out_i)) &
                               "; esperado " & integer'image(exp_i) severity failure;
                    assert abs(to_integer(out_q) - exp_q) <= 2
                        report "FFT Q incorrecta en salida " & integer'image(received) &
                               "; obtenido " & integer'image(to_integer(out_q)) &
                               "; esperado " & integer'image(exp_q) severity failure;
                    if pos = 63 then
                        assert out_last = '1' report "Falta TLAST FFT" severity failure;
                    else
                        assert out_last = '0' report "TLAST FFT anticipado" severity failure;
                    end if;
                    received <= received + 1;
                end if;
            end if;
        end if;
    end process;

    STIMULUS : process
    begin
        wait for 200 ns;
        wait until falling_edge(clk);
        rst <= '0';
        wait until done = '1' for 100 us;
        assert done = '1' report "TIMEOUT FFT RX aislada" severity failure;
        wait until falling_edge(clk);
        assert sent = 128 and received = 128
            report "No se han procesado 128 entradas/salidas" severity failure;
        assert pauses > 0 report "Falta prueba de backpressure" severity failure;
        assert error_protocol = '0' report "Error de protocolo FFT" severity failure;
        test_done <= '1';
        report "=====================================" severity note;
        report "TEST FFT RX AISLADO SUPERADO" severity note;
        report "2 TRAMAS, 128 MUESTRAS, ORDEN FFTSHIFT" severity note;
        report "IMPULSO, DC, TLAST Y BACKPRESSURE OK" severity note;
        report "0 ERRORES DE PROTOCOLO" severity note;
        report "=====================================" severity note;
        stop;
        wait;
    end process;

    WATCHDOG : process
    begin
        wait for 105 us;
        assert test_done = '1' report "TIMEOUT GENERAL FFT RX" severity failure;
        wait;
    end process;
end architecture;
