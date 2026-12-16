library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use STD.TEXTIO.ALL;
use STD.ENV.ALL;

-- Test integrado: imagen -> TX -> CP -> quitar CP -> FFT RX.
-- Cuenta muestras y TLAST, exporta la FFT sin escalar para comparar con MATLAB.
-- ATENCION: que pase este test no equivale todavia a BER=0.
entity tb_rom_fifo_qam_ofdm_ifft_cp_fft_rx_top is end entity;

architecture TB of tb_rom_fifo_qam_ofdm_ifft_cp_fft_rx_top is
    constant ROM_HALF : time := 8929 ps;
    constant PROC_HALF: time := 2358 ps;
    constant TOTAL    : integer := 43 * 64;
    signal clk_rom, clk_proc : std_logic := '0';
    signal rst : std_logic := '1';
    signal fft_ready : std_logic := '0';
    signal fft_i, fft_q : signed(23 downto 0);
    signal fft_valid, fft_last : std_logic;
    signal tx_done, cp_rem_done, fft_done : std_logic;
    signal fifo_overflow, fifo_underflow, error_protocol : std_logic;
    signal time_i, time_q : signed(23 downto 0);
    signal time_valid, time_ready, time_last : std_logic;
    signal entradas_fft : integer range 0 to TOTAL := 0;
    signal salidas_fft : integer range 0 to TOTAL := 0;
    signal tramas_in, tramas_out : integer range 0 to 43 := 0;
    signal pausas : integer := 0;
    signal test_done : std_logic := '0';
begin
    clk_rom  <= not clk_rom after ROM_HALF;
    clk_proc <= not clk_proc after PROC_HALF;

    DUT : entity work.rom_fifo_qam_ofdm_ifft_cp_fft_rx_top
        port map (
            clk_rom => clk_rom, clk_proc => clk_proc, rst => rst,
            fft_ready => fft_ready,
            fft_i => fft_i, fft_q => fft_q,
            fft_valid => fft_valid, fft_last => fft_last,
            tx_done => tx_done, cp_rem_done => cp_rem_done, fft_done => fft_done,
            fifo_overflow => fifo_overflow, fifo_underflow => fifo_underflow,
            error_protocol => error_protocol,
            time_i => time_i, time_q => time_q,
            time_valid => time_valid, time_ready => time_ready, time_last => time_last
        );

    READY_STIM : process(clk_proc)
        variable ciclo : integer := 0;
    begin
        if rising_edge(clk_proc) then
            if rst = '1' then
                ciclo := 0;
                fft_ready <= '0';
            else
                ciclo := ciclo + 1;
                if (ciclo mod 17) < 5 then
                    fft_ready <= '0';
                else
                    fft_ready <= '1';
                end if;
            end if;
        end if;
    end process;

    MONITOR : process
        file csv : text open write_mode is
          "./muestras_fft_rx_vivado.csv";
        variable l : line;
        variable prev_stall : boolean := false;
        variable hold_i, hold_q : signed(23 downto 0);
        variable hold_last : std_logic;
    begin
        write(l, string'("I,Q"));
        writeline(csv,l);
        loop
            wait until rising_edge(clk_proc);
            if rst = '1' then
                entradas_fft <= 0;
                salidas_fft <= 0;
                tramas_in <= 0;
                tramas_out <= 0;
                pausas <= 0;
                prev_stall := false;
            else
                if prev_stall then
                    assert fft_valid = '1' and fft_i = hold_i and
                           fft_q = hold_q and fft_last = hold_last
                        report "FFT salida cambio con READY=0" severity failure;
                end if;
                prev_stall := (fft_valid = '1' and fft_ready = '0');
                if prev_stall then
                    hold_i := fft_i;
                    hold_q := fft_q;
                    hold_last := fft_last;
                    pausas <= pausas + 1;
                end if;
                if time_valid = '1' and time_ready = '1' then
                    assert entradas_fft < TOTAL report "Demasiadas entradas FFT" severity failure;
                    if (entradas_fft mod 64) = 63 then
                        assert time_last = '1' report "TLAST erroneo al entrar FFT" severity failure;
                        tramas_in <= tramas_in + 1;
                    else
                        assert time_last = '0' report "TLAST adelantado al entrar FFT" severity failure;
                    end if;
                    entradas_fft <= entradas_fft + 1;
                end if;
                if fft_valid = '1' and fft_ready = '1' then
                    assert salidas_fft < TOTAL report "Demasiadas salidas FFT" severity failure;
                    if (salidas_fft mod 64) = 63 then
                        assert fft_last = '1' report "Falta TLAST FFT" severity failure;
                        tramas_out <= tramas_out + 1;
                    else
                        assert fft_last = '0' report "TLAST FFT adelantado" severity failure;
                    end if;
                    write(l, to_integer(fft_i));
                    write(l, string'(","));
                    write(l, to_integer(fft_q));
                    writeline(csv,l);
                    salidas_fft <= salidas_fft + 1;
                end if;
            end if;
        end loop;
    end process;

    STIMULUS : process
    begin
        wait for 200 ns;
        wait until falling_edge(clk_proc);
        rst <= '0';
        wait until fft_done = '1' for 1000 us;
        assert fft_done = '1' report "TIMEOUT FFT RX integrada" severity failure;
        wait until falling_edge(clk_proc);
        assert entradas_fft = TOTAL and salidas_fft = TOTAL
            report "Error en recuento FFT RX" severity failure;
        assert tramas_in = 43 and tramas_out = 43
            report "Error en recuento tramas FFT RX" severity failure;
        assert tx_done = '1' and cp_rem_done = '1'
            report "TX o CP remover no finalizaron" severity failure;
        assert fifo_overflow = '0' and fifo_underflow = '0'
            report "Error de FIFO" severity failure;
        assert error_protocol = '0' report "Error de protocolo FFT RX" severity failure;
        assert pausas > 0 report "No se probaron pausas salida FFT" severity failure;
        test_done <= '1';
        report "============================================" severity note;
        report "TEST TX + CP + RX CP + FFT SUPERADO" severity note;
        report "43 TRAMAS, 2752 ENTRADAS Y SALIDAS FFT" severity note;
        report "TLAST Y BACKPRESSURE OK, 0 ERRORES" severity note;
        report "CSV: muestras_fft_rx_vivado.csv" severity note;
        report "PENDIENTE COMPARACION NUMERICA CON MATLAB" severity note;
        report "============================================" severity note;
        stop;
        wait;
    end process;

    WATCHDOG : process
    begin
        wait for 1050 us;
        assert test_done = '1' report "TIMEOUT GENERAL RX FFT" severity failure;
        wait;
    end process;
end architecture;
