library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use STD.TEXTIO.ALL;
use STD.ENV.ALL;

-- Test integracion: ROM->FIFO->QAM->OFDM->IFFT->CP->quitar CP.
-- Compara cada muestra recuperada con la misma muestra IFFT vista tras CP.
-- CSV: 2752 filas sin CP; opcional comparar con muestras_ifft_vivado.csv.
entity tb_rom_fifo_qam_ofdm_ifft_cp_rx_top is
end entity;

architecture TB of tb_rom_fifo_qam_ofdm_ifft_cp_rx_top is
    constant ROM_HALF     : time := 8929 ps;
    constant PROC_HALF    : time := 2358 ps;
    constant NUM_TRAMAS   : integer := 43;
    constant NUM_CP       : integer := 16;
    constant NUM_FFT      : integer := 64;
    constant ENTRADAS     : integer := NUM_TRAMAS * 80;
    constant SALIDAS      : integer := NUM_TRAMAS * 64;

    type memoria_t is array (0 to SALIDAS - 1) of signed(23 downto 0);
    type prefijo_t is array (0 to NUM_CP - 1) of signed(23 downto 0);

    signal clk_rom, clk_proc : std_logic := '0';
    signal rst               : std_logic := '1';
    signal sample_ready      : std_logic := '0';
    signal sample_i, sample_q: signed(23 downto 0);
    signal sample_valid      : std_logic;
    signal sample_last       : std_logic;
    signal cp_i, cp_q        : signed(23 downto 0);
    signal cp_valid, cp_ready: std_logic;
    signal cp_last           : std_logic;
    signal tx_done, rx_done  : std_logic;
    signal fifo_overflow     : std_logic;
    signal fifo_underflow    : std_logic;
    signal error_protocol    : std_logic;
    signal recibidos_cp      : integer range 0 to ENTRADAS := 0;
    signal recibidos_rx      : integer range 0 to SALIDAS := 0;
    signal tramas_cp         : integer range 0 to NUM_TRAMAS := 0;
    signal tramas_rx         : integer range 0 to NUM_TRAMAS := 0;
    signal pausas_rx         : integer := 0;
    signal test_done         : std_logic := '0';
begin
    clk_rom  <= not clk_rom after ROM_HALF;
    clk_proc <= not clk_proc after PROC_HALF;

    DUT : entity work.rom_fifo_qam_ofdm_ifft_cp_rx_top
        port map (
            clk_rom => clk_rom, clk_proc => clk_proc, rst => rst,
            sample_ready => sample_ready,
            sample_i => sample_i, sample_q => sample_q,
            sample_valid => sample_valid, sample_last => sample_last,
            tx_done => tx_done, rx_done => rx_done,
            fifo_overflow => fifo_overflow,
            fifo_underflow => fifo_underflow,
            error_protocol => error_protocol,
            cp_i => cp_i, cp_q => cp_q,
            cp_valid => cp_valid, cp_ready => cp_ready, cp_last => cp_last
        );

    -- Fuerza pausas en la salida de la etapa RX.
    READY_STIM : process(clk_proc)
        variable ciclo : natural := 0;
    begin
        if rising_edge(clk_proc) then
            if rst = '1' then
                ciclo := 0;
                sample_ready <= '0';
            else
                ciclo := ciclo + 1;
                if (ciclo mod 17) < 6 then
                    sample_ready <= '0';
                else
                    sample_ready <= '1';
                end if;
            end if;
        end if;
    end process;

    STIMULUS : process
    begin
        wait for 200 ns;
        wait until falling_edge(clk_proc);
        rst <= '0';

        wait until rx_done = '1' for 500 us;
        assert rx_done = '1' report "TIMEOUT: el RX no termino" severity failure;
        wait until falling_edge(clk_proc);
        assert tx_done = '1' report "El transmisor no termino" severity failure;
        assert recibidos_cp = ENTRADAS
            report "No se han recibido las 3440 muestras CP" severity failure;
        assert recibidos_rx = SALIDAS
            report "No se han recibido las 2752 muestras utiles" severity failure;
        assert tramas_cp = NUM_TRAMAS and tramas_rx = NUM_TRAMAS
            report "Numero incorrecto de tramas" severity failure;
        assert pausas_rx > 0 report "No se han probado pausas en RX" severity failure;
        assert fifo_overflow = '0' report "OVERFLOW FIFO" severity failure;
        assert fifo_underflow = '0' report "UNDERFLOW FIFO" severity failure;
        assert error_protocol = '0' report "ERROR DE PROTOCOLO AXI/TLAST" severity failure;
        test_done <= '1';
        report "=============================================" severity note;
        report "TEST TX + CP + RX REMOVE CP SUPERADO" severity note;
        report "43 TRAMAS, 3440 ENTRADAS CP, 2752 SALIDAS UTILES" severity note;
        report "2752 MUESTRAS I/Q IDENTICAS A LAS UTILES DEL TX" severity note;
        report "CP INSERTADO/ELIMINADO, TLAST Y BACKPRESSURE OK" severity note;
        report "0 ERRORES DE PROTOCOLO/FIFO" severity note;
        report "CSV: muestras_rx_sin_cp_vivado.csv" severity note;
        report "=============================================" severity note;
        stop;
        wait;
    end process;

    MONITOR_AND_CSV : process
        file archivo_csv : text open write_mode is
            "./muestras_rx_sin_cp_vivado.csv";
        variable linea : line;
        variable mem_i, mem_q : memoria_t;
        variable cp_mem_i, cp_mem_q : prefijo_t;
        variable escritas, leidas : integer := 0;
        variable cp_pos, rx_pos   : integer;
    begin
        write(linea, string'("I,Q"));
        writeline(archivo_csv, linea);
        loop
            wait until rising_edge(clk_proc);
            if rst = '1' then
                recibidos_cp <= 0;
                recibidos_rx <= 0;
                tramas_cp    <= 0;
                tramas_rx    <= 0;
                pausas_rx    <= 0;
                escritas := 0;
                leidas   := 0;
            else
                if sample_valid = '1' and sample_ready = '0' then
                    pausas_rx <= pausas_rx + 1;
                end if;

                -- Registrar muestra de referencia cuando se acepta por el RX.
                if cp_valid = '1' and cp_ready = '1' then
                    assert recibidos_cp < ENTRADAS
                        report "Muestras CP adicionales" severity failure;
                    cp_pos := recibidos_cp mod 80;
                    if cp_pos < NUM_CP then
                        cp_mem_i(cp_pos) := cp_i;
                        cp_mem_q(cp_pos) := cp_q;
                    else
                        assert escritas < SALIDAS
                            report "Bucle TX escribe mas de 2752" severity failure;
                        mem_i(escritas) := cp_i;
                        mem_q(escritas) := cp_q;
                        escritas := escritas + 1;
                    end if;
                    if cp_pos >= 64 then
                        assert cp_i = cp_mem_i(cp_pos - 64)
                            report "CP del TX incorrecto, componente I" severity failure;
                        assert cp_q = cp_mem_q(cp_pos - 64)
                            report "CP del TX incorrecto, componente Q" severity failure;
                    end if;
                    if cp_pos = 79 then
                        assert cp_last = '1' report "Falta TLAST en CP" severity failure;
                        tramas_cp <= tramas_cp + 1;
                    else
                        assert cp_last = '0' report "TLAST temprano en CP" severity failure;
                    end if;
                    recibidos_cp <= recibidos_cp + 1;
                end if;

                -- Comparacion muestra a muestra con los datos originales.
                if sample_valid = '1' and sample_ready = '1' then
                    assert recibidos_rx < SALIDAS
                        report "Muestras RX adicionales" severity failure;
                    assert leidas < escritas
                        report "RX ha adelantado las muestras de referencia" severity failure;
                    assert sample_i = mem_i(leidas)
                        report "ERROR I RX, muestra " & integer'image(leidas)
                            severity failure;
                    assert sample_q = mem_q(leidas)
                        report "ERROR Q RX, muestra " & integer'image(leidas)
                            severity failure;
                    rx_pos := recibidos_rx mod NUM_FFT;
                    if rx_pos = NUM_FFT - 1 then
                        assert sample_last = '1'
                            report "Falta TLAST al final de las 64 muestras RX"
                            severity failure;
                        tramas_rx <= tramas_rx + 1;
                    else
                        assert sample_last = '0'
                            report "TLAST de RX adelantado" severity failure;
                    end if;
                    write(linea, to_integer(sample_i));
                    write(linea, string'(","));
                    write(linea, to_integer(sample_q));
                    writeline(archivo_csv, linea);
                    recibidos_rx <= recibidos_rx + 1;
                    leidas := leidas + 1;
                end if;
            end if;
        end loop;
    end process;

    WATCHDOG : process
    begin
        wait for 550 us;
        assert test_done = '1' report "TIMEOUT GENERAL RX CP" severity failure;
        wait;
    end process;
end architecture TB;
