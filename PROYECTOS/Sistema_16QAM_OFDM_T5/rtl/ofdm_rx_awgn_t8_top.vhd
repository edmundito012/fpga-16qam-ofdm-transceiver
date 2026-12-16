
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- ================================================================
-- OFDM RX AWGN T8 TOP - VERSION CON CORDIC IP OFICIALES
-- ================================================================
-- Receptor independiente para la prueba de robustez T8.
--
-- Las muestras temporales son generadas en MATLAB:
--   - 16-QAM / OFDM de 64 subportadoras
--   - Prefijo ciclico de 16 muestras
--   - Canal con rotacion de fase +0.35 rad
--   - Ruido AWGN a diferentes niveles de SNR
--
-- Entrada:
--   43 tramas * 80 muestras = 3440 muestras I/Q de 24 bits
--
-- Cadena de recepcion:
--
--   CP REMOVER
--       |
--       v
--   FFT 64 RX (IP Xilinx)
--       |
--       v
--   EXTRACTOR DE SUBPORTADORAS
--       |
--       v
--   CORDIC IP CORRECTOR
--     - Estimacion de fase con IP ArcTan
--     - Correccion de fase con IP Rotate
--       |
--       v
--   IQ PIPELINE AXI
--       |
--       v
--   16-QAM DEMAPPER
--       |
--       v
--   NIBBLES TO BYTES
--
-- Salida:
--   1024 bytes de la imagen original de 32x32
--
-- Se respetan TVALID, TREADY, TLAST e indicador de piloto.
-- ================================================================

entity ofdm_rx_awgn_t8_top is
    port (
        clk             : in  std_logic;
        rst             : in  std_logic;

        -- Entrada de muestras I/Q con prefijo ciclico
        sample_i        : in  signed(23 downto 0);
        sample_q        : in  signed(23 downto 0);
        sample_valid    : in  std_logic;
        sample_ready    : out std_logic;
        sample_last     : in  std_logic;

        -- Salida de bytes recuperados
        byte_data       : out std_logic_vector(7 downto 0);
        byte_valid      : out std_logic;
        byte_ready      : in  std_logic;
        byte_last       : out std_logic;

        -- Fase estimada por el receptor
        phase_q16       : out signed(31 downto 0);
        phase_valid     : out std_logic;

        -- Estado general
        done            : out std_logic;
        error_protocol  : out std_logic
    );
end entity ofdm_rx_awgn_t8_top;


architecture Structural of ofdm_rx_awgn_t8_top is

    -- ============================================================
    -- 1. SALIDA DEL ELIMINADOR DE PREFIJO CICLICO
    -- ============================================================

    signal t_i, t_q : signed(23 downto 0);

    signal t_v : std_logic;
    signal t_r : std_logic;
    signal t_l : std_logic;


    -- ============================================================
    -- 2. SALIDA DE FFT RX
    -- ============================================================

    signal f_i, f_q : signed(23 downto 0);

    signal f_v : std_logic;
    signal f_r : std_logic;
    signal f_l : std_logic;


    -- ============================================================
    -- 3. SALIDA DEL EXTRACTOR DE SUBPORTADORAS
    -- ============================================================

    signal e_i, e_q : signed(23 downto 0);

    signal e_v : std_logic;
    signal e_r : std_logic;
    signal e_l : std_logic;
    signal e_p : std_logic;


    -- ============================================================
    -- 4. SALIDA DEL CORRECTOR CON CORDIC IP
    -- ============================================================

    signal c_i, c_q : signed(23 downto 0);

    signal c_v : std_logic;
    signal c_r : std_logic;
    signal c_l : std_logic;
    signal c_p : std_logic;


    -- ============================================================
    -- 5. SALIDA DEL PIPELINE ELASTICO AXI
    -- ============================================================

    signal p_i, p_q : signed(23 downto 0);

    signal p_v : std_logic;
    signal p_r : std_logic;
    signal p_l : std_logic;
    signal p_p : std_logic;


    -- ============================================================
    -- 6. SALIDA DEL DEMAPPER 16-QAM
    -- ============================================================

    signal n_data : std_logic_vector(3 downto 0);

    signal n_v : std_logic;
    signal n_r : std_logic;
    signal n_l : std_logic;


    -- ============================================================
    -- 7. INDICADORES DE FINALIZACION
    -- ============================================================

    signal d_cp  : std_logic;
    signal d_fft : std_logic;
    signal d_ex  : std_logic;
    signal d_co  : std_logic;
    signal d_qa  : std_logic;
    signal d_by  : std_logic;


    -- ============================================================
    -- 8. INDICADORES DE ERROR DE PROTOCOLO
    -- ============================================================

    signal er_cp  : std_logic;
    signal er_fft : std_logic;
    signal er_ex  : std_logic;
    signal er_co  : std_logic;
    signal er_qa  : std_logic;
    signal er_by  : std_logic;

begin

    -- ============================================================
    -- BLOQUE 1: ELIMINADOR DE PREFIJO CICLICO
    -- ============================================================
    -- Entrada: 80 muestras por trama.
    -- Salida:  64 muestras utiles por trama.
    --
    -- Total:
    --   43 * 80 = 3440 muestras de entrada
    --   43 * 64 = 2752 muestras utiles
    -- ============================================================

    CP_RX : entity work.ofdm_cp_remover
        generic map (
            G_NUM_FRAMES => 43
        )
        port map (
            clk => clk,
            rst => rst,

            in_i     => sample_i,
            in_q     => sample_q,
            in_valid => sample_valid,
            in_ready => sample_ready,
            in_last  => sample_last,

            out_i     => t_i,
            out_q     => t_q,
            out_valid => t_v,
            out_ready => t_r,
            out_last  => t_l,

            done           => d_cp,
            error_protocol => er_cp
        );


    -- ============================================================
    -- BLOQUE 2: FFT DE RECEPCION DE 64 PUNTOS
    -- ============================================================
    -- Reutiliza el wrapper de la FFT IP de Xilinx.
    --
    -- Procesa las 64 muestras utiles de cada trama y recupera
    -- los 64 bins complejos de frecuencia.
    -- ============================================================

    FFT_RX : entity work.ofdm_fft64_rx_wrapper
        generic map (
            G_NUM_FRAMES => 43
        )
        port map (
            clk => clk,
            rst => rst,

            in_i     => t_i,
            in_q     => t_q,
            in_valid => t_v,
            in_ready => t_r,
            in_last  => t_l,

            out_i     => f_i,
            out_q     => f_q,
            out_valid => f_v,
            out_ready => f_r,
            out_last  => f_l,

            done           => d_fft,
            error_protocol => er_fft
        );


    -- ============================================================
    -- BLOQUE 3: EXTRACTOR DE SUBPORTADORAS
    -- ============================================================
    -- Por cada trama:
    --   48 subportadoras de datos
    --    4 subportadoras piloto
    --   12 subportadoras nulas (descartadas)
    --
    -- Salida:
    --   52 subportadoras por trama
    --   43 * 52 = 2236 subportadoras
    -- ============================================================

    EXTRACTOR : entity work.ofdm_subcarrier_extractor
        generic map (
            G_NUM_FRAMES => 43
        )
        port map (
            clk => clk,
            rst => rst,

            in_i     => f_i,
            in_q     => f_q,
            in_valid => f_v,
            in_ready => f_r,
            in_last  => f_l,

            out_i        => e_i,
            out_q        => e_q,
            out_valid    => e_v,
            out_ready    => e_r,
            out_last     => e_l,
            out_is_pilot => e_p,

            done           => d_ex,
            error_protocol => er_ex
        );


    -- ============================================================
    -- BLOQUE 4: ESTIMACION Y CORRECCION DE FASE CON CORDIC IP
    -- ============================================================
    -- CORRECTOR DEFINITIVO:
    --   ofdm_pilot_cordic_ip_corrector
    --
    -- Sustituye al corrector VHDL anterior:
    --   ofdm_pilot_cordic_corrector
    --
    -- Implementacion prevista:
    --   - Estimacion de fase basada en los 4 pilotos.
    --   - CORDIC ArcTan IP de Xilinx.
    --   - CORDIC Rotate IP de Xilinx.
    --   - Correccion de fase con signo opuesto.
    --
    -- Conserva:
    --   I, Q, VALID, READY, LAST, IS_PILOT
    -- ============================================================

    CORDIC_RX : entity work.ofdm_pilot_cordic_ip_corrector
    generic map (
        G_NUM_FRAMES       => 43,
        G_CLIP_AS_PROTOCOL => false
    )
        port map (
            clk => clk,
            rst => rst,

            in_i        => e_i,
            in_q        => e_q,
            in_valid    => e_v,
            in_ready    => e_r,
            in_last     => e_l,
            in_is_pilot => e_p,

            out_i        => c_i,
            out_q        => c_q,
            out_valid    => c_v,
            out_ready    => c_r,
            out_last     => c_l,
            out_is_pilot => c_p,

            phase_q16   => phase_q16,
            phase_valid => phase_valid,

            done           => d_co,
            error_protocol => er_co
        );


    -- ============================================================
    -- BLOQUE 5: PIPELINE ELASTICO AXI
    -- ============================================================
    -- Registro de una muestra entre el corrector y el demapper.
    --
    -- Conserva alineados:
    --   I, Q, VALID, LAST, IS_PILOT
    --
    -- Permite backpressure mediante READY.
    -- ============================================================

    IQ_PIPELINE : entity work.ofdm_rx_iq_pipeline
        port map (
            clk => clk,
            rst => rst,

            in_i        => c_i,
            in_q        => c_q,
            in_valid    => c_v,
            in_ready    => c_r,
            in_last     => c_l,
            in_is_pilot => c_p,

            out_i        => p_i,
            out_q        => p_q,
            out_valid    => p_v,
            out_ready    => p_r,
            out_last     => p_l,
            out_is_pilot => p_p
        );


    -- ============================================================
    -- BLOQUE 6: DEMAPPER 16-QAM
    -- ============================================================
    -- Decide los simbolos 16-QAM recuperados.
    --
    -- Descarta los pilotos y elimina el padding final:
    --   43 * 48 = 2064 posiciones de datos
    --   2048 simbolos QAM utiles
    --   16 posiciones de relleno
    --
    -- Salida:
    --   2048 nibbles de 4 bits
    -- ============================================================

    DEMAPPER : entity work.qam16_demapper
        generic map (
            G_NUM_FRAMES     => 43,
            G_NUM_USEFUL_QAM => 2048
        )
        port map (
            clk => clk,
            rst => rst,

            in_i        => p_i,
            in_q        => p_q,
            in_valid    => p_v,
            in_ready    => p_r,
            in_last     => p_l,
            in_is_pilot => p_p,

            nibble_out   => n_data,
            nibble_valid => n_v,
            nibble_ready => n_r,
            nibble_last  => n_l,

            done           => d_qa,
            error_protocol => er_qa
        );


    -- ============================================================
    -- BLOQUE 7: RECONSTRUCCION DE BYTES
    -- ============================================================
    -- Une los nibbles alto y bajo:
    --
    --   2048 nibbles / 2 = 1024 bytes
    --
    -- Entrega los bytes a la salida AXI con control de READY.
    -- ============================================================

    BYTES_RX : entity work.nibbles_to_bytes
        generic map (
            G_NUM_BYTES => 1024
        )
        port map (
            clk => clk,
            rst => rst,

            in_nibble => n_data,
            in_valid  => n_v,
            in_ready  => n_r,
            in_last   => n_l,

            out_byte  => byte_data,
            out_valid => byte_valid,
            out_ready => byte_ready,
            out_last  => byte_last,

            done           => d_by,
            error_protocol => er_by
        );


    -- ============================================================
    -- FINALIZACION GENERAL
    -- ============================================================
    -- Todos los bloques deben haber completado las 43 tramas.
    -- ============================================================

    done <= d_cp and
            d_fft and
            d_ex and
            d_co and
            d_qa and
            d_by;


    -- ============================================================
    -- ERRORES DE PROTOCOLO
    -- ============================================================
    -- Un error en cualquier etapa activa error_protocol.
    -- ============================================================

    error_protocol <= er_cp or
                      er_fft or
                      er_ex or
                      er_co or
                      er_qa or
                      er_by;

end architecture Structural;
