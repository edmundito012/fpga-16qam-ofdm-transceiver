library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Correccion OFDM con 2 IP oficiales CORDIC de AMD/Xilinx.
-- Entrada por trama: 4 pilotos (1+j) y 48 datos; TLAST en la posicion 51.
-- Reutiliza los dos adaptadores validados de los pasos 1 y 2.
-- Guarda una trama de 52 simbolos, estima UNA fase y la aplica
-- a los 52 simbolos mediante el IP Rotate.
-- Es una rama ALTERNATIVA al ofdm_pilot_cordic_corrector original.
entity ofdm_pilot_cordic_ip_corrector is
  generic (
    G_NUM_FRAMES        : positive := 43;
    G_CLIP_AS_PROTOCOL  : boolean := true
);
  port (
    clk             : in  std_logic;
    rst             : in  std_logic;
    in_i            : in  signed(23 downto 0);
    in_q            : in  signed(23 downto 0);
    in_valid        : in  std_logic;
    in_ready        : out std_logic;
    in_last         : in  std_logic;
    in_is_pilot     : in  std_logic;
    out_i           : out signed(23 downto 0);
    out_q           : out signed(23 downto 0);
    out_valid       : out std_logic;
    out_ready       : in  std_logic;
    out_last        : out std_logic;
    out_is_pilot    : out std_logic;
    phase_q16       : out signed(31 downto 0);
    phase_valid     : out std_logic;
    done            : out std_logic;
    error_protocol  : out std_logic
  );
end entity;

architecture rtl of ofdm_pilot_cordic_ip_corrector is
  type sample_t is array (0 to 51) of signed(23 downto 0);
  type state_t is (
    COLLECT, SEND_PILOTS, WAIT_PHASE,
    SEND_ROTATE, WAIT_ROTATE, NEXT_FRAME, FINISHED
  );

  signal state : state_t := COLLECT;
  signal buf_i, buf_q : sample_t := (others => (others => '0'));
  signal write_pos : natural range 0 to 51 := 0;
  signal pilot_pos : natural range 0 to 4 := 0;
  signal read_pos  : natural range 0 to 51 := 0;
  signal frame_pos : natural range 0 to G_NUM_FRAMES := 0;

  signal phase_reg : signed(31 downto 0) := (others => '0');
  signal phase_pulse : std_logic := '0';
  signal error_reg : std_logic := '0';

  signal pilot_valid_s, pilot_ready_s : std_logic;
  signal estimate_valid_s, estimate_ready_s : std_logic;
  signal estimated_phase_s : signed(31 downto 0);
  signal pilot_tlast_error_s : std_logic;

  signal rotate_valid_s, rotate_ready_s : std_logic;
  signal rotated_valid_s, rotated_ready_s, rotated_last_s : std_logic;
  signal rotated_i_s, rotated_q_s : signed(23 downto 0);
  signal scale_overflow_s : std_logic;
  signal pilot_data_i, pilot_data_q : signed(23 downto 0);
  signal rotate_last_s : std_logic;
begin
  -- La entrada solo se acepta al recoger una trama. No hay muestras perdidas:
  -- el extractor debe respetar VALID/READY durante toda la fase de correccion.
  in_ready <= '1' when state = COLLECT else '0';

  -- Reproduccion de los cuatro pilotos almacenados, por handshakes.
  pilot_data_i <= buf_i(pilot_pos) when pilot_pos < 4 else (others => '0');
  pilot_data_q <= buf_q(pilot_pos) when pilot_pos < 4 else (others => '0');
  rotate_last_s <= '1' when read_pos = 51 else '0';

  pilot_valid_s <= '1' when state = SEND_PILOTS and pilot_pos < 4 else '0';
  estimate_ready_s <= '1' when state = WAIT_PHASE else '0';
  phase_q16 <= phase_reg;
  phase_valid <= phase_pulse;

  U_ESTIMADOR : entity work.ofdm_pilot_phase_ip_estimator
    port map (
      clk => clk, rst => rst,
      pilot_i => pilot_data_i,
      pilot_q => pilot_data_q,
      pilot_valid => pilot_valid_s,
      pilot_ready => pilot_ready_s,
      phase_q16 => estimated_phase_s,
      phase_ip_q13 => open,
      phase_valid => estimate_valid_s,
      phase_ready => estimate_ready_s,
      tlast_error => pilot_tlast_error_s
    );

  -- El IP Rotate recibe fase EN CADA MUESTRA, no una unica fase por trama.
  -- Por eso el adaptador toma -phase_reg en cada una de las 52 posiciones.
  rotate_valid_s <= '1' when state = SEND_ROTATE else '0';
  rotated_ready_s <= out_ready when state = WAIT_ROTATE else '0';

  U_ROTADOR : entity work.ofdm_cordic_rotate_ip_adapter
    port map (
      clk => clk, rst => rst,
      in_i => buf_i(read_pos),
      in_q => buf_q(read_pos),
      in_phase_q16 => -phase_reg,
      in_valid => rotate_valid_s,
      in_ready => rotate_ready_s,
      in_last => rotate_last_s,
      out_i => rotated_i_s,
      out_q => rotated_q_s,
      out_valid => rotated_valid_s,
      out_ready => rotated_ready_s,
      out_last => rotated_last_s,
      scale_overflow => scale_overflow_s
    );

  out_i <= rotated_i_s;
  out_q <= rotated_q_s;
  out_valid <= rotated_valid_s when state = WAIT_ROTATE else '0';
  out_last <= rotated_last_s when state = WAIT_ROTATE else '0';
  out_is_pilot <= '1' when read_pos < 4 else '0';
  done <= '1' when state = FINISHED else '0';
  -- Los errores estructurales siempre se notifican.
-- El recorte numerico puede clasificarse por separado en T8.

error_protocol <=
    (error_reg or pilot_tlast_error_s or scale_overflow_s)
    when G_CLIP_AS_PROTOCOL else
    (error_reg or pilot_tlast_error_s);

  process(clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        state <= COLLECT;
        write_pos <= 0;
        pilot_pos <= 0;
        read_pos <= 0;
        frame_pos <= 0;
        phase_reg <= (others => '0');
        phase_pulse <= '0';
        error_reg <= '0';
      else
        phase_pulse <= '0';
        case state is
          when COLLECT =>
            if in_valid = '1' then
              buf_i(write_pos) <= in_i;
              buf_q(write_pos) <= in_q;

              if write_pos < 4 then
                if in_is_pilot /= '1' then error_reg <= '1'; end if;
              elsif in_is_pilot /= '0' then
                error_reg <= '1';
              end if;
              if (write_pos = 51 and in_last /= '1') or
                 (write_pos /= 51 and in_last /= '0') then
                error_reg <= '1';
              end if;

              if write_pos = 51 then
                pilot_pos <= 0;
                state <= SEND_PILOTS;
              else
                write_pos <= write_pos + 1;
              end if;
            end if;

          when SEND_PILOTS =>
            if pilot_valid_s = '1' and pilot_ready_s = '1' then
              if pilot_pos = 3 then
                pilot_pos <= 4;
                state <= WAIT_PHASE;
              else
                pilot_pos <= pilot_pos + 1;
              end if;
            end if;

          when WAIT_PHASE =>
            if estimate_valid_s = '1' then
              phase_reg <= estimated_phase_s;
              phase_pulse <= '1';
              read_pos <= 0;
              state <= SEND_ROTATE;
            end if;

          when SEND_ROTATE =>
            if rotate_ready_s = '1' then
              state <= WAIT_ROTATE;
            end if;

          when WAIT_ROTATE =>
            if rotated_valid_s = '1' and out_ready = '1' then
              if (read_pos = 51 and rotated_last_s /= '1') or
                 (read_pos /= 51 and rotated_last_s /= '0') then
                error_reg <= '1';
              end if;
              if read_pos = 51 then
                state <= NEXT_FRAME;
              else
                read_pos <= read_pos + 1;
                state <= SEND_ROTATE;
              end if;
            end if;

          when NEXT_FRAME =>
            if frame_pos = G_NUM_FRAMES-1 then
              frame_pos <= G_NUM_FRAMES;
              state <= FINISHED;
            else
              frame_pos <= frame_pos + 1;
              write_pos <= 0;
              pilot_pos <= 0;
              read_pos <= 0;
              state <= COLLECT;
            end if;

          when FINISHED =>
            null;
        end case;
      end if;
    end if;
  end process;
end architecture;
