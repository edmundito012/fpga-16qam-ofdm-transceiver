library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- FFT directa 64 puntos: entrada I/Q temporal de 24 bits, salida FFT sin escalar.
-- ATENCION: requiere el IP fft64_rx_ip, descrito en LEEME.txt.
-- Captura una trama completa, ejecuta la FFT y reordena natural -> fftshift.
-- Protocolo de salida: bin 0..63 en orden fftshift, TLAST en bin 63.
-- Con IFFT inversa sin escalar de Xilinx: FFT(IFFT_sin_escalar(X)) ~ 64*X.
entity ofdm_fft64_rx_wrapper is
    generic (
        G_NUM_FRAMES : positive := 43
    );
    port (
        clk            : in  std_logic;
        rst            : in  std_logic;
        in_i           : in  signed(23 downto 0);
        in_q           : in  signed(23 downto 0);
        in_valid       : in  std_logic;
        in_ready       : out std_logic;
        in_last        : in  std_logic;
        out_i          : out signed(23 downto 0);
        out_q          : out signed(23 downto 0);
        out_valid      : out std_logic;
        out_ready      : in  std_logic;
        out_last       : out std_logic;
        done           : out std_logic;
        error_protocol : out std_logic
    );
end entity;

architecture RTL of ofdm_fft64_rx_wrapper is
    constant N : natural := 64;
    type state_t is (COLLECT, CONFIGURE, SEND, RECEIVE, OUTPUT_DATA, FINISHED);
    type mem16_t is array (0 to N-1) of signed(15 downto 0);
    type mem24_t is array (0 to N-1) of signed(23 downto 0);
    signal state          : state_t := COLLECT;
    signal td_i, td_q     : mem16_t := (others => (others => '0'));
    signal fd_i, fd_q     : mem24_t := (others => (others => '0'));
    signal collect_pos    : natural range 0 to 63 := 0;
    signal send_pos       : natural range 0 to 63 := 0;
    signal recv_pos       : natural range 0 to 63 := 0;
    signal output_pos     : natural range 0 to 63 := 0;
    signal frames_done    : natural range 0 to G_NUM_FRAMES := 0;
    signal error_reg      : std_logic := '0';
    signal fft_aresetn    : std_logic;
    signal cfg_valid      : std_logic;
    signal cfg_ready      : std_logic;
    signal s_data         : std_logic_vector(31 downto 0);
    signal s_valid, s_ready, s_last : std_logic;
    signal m_data         : std_logic_vector(47 downto 0);
    signal m_valid, m_ready, m_last : std_logic;
    signal ev_last_unexpected, ev_last_missing : std_logic;
    signal ev_in_halt, ev_out_halt, ev_status_halt : std_logic;
    signal out_select     : natural range 0 to 63;
begin
    fft_aresetn <= not rst;
    in_ready  <= '1' when state = COLLECT else '0';
    cfg_valid <= '1' when state = CONFIGURE else '0';
    s_valid   <= '1' when state = SEND else '0';
    s_last    <= '1' when state = SEND and send_pos = 63 else '0';
    s_data    <= std_logic_vector(td_q(send_pos)) & std_logic_vector(td_i(send_pos));
    m_ready   <= '1' when state = RECEIVE else '0';

    out_select <= (output_pos + 32) mod 64;
    out_i      <= fd_i(out_select);
    out_q      <= fd_q(out_select);
    out_valid  <= '1' when state = OUTPUT_DATA else '0';
    out_last   <= '1' when state = OUTPUT_DATA and output_pos = 63 else '0';
    done       <= '1' when state = FINISHED else '0';
    error_protocol <= error_reg;

    -- Debe configurarse con:
    -- FFT length=64, input width=16, phase factor width=16,
    -- Fixed Point, Unscaled, convergent rounding, Natural Order,
    -- Pipelined Streaming I/O, Non-Realtime, runtime FWD/INV habilitado.
    -- s_axis_config_tdata x"01" significa FFT directa (FWD_INV=1).
    U_FFT : entity work.fft64_rx_ip
        port map (
            aclk                         => clk,
            aresetn                      => fft_aresetn,
            s_axis_config_tdata          => x"01",
            s_axis_config_tvalid         => cfg_valid,
            s_axis_config_tready         => cfg_ready,
            s_axis_data_tdata            => s_data,
            s_axis_data_tvalid           => s_valid,
            s_axis_data_tready           => s_ready,
            s_axis_data_tlast            => s_last,
            m_axis_data_tdata            => m_data,
            m_axis_data_tvalid           => m_valid,
            m_axis_data_tready           => m_ready,
            m_axis_data_tlast            => m_last,
            event_frame_started          => open,
            event_tlast_unexpected       => ev_last_unexpected,
            event_tlast_missing          => ev_last_missing,
            event_status_channel_halt    => ev_status_halt,
            event_data_in_channel_halt   => ev_in_halt,
            event_data_out_channel_halt  => ev_out_halt
        );

    SEQUENCER : process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                state       <= COLLECT;
                collect_pos <= 0;
                send_pos    <= 0;
                recv_pos    <= 0;
                output_pos  <= 0;
                frames_done <= 0;
                error_reg   <= '0';
            else
                if ev_last_unexpected = '1' or ev_last_missing = '1' then
                    error_reg <= '1';
                end if;
                case state is
                    when COLLECT =>
                        if in_valid = '1' then
                            -- in_ready='1' en COLLECT, por tanto es un handshake.
                            -- La muestra transmitida cabe en 16 bits para esta imagen.
                            if in_i > to_signed(32767,24) or
                               in_i < to_signed(-32768,24) or
                               in_q > to_signed(32767,24) or
                               in_q < to_signed(-32768,24) then
                                error_reg <= '1';
                            end if;
                            td_i(collect_pos) <= resize(in_i, 16);
                            td_q(collect_pos) <= resize(in_q, 16);
                            if collect_pos = 63 then
                                if in_last /= '1' then
                                    error_reg <= '1';
                                end if;
                                collect_pos <= 0;
                                state <= CONFIGURE;
                            else
                                if in_last = '1' then
                                    error_reg <= '1';
                                end if;
                                collect_pos <= collect_pos + 1;
                            end if;
                        end if;
                    when CONFIGURE =>
                        if cfg_ready = '1' then
                            send_pos <= 0;
                            state <= SEND;
                        end if;
                    when SEND =>
                        if s_ready = '1' then
                            if send_pos = 63 then
                                recv_pos <= 0;
                                state <= RECEIVE;
                            else
                                send_pos <= send_pos + 1;
                            end if;
                        end if;
                    when RECEIVE =>
                        if m_valid = '1' then
                            fd_i(recv_pos) <= signed(m_data(23 downto 0));
                            fd_q(recv_pos) <= signed(m_data(47 downto 24));
                            if recv_pos = 63 then
                                if m_last /= '1' then
                                    error_reg <= '1';
                                end if;
                                output_pos <= 0;
                                state <= OUTPUT_DATA;
                            else
                                if m_last = '1' then
                                    error_reg <= '1';
                                end if;
                                recv_pos <= recv_pos + 1;
                            end if;
                        end if;
                    when OUTPUT_DATA =>
                        if out_ready = '1' then
                            if output_pos = 63 then
                                if frames_done = G_NUM_FRAMES - 1 then
                                    frames_done <= G_NUM_FRAMES;
                                    state <= FINISHED;
                                else
                                    frames_done <= frames_done + 1;
                                    state <= COLLECT;
                                end if;
                            else
                                output_pos <= output_pos + 1;
                            end if;
                        end if;
                    when FINISHED =>
                        null;
                end case;
            end if;
        end if;
    end process;
end architecture;
