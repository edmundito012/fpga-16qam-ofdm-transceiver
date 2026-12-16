
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

use STD.TEXTIO.ALL;
use STD.ENV.ALL;

use work.rom_image_data_pkg.all;

-- ================================================================
-- TESTBENCH T8 - AWGN + FASE - RECEPTOR CON CORDIC IP XILINX
-- ================================================================
--
-- DUT esperado:
--   ofdm_rx_awgn_t8_top
--
-- Cadena interna del DUT:
--   CP Remover -> FFT64 -> Extractor
--   -> CORDIC IP ArcTan + CORDIC IP Rotate
--   -> IQ Pipeline -> Demapper 16-QAM -> Bytes
--
-- Estimulos:
--   Archivos CSV generados desde MATLAB.
--   43 tramas OFDM.
--   80 muestras/trama (CP=16 + FFT=64).
--   3440 muestras complejas en total.
--   Canal con fase +0.35 rad y AWGN.
--
-- Comprobaciones:
--   3440 muestras aceptadas.
--   43 estimaciones de fase.
--   1024 bytes reconstruidos.
--   TLAST correctamente alineado.
--   Sin errores de protocolo.
--   Estabilidad de bytes durante backpressure.
--
-- Resultados:
--   t8_resultado_cordic_ip_XX.csv
--   t8_bytes_cordic_ip_XX.csv
--
-- La BER se mide, NO se exige que sea cero.
-- ================================================================

entity tb_ofdm_rx_awgn_t8_top is
end entity;

architecture TB of tb_ofdm_rx_awgn_t8_top is

    -- ============================================================
    -- CONFIGURACION
    -- ============================================================

    -- CAMBIAR ENTRE: 5, 10, 15, 20, 25, 30
    constant C_SNR : integer := 20;

    -- Aproximadamente 212 MHz
    constant CLK_HALF : time := 2358 ps;

    constant C_NUM_FRAMES  : integer := 43;
    constant C_FRAME_SIZE  : integer := 80;
    constant C_NUM_SAMPLES : integer :=
        C_NUM_FRAMES * C_FRAME_SIZE;

    constant C_NUM_BYTES : integer := 1024;
    constant C_NUM_BITS  : integer := C_NUM_BYTES * 8;

    constant BASE_DIR : string :=
        "../../../../";


    -- ============================================================
    -- FUNCIONES DE ARCHIVOS
    -- ============================================================

    function csv_input(s : integer) return string is
    begin
        case s is
            when 5 =>
                return BASE_DIR & "t8_awgn_05.csv";
            when 10 =>
                return BASE_DIR & "t8_awgn_10.csv";
            when 15 =>
                return BASE_DIR & "t8_awgn_15.csv";
            when 20 =>
                return BASE_DIR & "t8_awgn_20.csv";
            when 25 =>
                return BASE_DIR & "t8_awgn_25.csv";
            when 30 =>
                return BASE_DIR & "t8_awgn_30.csv";
            when others =>
                return BASE_DIR & "t8_awgn_30.csv";
        end case;
    end function;


    function csv_result(s : integer) return string is
    begin
        case s is
            when 5 =>
                return BASE_DIR & "t8_resultado_cordic_ip_05.csv";
            when 10 =>
                return BASE_DIR & "t8_resultado_cordic_ip_10.csv";
            when 15 =>
                return BASE_DIR & "t8_resultado_cordic_ip_15.csv";
            when 20 =>
                return BASE_DIR & "t8_resultado_cordic_ip_20.csv";
            when 25 =>
                return BASE_DIR & "t8_resultado_cordic_ip_25.csv";
            when 30 =>
                return BASE_DIR & "t8_resultado_cordic_ip_30.csv";
            when others =>
                return BASE_DIR & "t8_resultado_cordic_ip_30.csv";
        end case;
    end function;


    function csv_bytes(s : integer) return string is
    begin
        case s is
            when 5 =>
                return BASE_DIR & "t8_bytes_cordic_ip_05.csv";
            when 10 =>
                return BASE_DIR & "t8_bytes_cordic_ip_10.csv";
            when 15 =>
                return BASE_DIR & "t8_bytes_cordic_ip_15.csv";
            when 20 =>
                return BASE_DIR & "t8_bytes_cordic_ip_20.csv";
            when 25 =>
                return BASE_DIR & "t8_bytes_cordic_ip_25.csv";
            when 30 =>
                return BASE_DIR & "t8_bytes_cordic_ip_30.csv";
            when others =>
                return BASE_DIR & "t8_bytes_cordic_ip_30.csv";
        end case;
    end function;


    -- ============================================================
    -- FUNCION DE CALCULO DE ERRORES DE BIT
    -- ============================================================

    function count_bit_errors(
        a : std_logic_vector(7 downto 0);
        b : std_logic_vector(7 downto 0)
    ) return integer is

        variable n : integer := 0;

    begin
        for k in 0 to 7 loop
            if a(k) /= b(k) then
                n := n + 1;
            end if;
        end loop;

        return n;
    end function;


    -- ============================================================
    -- SENALES DE RELOJ Y RESET
    -- ============================================================

    signal clk : std_logic := '0';
    signal rst : std_logic := '1';


    -- ============================================================
    -- ENTRADA DEL RECEPTOR: MUESTRAS I/Q
    -- ============================================================

    signal si, sq : signed(23 downto 0) :=
        (others => '0');

    signal sv : std_logic := '0';
    signal sr : std_logic;
    signal sl : std_logic := '0';


    -- ============================================================
    -- SALIDA DEL RECEPTOR: BYTES
    -- ============================================================

    signal bd : std_logic_vector(7 downto 0);

    signal bv : std_logic;
    signal br : std_logic := '0';
    signal bl : std_logic;


    -- ============================================================
    -- FASE ESTIMADA
    -- ============================================================

    signal ph : signed(31 downto 0);

    signal pv : std_logic;


    -- ============================================================
    -- CONTROL DEL RECEPTOR
    -- ============================================================

    signal rx_done : std_logic;
    signal err     : std_logic;

    signal err_seen : std_logic := '0';


    -- ============================================================
    -- CONTADORES
    -- ============================================================

    signal muestras : integer := 0;
    signal recibidas : integer := 0;

    signal bits_err : integer := 0;
    signal pix_err  : integer := 0;

    signal fases : integer := 0;

    signal pausas_bytes : integer := 0;

    signal test_done : std_logic := '0';


begin

    -- ============================================================
    -- VERIFICACION DEL PARAMETRO SNR
    -- ============================================================

    assert C_SNR = 5 or
           C_SNR = 10 or
           C_SNR = 15 or
           C_SNR = 20 or
           C_SNR = 25 or
           C_SNR = 30
        report "T8: valor de SNR no soportado"
        severity failure;


    -- ============================================================
    -- GENERACION DE RELOJ
    -- ============================================================

    clk <= not clk after CLK_HALF;


    -- ============================================================
    -- DUT: RECEPTOR OFDM DEFINITIVO CON CORDIC IP
    -- ============================================================

    DUT : entity work.ofdm_rx_awgn_t8_top
        port map (
            clk => clk,
            rst => rst,

            sample_i     => si,
            sample_q     => sq,
            sample_valid => sv,
            sample_ready => sr,
            sample_last  => sl,

            byte_data  => bd,
            byte_valid => bv,
            byte_ready => br,
            byte_last  => bl,

            phase_q16   => ph,
            phase_valid => pv,

            done           => rx_done,
            error_protocol => err
        );


    -- ============================================================
    -- READY DRIVER: BACKPRESSURE EN SALIDA DE BYTES
    -- ============================================================
    --
    -- Durante parte del tiempo, el receptor no puede entregar
    -- bytes al consumidor.
    --
    -- Asi comprobamos que conserva sus datos mientras READY=0.
    -- ============================================================

    READY_DRIVER : process(clk)

        variable c : integer := 0;

    begin
        if rising_edge(clk) then

            if rst = '1' then

                c := 0;
                br <= '0';

            else

                c := c + 1;

                if (c mod 31) < 12 then
                    br <= '0';
                else
                    br <= '1';
                end if;

            end if;
        end if;
    end process;


    -- ============================================================
    -- MONITOR DE PROTOCOLO, BYTES Y BER
    -- ============================================================
    --
    -- Solo contabilizamos datos en un handshake valido:
    --
    --   TVALID = 1 y TREADY = 1
    --
    -- El CSV de bytes permite reconstruir la imagen en MATLAB.
    -- ============================================================

    MONITOR : process(clk)

        file fout_bytes : text
            open write_mode is csv_bytes(C_SNR);

        variable l : line;

        variable diff : integer;

        variable header_written : boolean := false;

        variable stalled : boolean := false;

        variable held_byte : std_logic_vector(7 downto 0) :=
            (others => '0');

        variable held_last : std_logic := '0';

    begin

        if rising_edge(clk) then

            -- Cabecera del archivo de bytes
            if not header_written then

                write(l,
                    string'(
                        "Indice,Esperado,Recibido,Bits_errados"
                    )
                );

                writeline(fout_bytes, l);

                header_written := true;

            end if;


            if rst = '1' then

                muestras <= 0;
                recibidas <= 0;

                bits_err <= 0;
                pix_err <= 0;
                fases <= 0;

                pausas_bytes <= 0;

                err_seen <= '0';

                stalled := false;

            else

                -- --------------------------------------------
                -- Detectar errores de protocolo transitorios
                -- --------------------------------------------

                if err = '1' then
                    err_seen <= '1';
                end if;


                -- --------------------------------------------
                -- Contar muestras de entrada aceptadas
                -- --------------------------------------------

                if sv = '1' and sr = '1' then

                    assert muestras < C_NUM_SAMPLES
                        report "T8: demasiadas muestras de entrada"
                        severity failure;

                    if (muestras mod C_FRAME_SIZE) =
                       (C_FRAME_SIZE - 1) then

                        assert sl = '1'
                            report "T8: falta TLAST de muestra"
                            severity failure;

                    else

                        assert sl = '0'
                            report "T8: TLAST de entrada prematuro"
                            severity failure;

                    end if;

                    muestras <= muestras + 1;

                end if;


                -- --------------------------------------------
                -- Contar estimaciones de fase CORDIC
                -- --------------------------------------------

                if pv = '1' then

                    assert fases < C_NUM_FRAMES
                        report "T8: demasiadas fases CORDIC"
                        severity failure;

                    fases <= fases + 1;

                end if;


                -- --------------------------------------------
                -- Comprobar estabilidad durante backpressure
                -- --------------------------------------------

                if stalled then

                    assert bv = '1' and
                           bd = held_byte and
                           bl = held_last

                        report "T8: salida AXI cambio durante pausa"
                        severity failure;

                end if;

                stalled := (bv = '1' and br = '0');

                if stalled then

                    held_byte := bd;
                    held_last := bl;

                    pausas_bytes <= pausas_bytes + 1;

                end if;


                -- --------------------------------------------
                -- Comprobar bytes y calcular BER
                -- --------------------------------------------

                if bv = '1' and br = '1' then

                    assert recibidas < C_NUM_BYTES
                        report "T8: mas de 1024 bytes recibidos"
                        severity failure;

                    diff := count_bit_errors(
                        bd,
                        IMAGE_ROM(recibidas)
                    );

                    bits_err <= bits_err + diff;

                    if diff > 0 then
                        pix_err <= pix_err + 1;
                    end if;


                    -- Verificar TLAST de bytes
                    if recibidas = C_NUM_BYTES - 1 then

                        assert bl = '1'
                            report "T8: falta TLAST ultimo byte"
                            severity failure;

                    else

                        assert bl = '0'
                            report "T8: TLAST byte prematuro"
                            severity failure;

                    end if;


                    -- Guardar byte en archivo CSV
                    write(l, recibidas);
                    write(l, string'(","));

                    write(
                        l,
                        to_integer(
                            unsigned(IMAGE_ROM(recibidas))
                        )
                    );

                    write(l, string'(","));

                    write(
                        l,
                        to_integer(unsigned(bd))
                    );

                    write(l, string'(","));
                    write(l, diff);

                    writeline(fout_bytes, l);


                    recibidas <= recibidas + 1;

                end if;

            end if;

        end if;

    end process;


    -- ============================================================
    -- STIMULUS: LECTURA DE CSV AWGN Y MEDIDA DE RESULTADOS
    -- ============================================================

    STIMULUS : process

        file fin : text
            open read_mode is csv_input(C_SNR);

        file fout : text
            open write_mode is csv_result(C_SNR);

        variable l : line;

        variable vi : integer;
        variable vq : integer;

        variable sep : character;

    begin

        report "============================================"
            severity note;

        report "T8: INICIO PRUEBA CORDIC IP"
            severity note;

        report "T8: SNR = " &
               integer'image(C_SNR) & " dB"
            severity note;

        report "============================================"
            severity note;


        -- --------------------------------------------------------
        -- RESET INICIAL
        -- --------------------------------------------------------

        wait for 200 ns;
        wait until falling_edge(clk);

        rst <= '0';


        -- --------------------------------------------------------
        -- COMPROBAR CSV
        -- --------------------------------------------------------

        assert not endfile(fin)
            report "T8: CSV de entrada vacio"
            severity failure;

        readline(fin, l);

        -- Primera linea: I,Q


        -- --------------------------------------------------------
        -- ENVIAR 3440 MUESTRAS AWGN
        -- --------------------------------------------------------

        for n in 0 to C_NUM_SAMPLES - 1 loop

            assert not endfile(fin)
                report "T8: faltan muestras en CSV"
                severity failure;

            readline(fin, l);

            read(l, vi);
            read(l, sep);
            read(l, vq);

            assert sep = ','
                report "T8: formato CSV incorrecto"
                severity failure;


            -- Validar rango signed(23 downto 0)
            assert vi >= -8388608 and vi <= 8388607 and
                   vq >= -8388608 and vq <= 8388607

                report "T8: I/Q fuera de 24 bits"
                severity failure;


            -- Aplicar muestra a la entrada
            si <= to_signed(vi, 24);
            sq <= to_signed(vq, 24);


            -- TLAST cada 80 muestras
            if (n mod C_FRAME_SIZE) =
               (C_FRAME_SIZE - 1) then

                sl <= '1';

            else

                sl <= '0';

            end if;


            sv <= '1';


            -- Esperar transferencia efectiva
            loop

                wait until rising_edge(clk);

                assert sr = '0' or sr = '1'
                    report "T8: SAMPLE_READY indefinido"
                    severity failure;

                exit when sr = '1';

            end loop;


            -- Cambiar I/Q solo tras el handshake
            wait until falling_edge(clk);

        end loop;


        -- --------------------------------------------------------
        -- FINAL DE TRANSMISION
        -- --------------------------------------------------------

        sv <= '0';
        sl <= '0';

        assert endfile(fin)
            report "T8: sobran filas en archivo CSV"
            severity failure;


        -- --------------------------------------------------------
        -- ESPERAR FINALIZACION DEL RECEPTOR
        -- --------------------------------------------------------

        wait until rx_done = '1' for 650 us;

        assert rx_done = '1'
            report "T8: TIMEOUT receptor"
            severity failure;


        -- Esperar a que los contadores se actualicen
        wait until falling_edge(clk);


        -- --------------------------------------------------------
        -- COMPROBACIONES FINALES
        -- --------------------------------------------------------

        assert muestras = C_NUM_SAMPLES
            report "T8: no se transfirieron 3440 muestras"
            severity failure;


        assert recibidas = C_NUM_BYTES
            report "T8: no se recibieron 1024 bytes"
            severity failure;


        assert fases = C_NUM_FRAMES
            report "T8: no se estimaron 43 fases"
            severity failure;


        assert err = '0' and err_seen = '0'
            report "T8: error de protocolo RX"
            severity failure;


        assert bits_err >= 0 and bits_err <= C_NUM_BITS
            report "T8: contador BER fuera de rango"
            severity failure;


        -- --------------------------------------------------------
        -- EXPORTAR RESULTADO RESUMIDO
        -- --------------------------------------------------------

        write(
            l,
            string'(
                "SNR_dB,Bits_errados,BER,Pixeles_errados,Fases"
            )
        );

        writeline(fout, l);


        write(l, C_SNR);
        write(l, string'(","));

        write(l, bits_err);
        write(l, string'(","));

        write(
            l,
            real(bits_err) / real(C_NUM_BITS)
        );

        write(l, string'(","));

        write(l, pix_err);
        write(l, string'(","));

        write(l, fases);

        writeline(fout, l);


        -- --------------------------------------------------------
        -- INFORME EN CONSOLA VIVADO
        -- --------------------------------------------------------

        report "============================================"
            severity note;

        report "T8 RX CORDIC IP COMPLETADO"
            severity note;

        report "SNR = " &
               integer'image(C_SNR) & " dB"
            severity note;

        report "Muestras = " &
               integer'image(muestras)
            severity note;

        report "Bytes = " &
               integer'image(recibidas)
            severity note;

        report "Fases = " &
               integer'image(fases)
            severity note;

        report "Bits errados = " &
               integer'image(bits_err)
            severity note;

        report "BER = " &
               real'image(
                   real(bits_err) / real(C_NUM_BITS)
               )
            severity note;

        report "Pixeles errados = " &
               integer'image(pix_err)
            severity note;

        report "Ciclos de pausa en bytes = " &
               integer'image(pausas_bytes)
            severity note;

        report "Errores protocolo = 0"
            severity note;

        report "============================================"
            severity note;


        test_done <= '1';

        stop;
        wait;

    end process;


    -- ============================================================
    -- WATCHDOG GLOBAL
    -- ============================================================

    WATCHDOG : process
    begin

        wait for 680 us;

        assert test_done = '1'
            report "T8: TIMEOUT GENERAL"
            severity failure;

        wait;

    end process;


end architecture TB;
