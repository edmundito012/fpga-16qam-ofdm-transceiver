library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- TX -> canal +0.35 -> CP remover -> FFT -> extractor ->
-- CORDIC oficial (ArcTan + Rotate) -> REGISTRO AXI IQ -> demapper -> bytes.
-- Se preservan exactamente los puertos del TOP que ya uso el testbench.
entity rom_fifo_qam_ofdm_phase_cordic_ip_bytes_top is
    port (
        clk_rom            : in std_logic;
        clk_proc           : in std_logic;
        rst                : in std_logic;
        byte_ready         : in std_logic;
        byte_data          : out std_logic_vector(7 downto 0);
        byte_valid         : out std_logic;
        byte_last          : out std_logic;
        tx_done            : out std_logic;
        phase_channel_done : out std_logic;
        cp_rem_done        : out std_logic;
        fft_done           : out std_logic;
        extract_done       : out std_logic;
        cordic_done        : out std_logic;
        qam_done           : out std_logic;
        bytes_done         : out std_logic;
        fifo_overflow      : out std_logic;
        fifo_underflow     : out std_logic;
        error_protocol     : out std_logic;
        extract_valid      : out std_logic;
        extract_ready      : out std_logic;
        extract_pilot      : out std_logic;
        correct_i          : out signed(23 downto 0);
        correct_q          : out signed(23 downto 0);
        correct_valid      : out std_logic;
        correct_ready      : out std_logic;
        correct_last       : out std_logic;
        correct_pilot      : out std_logic;
        phase_q16          : out signed(31 downto 0);
        phase_valid        : out std_logic;
        nibble_data        : out std_logic_vector(3 downto 0);
        nibble_valid       : out std_logic;
        nibble_ready       : out std_logic;
        nibble_last        : out std_logic
    );
end entity;

architecture Structural of rom_fifo_qam_ofdm_phase_cordic_ip_bytes_top is
    -- Extractor -> corrector CORDIC.
    signal ex_i, ex_q : signed(23 downto 0);
    signal ex_v, ex_r, ex_l, ex_p : std_logic;

    -- Corrector CORDIC -> registro AXI. Mantiene la interfaz de monitor
    -- 'correct_*' ORIGINAL para que el testbench existente funcione igual.
    signal co_i, co_q : signed(23 downto 0);
    signal co_v, co_r, co_l, co_p : std_logic;

    -- Nuevo registro AXI -> demapper.
    signal pip_i, pip_q : signed(23 downto 0);
    signal pip_v, pip_r, pip_l, pip_p : std_logic;

    signal ni : std_logic_vector(3 downto 0);
    signal nv, nr, nl : std_logic;
    signal e_previous, e_cordic, e_qam, e_bytes : std_logic;
begin
    TX_CHANNEL_RX_EXTRACT : entity work.rom_fifo_qam_ofdm_phase_fft_extract_top
        port map (
            clk_rom=>clk_rom, clk_proc=>clk_proc, rst=>rst,
            extract_ready=>ex_r, extract_i=>ex_i, extract_q=>ex_q,
            extract_valid=>ex_v, extract_last=>ex_l, extract_pilot=>ex_p,
            tx_done=>tx_done, phase_done=>phase_channel_done,
            cp_rem_done=>cp_rem_done, fft_done=>fft_done,
            extract_done=>extract_done,
            fifo_overflow=>fifo_overflow, fifo_underflow=>fifo_underflow,
            error_protocol=>e_previous,
            channel_i=>open, channel_q=>open, channel_valid=>open,
            channel_ready=>open, channel_last=>open,
            time_i=>open, time_q=>open, time_valid=>open,
            time_ready=>open, time_last=>open,
            fft_i=>open, fft_q=>open, fft_valid=>open,
            fft_ready=>open, fft_last=>open
        );

    CORDIC_RX : entity work.ofdm_pilot_cordic_ip_corrector
        generic map (G_NUM_FRAMES=>43)
        port map (
            clk=>clk_proc, rst=>rst,
            in_i=>ex_i, in_q=>ex_q, in_valid=>ex_v,
            in_ready=>ex_r, in_last=>ex_l, in_is_pilot=>ex_p,
            out_i=>co_i, out_q=>co_q, out_valid=>co_v,
            out_ready=>co_r, out_last=>co_l, out_is_pilot=>co_p,
            phase_q16=>phase_q16, phase_valid=>phase_valid,
            done=>cordic_done, error_protocol=>e_cordic
        );

    -- CORTE DE CAMINO CRITICO: las coordenadas corregidas se almacenan
    -- antes de entrar a la logica de decision Gray del demapper.
    IQ_PIPELINE : entity work.ofdm_rx_iq_pipeline
        port map (
            clk=>clk_proc, rst=>rst,
            in_i=>co_i, in_q=>co_q,
            in_valid=>co_v, in_ready=>co_r,
            in_last=>co_l, in_is_pilot=>co_p,
            out_i=>pip_i, out_q=>pip_q,
            out_valid=>pip_v, out_ready=>pip_r,
            out_last=>pip_l, out_is_pilot=>pip_p
        );

    DEMAPPER : entity work.qam16_demapper
        generic map (G_NUM_FRAMES=>43, G_NUM_USEFUL_QAM=>2048)
        port map (
            clk=>clk_proc, rst=>rst,
            in_i=>pip_i, in_q=>pip_q, in_valid=>pip_v,
            in_ready=>pip_r, in_last=>pip_l, in_is_pilot=>pip_p,
            nibble_out=>ni, nibble_valid=>nv, nibble_ready=>nr,
            nibble_last=>nl, done=>qam_done, error_protocol=>e_qam
        );

    BYTES_RX : entity work.nibbles_to_bytes
        generic map (G_NUM_BYTES=>1024)
        port map (
            clk=>clk_proc, rst=>rst,
            in_nibble=>ni, in_valid=>nv, in_ready=>nr, in_last=>nl,
            out_byte=>byte_data, out_valid=>byte_valid,
            out_ready=>byte_ready, out_last=>byte_last,
            done=>bytes_done, error_protocol=>e_bytes
        );

    extract_valid<=ex_v;
    extract_ready<=ex_r;
    extract_pilot<=ex_p;

    -- Monitor de la salida ORIGINAL del corrector, antes del registro extra.
    -- El handshake monitorizado sigue siendo exactamente co_v AND co_r.
    correct_i<=co_i;
    correct_q<=co_q;
    correct_valid<=co_v;
    correct_ready<=co_r;
    correct_last<=co_l;
    correct_pilot<=co_p;

    nibble_data<=ni;
    nibble_valid<=nv;
    nibble_ready<=nr;
    nibble_last<=nl;
    error_protocol<=e_previous or e_cordic or e_qam or e_bytes;
end architecture;
