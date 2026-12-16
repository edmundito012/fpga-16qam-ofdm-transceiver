
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity ofdm_ifft64_wrapper is
    port (
        clk : in std_logic;
        rst : in std_logic;

        -- Entrada: 64 subportadoras en orden fftshift
        bin_i     : in signed(3 downto 0);
        bin_q     : in signed(3 downto 0);
        bin_index : in unsigned(5 downto 0);
        bin_valid : in std_logic;
        bin_ready : out std_logic;

        -- Salida: 64 muestras complejas de la IFFT
        sample_i     : out signed(23 downto 0);
        sample_q     : out signed(23 downto 0);
        sample_valid : out std_logic;
        sample_ready : in std_logic;
        sample_last  : out std_logic;

        -- Diagnostico
        error_protocol : out std_logic
    );
end ofdm_ifft64_wrapper;

architecture Behavioral of ofdm_ifft64_wrapper is

    --------------------------------------------------------
    -- 1. COMPONENTE IP FFT DE VIVADO
    --------------------------------------------------------

    component ifft64_ip
        port (
            aclk    : in std_logic;
            aresetn : in std_logic;

            s_axis_config_tdata  : in std_logic_vector(7 downto 0);
            s_axis_config_tvalid : in std_logic;
            s_axis_config_tready : out std_logic;

            s_axis_data_tdata  : in std_logic_vector(31 downto 0);
            s_axis_data_tvalid : in std_logic;
            s_axis_data_tready : out std_logic;
            s_axis_data_tlast  : in std_logic;

            m_axis_data_tdata  : out std_logic_vector(47 downto 0);
            m_axis_data_tvalid : out std_logic;
            m_axis_data_tready : in std_logic;
            m_axis_data_tlast  : out std_logic;

            event_frame_started         : out std_logic;
            event_tlast_unexpected      : out std_logic;
            event_tlast_missing         : out std_logic;
            event_status_channel_halt   : out std_logic;
            event_data_in_channel_halt  : out std_logic;
            event_data_out_channel_halt : out std_logic
        );
    end component;

    --------------------------------------------------------
    -- 2. ESTADOS Y MEMORIAS
    --------------------------------------------------------

    type state_t is (
        COLLECT,
        CONFIGURE,
        SEND,
        RECEIVE
    );

    signal state : state_t := COLLECT;

    type data_array_t is
        array (0 to 63) of signed(3 downto 0);

    signal buffer_i : data_array_t :=
        (others => (others => '0'));

    signal buffer_q : data_array_t :=
        (others => (others => '0'));

    signal collect_count : integer range 0 to 63 := 0;
    signal send_count    : integer range 0 to 63 := 0;
    signal recv_count    : integer range 0 to 63 := 0;

    --------------------------------------------------------
    -- 3. SEÑALES DE CONTROL
    --------------------------------------------------------

    signal resetn_ip : std_logic;

    signal cfg_valid : std_logic;
    signal cfg_ready : std_logic;

    signal data_valid : std_logic;
    signal data_ready : std_logic;
    signal data_last  : std_logic;

    signal output_ready : std_logic;

    signal fft_input_data : std_logic_vector(31 downto 0);
    signal fft_out_data   : std_logic_vector(47 downto 0);

    signal fft_out_valid : std_logic;
    signal fft_out_last  : std_logic;

    signal event_unexpected : std_logic;
    signal event_missing    : std_logic;

    signal error_reg : std_logic := '0';

    signal send_position : integer range 0 to 63;

begin

    --------------------------------------------------------
    -- 4. RESET ACTIVO BAJO DE LA IP
    --------------------------------------------------------

    resetn_ip <= not rst;

    --------------------------------------------------------
    -- 5. REORDENACION FFTSHIFT -> ORDEN NATURAL
    --------------------------------------------------------

    -- Para N=64:
    -- X_natural(k) = X_fftshift((k+32) mod 64)

    send_position <= (send_count + 32) mod 64;

    --------------------------------------------------------
    -- 6. HANDSHAKE DE ENTRADA
    --------------------------------------------------------

    bin_ready <= '1'
        when state = COLLECT and rst = '0'
        else '0';

    --------------------------------------------------------
    -- 7. HANDSHAKE DE CONFIGURACION Y DATOS
    --------------------------------------------------------

    cfg_valid <= '1'
        when state = CONFIGURE and rst = '0'
        else '0';

    data_valid <= '1'
        when state = SEND and rst = '0'
        else '0';

    data_last <= '1'
        when state = SEND and send_count = 63
             and rst = '0'
        else '0';

    -- La salida solo acepta muestras en RECEIVE.
    -- En SEND se mantiene TREADY=0 para no perder
    -- resultados que la IP produzca anticipadamente.

    output_ready <= sample_ready
        when state = RECEIVE and rst = '0'
        else '0';

    --------------------------------------------------------
    -- 8. PREPARACION DE DATOS COMPLEJOS
    --------------------------------------------------------

    -- Entrada IP:
    -- [31:16] = Q, imaginaria, 16 bits
    -- [15:0]  = I, real, 16 bits

    fft_input_data <=
        std_logic_vector(
            resize(buffer_q(send_position), 16)
        ) &
        std_logic_vector(
            resize(buffer_i(send_position), 16)
        );

    --------------------------------------------------------
    -- 9. SALIDA COMPLEJA DE LA IFFT
    --------------------------------------------------------

    -- Salida IP:
    -- [47:24] = Q, imaginaria, 24 bits
    -- [23:0]  = I, real, 24 bits

    sample_i <= signed(fft_out_data(23 downto 0));
    sample_q <= signed(fft_out_data(47 downto 24));

    sample_valid <= fft_out_valid
        when state = RECEIVE and rst = '0'
        else '0';

    sample_last <= fft_out_last
        when state = RECEIVE and rst = '0'
        else '0';

    --------------------------------------------------------
    -- 10. ERRORES
    --------------------------------------------------------

    error_protocol <=
        error_reg or
        event_unexpected or
        event_missing;

    --------------------------------------------------------
    -- 11. INSTANCIA DE LA IP IFFT64
    --------------------------------------------------------

    U_IFFT : ifft64_ip
        port map (
            aclk    => clk,
            aresetn => resetn_ip,

            -- FWD_INV = 0: IFFT
            s_axis_config_tdata  => x"00",
            s_axis_config_tvalid => cfg_valid,
            s_axis_config_tready => cfg_ready,

            -- Entrada AXI-Stream
            s_axis_data_tdata  => fft_input_data,
            s_axis_data_tvalid => data_valid,
            s_axis_data_tready => data_ready,
            s_axis_data_tlast  => data_last,

            -- Salida AXI-Stream
            m_axis_data_tdata  => fft_out_data,
            m_axis_data_tvalid => fft_out_valid,
            m_axis_data_tready => output_ready,
            m_axis_data_tlast  => fft_out_last,

            -- Eventos
            event_frame_started         => open,
            event_tlast_unexpected      => event_unexpected,
            event_tlast_missing         => event_missing,
            event_status_channel_halt   => open,
            event_data_in_channel_halt  => open,
            event_data_out_channel_halt => open
        );

    --------------------------------------------------------
    -- 12. MAQUINA DE ESTADOS
    --------------------------------------------------------

    process(clk)
        variable k : integer;
    begin
        if rising_edge(clk) then

            if rst = '1' then

                state <= COLLECT;

                collect_count <= 0;
                send_count    <= 0;
                recv_count    <= 0;

                error_reg <= '0';

                buffer_i <= (others => (others => '0'));
                buffer_q <= (others => (others => '0'));

            else

                case state is

                    ----------------------------------------
                    -- COLLECT: almacenar 64 subportadoras
                    ----------------------------------------

                    when COLLECT =>

                        if bin_valid = '1' then

                            k := to_integer(bin_index);

                            if k /= collect_count then
                                error_reg <= '1';
                            end if;

                            buffer_i(k) <= bin_i;
                            buffer_q(k) <= bin_q;

                            if collect_count = 63 then
                                collect_count <= 0;
                                state <= CONFIGURE;
                            else
                                collect_count <= collect_count + 1;
                            end if;

                        end if;

                    ----------------------------------------
                    -- CONFIGURE: seleccionar IFFT
                    ----------------------------------------

                    when CONFIGURE =>

                        if cfg_valid = '1' and
                           cfg_ready = '1' then

                            send_count <= 0;
                            state <= SEND;

                        end if;

                    ----------------------------------------
                    -- SEND: transmitir 64 bins a la IP
                    ----------------------------------------

                    when SEND =>

                        if data_valid = '1' and
                           data_ready = '1' then

                            if send_count = 63 then
                                send_count <= 0;
                                recv_count <= 0;
                                state <= RECEIVE;
                            else
                                send_count <= send_count + 1;
                            end if;

                        end if;

                    ----------------------------------------
                    -- RECEIVE: recoger las 64 muestras
                    ----------------------------------------

                    when RECEIVE =>

                        if fft_out_valid = '1' and
                           output_ready = '1' then

                            if recv_count = 63 then

                                if fft_out_last /= '1' then
                                    error_reg <= '1';
                                end if;

                                recv_count <= 0;
                                state <= COLLECT;

                            else

                                if fft_out_last = '1' then
                                    error_reg <= '1';
                                end if;

                                recv_count <= recv_count + 1;

                            end if;

                        end if;

                end case;

            end if;

        end if;
    end process;

end Behavioral;
