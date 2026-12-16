library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use STD.TEXTIO.ALL;
use STD.ENV.ALL;

-- Test integrado: 43 tramas FFT de 64 bins -> 4 pilotos + 48 datos.
-- Scoreboard BIT-EXACT: compara los 2236 valores I/Q de salida con
-- el bin correspondiente que entrego el FFT RX; verifica TLAST y READY.
entity tb_rom_fifo_qam_ofdm_ifft_cp_fft_extract_rx_top is end entity;

architecture TB of tb_rom_fifo_qam_ofdm_ifft_cp_fft_extract_rx_top is
    constant ROM_HALF : time := 8929 ps;
    constant PROC_HALF : time := 2358 ps;
    constant TOTAL_IN : integer := 43 * 64;
    constant TOTAL_OUT : integer := 43 * 52;
    type bin_array_t is array (natural range <>) of integer;
    type frame_array_t is array (0 to 63) of signed(23 downto 0);
    constant PILOT_BINS : bin_array_t(0 to 3) := (12, 26, 38, 52);
    constant DATA_BINS : bin_array_t(0 to 47) := (
         6,  7,  8,  9, 10, 11, 13, 14,
        15, 16, 17, 18, 19, 20, 21, 22,
        23, 24, 25, 27, 28, 29, 30, 31,
        33, 34, 35, 36, 37, 39, 40, 41,
        42, 43, 44, 45, 46, 47, 48, 49,
        50, 51, 53, 54, 55, 56, 57, 58
    );
    signal clk_rom, clk_proc : std_logic := '0';
    signal rst : std_logic := '1';
    signal extract_ready : std_logic := '0';
    signal extract_i, extract_q : signed(23 downto 0);
    signal extract_valid, extract_last, extract_pilot : std_logic;
    signal tx_done, cp_rem_done, fft_done, extract_done : std_logic;
    signal fifo_overflow, fifo_underflow, error_protocol : std_logic;
    signal fft_i, fft_q : signed(23 downto 0);
    signal fft_valid, fft_ready, fft_last : std_logic;
    signal entradas : integer range 0 to TOTAL_IN := 0;
    signal salidas : integer range 0 to TOTAL_OUT := 0;
    signal tramas_in : integer range 0 to 43 := 0;
    signal tramas_out : integer range 0 to 43 := 0;
    signal pilotos : integer range 0 to 43*4 := 0;
    signal datos : integer range 0 to 43*48 := 0;
    signal pausas : integer := 0;
    signal test_done : std_logic := '0';
begin
    clk_rom <= not clk_rom after ROM_HALF;
    clk_proc <= not clk_proc after PROC_HALF;

    DUT : entity work.rom_fifo_qam_ofdm_ifft_cp_fft_extract_rx_top
        port map (
            clk_rom => clk_rom, clk_proc => clk_proc, rst => rst,
            extract_ready => extract_ready,
            extract_i => extract_i, extract_q => extract_q,
            extract_valid => extract_valid, extract_last => extract_last,
            extract_pilot => extract_pilot,
            tx_done => tx_done, cp_rem_done => cp_rem_done,
            fft_done => fft_done, extract_done => extract_done,
            fifo_overflow => fifo_overflow, fifo_underflow => fifo_underflow,
            error_protocol => error_protocol,
            fft_i => fft_i, fft_q => fft_q,
            fft_valid => fft_valid, fft_ready => fft_ready, fft_last => fft_last
        );

    READY_STIM : process(clk_proc)
        variable ciclo : integer := 0;
    begin
        if rising_edge(clk_proc) then
            if rst = '1' then
                ciclo := 0;
                extract_ready <= '0';
            else
                ciclo := ciclo + 1;
                if (ciclo mod 19) < 7 then
                    extract_ready <= '0';
                else
                    extract_ready <= '1';
                end if;
            end if;
        end if;
    end process;

    MONITOR : process
        file csv : text open write_mode is
            "./muestras_rx_subportadoras_vivado.csv";
        variable l : line;
        variable ref_i, ref_q : frame_array_t := (others => (others => '0'));
        variable pos, frame_num, bin_num : integer;
        variable es_piloto : integer;
        variable prev_stall : boolean := false;
        variable hold_i, hold_q : signed(23 downto 0);
        variable hold_last, hold_pilot : std_logic;
    begin
        write(l, string'("Trama,EsPiloto,Bin,I,Q"));
        writeline(csv, l);
        loop
            wait until rising_edge(clk_proc);
            if rst = '1' then
                entradas <= 0;
                salidas <= 0;
                tramas_in <= 0;
                tramas_out <= 0;
                pilotos <= 0;
                datos <= 0;
                pausas <= 0;
                prev_stall := false;
            else
                if prev_stall then
                    assert extract_valid = '1' and extract_i = hold_i and
                           extract_q = hold_q and extract_last = hold_last and
                           extract_pilot = hold_pilot
                        report "Extractor cambio salida con READY=0" severity failure;
                end if;
                prev_stall := (extract_valid = '1' and extract_ready = '0');
                if prev_stall then
                    hold_i := extract_i;
                    hold_q := extract_q;
                    hold_last := extract_last;
                    hold_pilot := extract_pilot;
                    pausas <= pausas + 1;
                end if;

                if fft_valid = '1' and fft_ready = '1' then
                    assert entradas < TOTAL_IN report "Demasiados bins FFT" severity failure;
                    pos := entradas mod 64;
                    ref_i(pos) := fft_i;
                    ref_q(pos) := fft_q;
                    if pos = 63 then
                        assert fft_last = '1' report "Falta TLAST en FFT" severity failure;
                        tramas_in <= tramas_in + 1;
                    else
                        assert fft_last = '0' report "TLAST prematuro FFT" severity failure;
                    end if;
                    entradas <= entradas + 1;
                end if;

                if extract_valid = '1' and extract_ready = '1' then
                    assert salidas < TOTAL_OUT report "Demasiadas salidas extractor" severity failure;
                    frame_num := salidas / 52;
                    pos := salidas mod 52;
                    if pos < 4 then
                        bin_num := PILOT_BINS(pos);
                        es_piloto := 1;
                        assert extract_pilot = '1' report "Piloto no marcado" severity failure;
                        pilotos <= pilotos + 1;
                    else
                        bin_num := DATA_BINS(pos - 4);
                        es_piloto := 0;
                        assert extract_pilot = '0' report "Dato marcado como piloto" severity failure;
                        datos <= datos + 1;
                    end if;
                    assert extract_i = ref_i(bin_num) and extract_q = ref_q(bin_num)
                        report "Error I/Q trama=" & integer'image(frame_num) &
                               " bin=" & integer'image(bin_num) severity failure;
                    if pos = 51 then
                        assert extract_last = '1' report "Falta TLAST extractor" severity failure;
                        tramas_out <= tramas_out + 1;
                    else
                        assert extract_last = '0' report "TLAST extractor adelantado" severity failure;
                    end if;
                    write(l, frame_num);
                    write(l, string'(","));
                    write(l, es_piloto);
                    write(l, string'(","));
                    write(l, bin_num);
                    write(l, string'(","));
                    write(l, to_integer(extract_i));
                    write(l, string'(","));
                    write(l, to_integer(extract_q));
                    writeline(csv, l);
                    salidas <= salidas + 1;
                end if;
            end if;
        end loop;
    end process;

    STIMULUS : process
    begin
        wait for 200 ns;
        wait until falling_edge(clk_proc);
        rst <= '0';
        wait until extract_done = '1' for 750 us;
        assert extract_done = '1' report "TIMEOUT TX-RX extractor integrado" severity failure;
        wait until falling_edge(clk_proc);
        assert entradas = TOTAL_IN and salidas = TOTAL_OUT
            report "Error recuento FFT-extractor" severity failure;
        assert tramas_in = 43 and tramas_out = 43
            report "Error recuento tramas FFT-extractor" severity failure;
        assert pilotos = 172 and datos = 2064
            report "Error recuento pilotos/datos" severity failure;
        assert tx_done = '1' and cp_rem_done = '1' and fft_done = '1'
            report "TX / CP / FFT no finalizaron" severity failure;
        assert fifo_overflow = '0' and fifo_underflow = '0'
            report "Error FIFO" severity failure;
        assert error_protocol = '0' report "Error de protocolo" severity failure;
        assert pausas > 0 report "No se probaron pausas" severity failure;
        test_done <= '1';
        wait for 0 ns; -- permite actualizar la marca antes de stop
        report "=====================================================" severity note;
        report "TEST TX + FFT + EXTRACTOR SUBPORTADORAS SUPERADO" severity note;
        report "43 TRAMAS, 2752 BINS ENTRADA, 2236 SALIDAS" severity note;
        report "172 PILOTOS, 2064 DATOS (16 DE PADDING)" severity note;
        report "I/Q EXACTOS, TLAST Y BACKPRESSURE OK" severity note;
        report "0 ERRORES DE PROTOCOLO/FIFO" severity note;
        report "CSV: muestras_rx_subportadoras_vivado.csv" severity note;
        report "=====================================================" severity note;
        stop;
        wait;
    end process;

    WATCHDOG : process
    begin
        wait for 770 us;
        assert test_done = '1' report "TIMEOUT GENERAL extractor integrado" severity failure;
        wait;
    end process;
end architecture;
