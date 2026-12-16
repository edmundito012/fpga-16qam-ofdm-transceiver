
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

library STD;
use STD.TEXTIO.ALL;
use STD.ENV.ALL;

entity tb_rom_fifo_qam_ofdm_ifft_top is
end tb_rom_fifo_qam_ofdm_ifft_top;

architecture Behavioral of tb_rom_fifo_qam_ofdm_ifft_top is

    --------------------------------------------------------
    -- 1. PARAMETROS DE LA PRACTICA
    --------------------------------------------------------

    constant ROM_HALF  : time := 8929 ps;
    constant PROC_HALF : time := 2358 ps;

    constant NUM_TRAMAS : integer := 43;
    constant FFT_SIZE   : integer := 64;

    constant TOTAL_MUESTRAS : integer :=
        NUM_TRAMAS * FFT_SIZE;

    --------------------------------------------------------
    -- 2. RELOJES Y RESET
    --------------------------------------------------------

    signal clk_rom  : std_logic := '0';
    signal clk_proc : std_logic := '0';
    signal rst      : std_logic := '1';

    --------------------------------------------------------
    -- 3. INTERFAZ DE SALIDA IFFT
    --------------------------------------------------------

    signal sample_ready : std_logic := '0';

    signal sample_i     : signed(23 downto 0);
    signal sample_q     : signed(23 downto 0);
    signal sample_valid : std_logic;
    signal sample_last  : std_logic;

    --------------------------------------------------------
    -- 4. DIAGNOSTICO
    --------------------------------------------------------

    signal tx_done        : std_logic;
    signal fifo_overflow  : std_logic;
    signal fifo_underflow : std_logic;
    signal error_protocol : std_logic;

    --------------------------------------------------------
    -- 5. CONTADORES
    --------------------------------------------------------

    signal recibidos : integer range 0 to
        TOTAL_MUESTRAS := 0;

    signal tramas : integer range 0 to
        NUM_TRAMAS := 0;

    signal errores : integer range 0 to
        TOTAL_MUESTRAS := 0;

    signal muestras_exportadas : integer range 0 to
        TOTAL_MUESTRAS := 0;

    signal test_done : std_logic := '0';

begin

    --------------------------------------------------------
    -- 6. GENERACION DE RELOJES
    --------------------------------------------------------

    clk_rom <= not clk_rom after ROM_HALF;
    clk_proc <= not clk_proc after PROC_HALF;

    --------------------------------------------------------
    -- 7. SISTEMA COMPLETO
    --
    -- ROM -> FIFO -> 16-QAM -> OFDM -> IFFT
    --------------------------------------------------------

    DUT : entity work.rom_fifo_qam_ofdm_ifft_top
        port map (

            clk_rom  => clk_rom,
            clk_proc => clk_proc,
            rst      => rst,

            sample_ready => sample_ready,

            sample_i     => sample_i,
            sample_q     => sample_q,
            sample_valid => sample_valid,
            sample_last  => sample_last,

            tx_done        => tx_done,
            fifo_overflow  => fifo_overflow,
            fifo_underflow => fifo_underflow,
            error_protocol => error_protocol
        );

    --------------------------------------------------------
    -- 8. ESTIMULOS Y VERIFICACION FINAL
    --------------------------------------------------------

    STIMULUS : process
    begin

        rst <= '1';
        sample_ready <= '0';

        wait for 200 ns;
        wait until falling_edge(clk_proc);

        rst <= '0';
        sample_ready <= '1';

        ----------------------------------------------------
        -- ESPERAR TODAS LAS MUESTRAS
        ----------------------------------------------------

        wait until recibidos = TOTAL_MUESTRAS
            for 500 us;

        assert recibidos = TOTAL_MUESTRAS
            report "TIMEOUT: faltan muestras IFFT"
            severity failure;

        ----------------------------------------------------
        -- DEJAR QUE EL MONITOR Y EL CSV SE ACTUALICEN
        ----------------------------------------------------

        wait until falling_edge(clk_proc);

        ----------------------------------------------------
        -- COMPROBACIONES
        ----------------------------------------------------

        assert tramas = NUM_TRAMAS
            report "ERROR: numero de tramas incorrecto"
            severity failure;

        assert errores = 0
            report "ERROR: muestras o TLAST incorrectos"
            severity failure;

        assert muestras_exportadas = TOTAL_MUESTRAS
            report "ERROR: CSV incompleto"
            severity failure;

        assert tx_done = '1'
            report "ERROR: TX no finalizado"
            severity failure;

        assert fifo_overflow = '0'
            report "ERROR: overflow FIFO"
            severity failure;

        assert fifo_underflow = '0'
            report "ERROR: underflow FIFO"
            severity failure;

        assert error_protocol = '0'
            report "ERROR: protocolo IFFT"
            severity failure;

        ----------------------------------------------------
        -- RESULTADO FINAL
        ----------------------------------------------------

        test_done <= '1';

        report "===================================="
            severity note;

        report "TEST ROM FIFO QAM OFDM IFFT SUPERADO"
            severity note;

        report "43 TRAMAS OFDM CORRECTAS"
            severity note;

        report "2752 MUESTRAS IFFT RECIBIDAS"
            severity note;

        report "2752 MUESTRAS EXPORTADAS A CSV"
            severity note;

        report "0 ERRORES DE PROTOCOLO"
            severity note;

        report "===================================="
            severity note;

        stop;
        wait;

    end process;

    --------------------------------------------------------
    -- 9. MONITOR DE SALIDA
    --
    -- Verifica TLAST cada 64 muestras.
    --------------------------------------------------------

    MONITOR : process(clk_proc)

        variable indice_local : integer;

    begin

        if rising_edge(clk_proc) then

            if rst = '1' then

                recibidos <= 0;
                tramas <= 0;
                errores <= 0;

            elsif sample_valid = '1' and
                  sample_ready = '1' then

                assert recibidos < TOTAL_MUESTRAS
                    report "ERROR: muestras adicionales"
                    severity failure;

                indice_local := recibidos mod FFT_SIZE;

                ------------------------------------------------
                -- TLAST EN LA MUESTRA 63
                ------------------------------------------------

                if indice_local = FFT_SIZE - 1 then

                    if sample_last /= '1' then

                        errores <= errores + 1;

                        report "ERROR: falta TLAST"
                            severity error;

                    end if;

                    tramas <= tramas + 1;

                else

                    if sample_last /= '0' then

                        errores <= errores + 1;

                        report "ERROR: TLAST adelantado"
                            severity error;

                    end if;

                end if;

                recibidos <= recibidos + 1;

            end if;

        end if;

    end process;

    --------------------------------------------------------
    -- 10. EXPORTACION DE MUESTRAS A CSV
    --
    -- Se escribe una fila solamente cuando:
    -- sample_valid = 1 y sample_ready = 1.
    --
    -- Formato:
    -- I,Q
    -- -52,-84
    -- ...
    --------------------------------------------------------

    EXPORT_CSV : process

        file archivo_csv : text open write_mode is
            "muestras_ifft_vivado.csv";

        variable linea : line;

        variable contador_csv : integer := 0;

    begin

        ----------------------------------------------------
        -- CABECERA
        ----------------------------------------------------

        write(linea, string'("I,Q"));
        writeline(archivo_csv, linea);

        ----------------------------------------------------
        -- REGISTRO DE MUESTRAS
        ----------------------------------------------------

        loop

            wait until rising_edge(clk_proc);

            if rst = '1' then

                contador_csv := 0;
                muestras_exportadas <= 0;

            elsif sample_valid = '1' and
                  sample_ready = '1' then

                assert contador_csv < TOTAL_MUESTRAS
                    report "ERROR: demasiadas filas CSV"
                    severity failure;

                ------------------------------------------------
                -- COMPONENTE REAL
                ------------------------------------------------

                write(
                    linea,
                    to_integer(sample_i)
                );

                ------------------------------------------------
                -- SEPARADOR
                ------------------------------------------------

                write(
                    linea,
                    string'(",")
                );

                ------------------------------------------------
                -- COMPONENTE IMAGINARIA
                ------------------------------------------------

                write(
                    linea,
                    to_integer(sample_q)
                );

                ------------------------------------------------
                -- ESCRIBIR FILA
                ------------------------------------------------

                writeline(archivo_csv, linea);

                contador_csv := contador_csv + 1;

                muestras_exportadas <= contador_csv;

            end if;

        end loop;

    end process;

    --------------------------------------------------------
    -- 11. WATCHDOG GENERAL
    --------------------------------------------------------

    WATCHDOG : process
    begin

        wait for 600 us;

        if test_done = '0' then

            assert false
                report "TIMEOUT GENERAL DE LA SIMULACION"
                severity failure;

        end if;

        wait;

    end process;

end Behavioral;
