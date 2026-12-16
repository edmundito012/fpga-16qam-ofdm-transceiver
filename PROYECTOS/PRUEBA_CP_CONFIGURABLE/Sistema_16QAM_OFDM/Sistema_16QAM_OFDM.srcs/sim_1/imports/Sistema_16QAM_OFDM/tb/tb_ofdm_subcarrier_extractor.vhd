library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use STD.ENV.ALL;

-- Prueba aislada: 3 tramas de 64 -> 3*(4 pilotos + 48 datos).
-- Compara cada muestra contra el valor que se envio a su bin de entrada.
entity tb_ofdm_subcarrier_extractor is end entity;

architecture TB of tb_ofdm_subcarrier_extractor is
    constant HALF : time := 2358 ps;
    constant N_FRAMES : integer := 3;
    constant N_INPUT  : integer := 3 * 64;
    constant N_OUTPUT : integer := 3 * 52;
    type bin_array_t is array (natural range <>) of integer;
    constant PILOT_BINS : bin_array_t(0 to 3) := (12, 26, 38, 52);
    constant DATA_BINS : bin_array_t(0 to 47) := (
         6,  7,  8,  9, 10, 11, 13, 14,
        15, 16, 17, 18, 19, 20, 21, 22,
        23, 24, 25, 27, 28, 29, 30, 31,
        33, 34, 35, 36, 37, 39, 40, 41,
        42, 43, 44, 45, 46, 47, 48, 49,
        50, 51, 53, 54, 55, 56, 57, 58
    );
    signal clk : std_logic := '0';
    signal rst : std_logic := '1';
    signal in_i, in_q, out_i, out_q : signed(23 downto 0) := (others => '0');
    signal in_valid, in_ready, in_last : std_logic := '0';
    signal out_valid, out_ready, out_last, out_is_pilot : std_logic := '0';
    signal done, error_protocol : std_logic;
    signal enviados : integer range 0 to N_INPUT := 0;
    signal recibidos : integer range 0 to N_OUTPUT := 0;
    signal pausas : integer := 0;
    signal test_done : std_logic := '0';
begin
    clk <= not clk after HALF;

    DUT : entity work.ofdm_subcarrier_extractor
        generic map (G_NUM_FRAMES => N_FRAMES)
        port map (
            clk => clk, rst => rst,
            in_i => in_i, in_q => in_q,
            in_valid => in_valid, in_ready => in_ready, in_last => in_last,
            out_i => out_i, out_q => out_q,
            out_valid => out_valid, out_ready => out_ready,
            out_last => out_last, out_is_pilot => out_is_pilot,
            done => done, error_protocol => error_protocol
        );

    READY_STIM : process(clk)
        variable count : integer := 0;
    begin
        if rising_edge(clk) then
            if rst = '1' then
                count := 0;
                out_ready <= '0';
            else
                count := count + 1;
                if (count mod 13) < 5 then
                    out_ready <= '0';
                else
                    out_ready <= '1';
                end if;
            end if;
        end if;
    end process;

    MONITOR : process
        variable previous_stall : boolean := false;
        variable hold_i, hold_q : signed(23 downto 0);
        variable hold_last, hold_pilot : std_logic;
        variable pos, f, b : integer;
    begin
        loop
            wait until rising_edge(clk);
            if rst = '1' then
                enviados <= 0;
                recibidos <= 0;
                pausas <= 0;
                previous_stall := false;
            else
                if previous_stall then
                    assert out_valid = '1' and out_i = hold_i and
                           out_q = hold_q and out_last = hold_last and
                           out_is_pilot = hold_pilot
                        report "Salida alterada mientras READY=0" severity failure;
                end if;
                previous_stall := (out_valid = '1' and out_ready = '0');
                if previous_stall then
                    hold_i := out_i;
                    hold_q := out_q;
                    hold_last := out_last;
                    hold_pilot := out_is_pilot;
                    pausas <= pausas + 1;
                end if;

                if in_valid = '1' and in_ready = '1' then
                    assert enviados < N_INPUT report "Entradas de mas" severity failure;
                    if enviados mod 64 = 63 then
                        assert in_last = '1' report "TLAST entrada ausente" severity failure;
                    else
                        assert in_last = '0' report "TLAST entrada adelantado" severity failure;
                    end if;
                    enviados <= enviados + 1;
                end if;

                if out_valid = '1' and out_ready = '1' then
                    assert recibidos < N_OUTPUT report "Salidas de mas" severity failure;
                    f := recibidos / 52;
                    pos := recibidos mod 52;
                    if pos < 4 then
                        b := PILOT_BINS(pos);
                        assert out_is_pilot = '1' report "Falta marca PILOT" severity failure;
                    else
                        b := DATA_BINS(pos - 4);
                        assert out_is_pilot = '0' report "Marca PILOT incorrecta" severity failure;
                    end if;
                    assert to_integer(out_i) = (f * 1000 + b * 7 - 300) and
                           to_integer(out_q) = (-f * 700 - b * 5 + 150)
                        report "Error I/Q, bin=" & integer'image(b) severity failure;
                    if pos = 51 then
                        assert out_last = '1' report "Falta TLAST al acabar datos" severity failure;
                    else
                        assert out_last = '0' report "TLAST adelantado" severity failure;
                    end if;
                    recibidos <= recibidos + 1;
                end if;
            end if;
        end loop;
    end process;

    STIMULUS : process
    begin
        wait for 100 ns;
        wait until falling_edge(clk);
        rst <= '0';
        for f in 0 to N_FRAMES - 1 loop
            for b in 0 to 63 loop
                wait until falling_edge(clk);
                in_i <= to_signed(f * 1000 + b * 7 - 300, 24);
                in_q <= to_signed(-f * 700 - b * 5 + 150, 24);
                in_valid <= '1';
                if b = 63 then in_last <= '1';
                else in_last <= '0'; end if;
                loop
                    wait until rising_edge(clk);
                    exit when in_ready = '1';
                end loop;
            end loop;
        end loop;
        wait until falling_edge(clk);
        in_valid <= '0';
        in_last <= '0';
        wait until done = '1' for 100 us;
        assert done = '1' report "TIMEOUT extractor aislado" severity failure;
        wait until falling_edge(clk);
        assert enviados = N_INPUT and recibidos = N_OUTPUT
            report "Error de recuento aislado" severity failure;
        assert error_protocol = '0' report "Error de TLAST" severity failure;
        assert pausas > 0 report "No se probaron pausas" severity failure;
        test_done <= '1';
        wait for 0 ns; -- permite actualizar la marca antes de stop
        report "=======================================" severity note;
        report "TEST EXTRACTOR SUBPORTADORAS SUPERADO" severity note;
        report "3 TRAMAS: 192 BINS FFT -> 156 SALIDAS" severity note;
        report "12 PILOTOS, 144 DATOS, 36 NULAS DESCARTADAS" severity note;
        report "TODAS LAS MUESTRAS I/Q Y TLAST CORRECTAS" severity note;
        report "BACKPRESSURE OK, 0 ERRORES" severity note;
        report "=======================================" severity note;
        stop;
        wait;
    end process;

    WATCHDOG : process
    begin
        wait for 110 us;
        assert test_done = '1' report "TIMEOUT GENERAL extractor aislado" severity failure;
        wait;
    end process;
end architecture;
