-- Adaptador original para CORDIC v6.0 ArcTan (AMD/Xilinx).
-- Recibe SOLO muestras piloto FFT sin normalizar (24 bits I/Q), cuatro por trama.
-- No conectar directamente a 52 subportadoras sin el demultiplexado de pilotos.
-- La fase nominal de los pilotos es +pi/4, porque pilot = 1+j.
-- Requiere el IP cordic_phase_ip ya generado con:
-- ArcTan, Radians, Input/Output 16, Blocking, Cartesian TLAST, Output TREADY, ARESETn.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity ofdm_pilot_phase_ip_estimator is
  generic (
    -- Ganancia compartida previa, antes de limitar amplitud mediante shifts
    G_PRE_SHIFT : natural := 4
  );
  port (
    clk           : in  std_logic;
    rst           : in  std_logic;  -- reset activo alto
    pilot_i       : in  signed(23 downto 0);
    pilot_q       : in  signed(23 downto 0);
    pilot_valid   : in  std_logic;
    pilot_ready   : out std_logic;
    -- Fase estimada para CADA TRAMA (tras cuatro pilotos)
    phase_q16     : out signed(31 downto 0); -- rad * 2^16
    phase_ip_q13  : out signed(15 downto 0); -- atan2(Q,I) * 2^13, sin restar pi/4
    phase_valid   : out std_logic;
    phase_ready   : in  std_logic;
    tlast_error   : out std_logic
  );
end entity;

architecture rtl of ofdm_pilot_phase_ip_estimator is
  type state_t is (COLLECT, NORMALIZE, SEND_IP, WAIT_IP, EMIT);
  signal state : state_t := COLLECT;
  signal pilot_count : integer range 0 to 3 := 0;
  signal acc_i, acc_q : signed(25 downto 0) := (others => '0');
  signal norm_i, norm_q : signed(31 downto 0) := (others => '0');

  signal s_valid, s_ready : std_logic;
  signal s_data : std_logic_vector(31 downto 0);
  signal m_valid, m_ready, m_last : std_logic;
  signal m_data : std_logic_vector(15 downto 0);
  signal phase_q16_reg : signed(31 downto 0) := (others => '0');
  signal phase_ip_reg : signed(15 downto 0) := (others => '0');
  signal err_last : std_logic := '0';

  constant C_PI_OVER_4_Q13 : integer := 6434; -- round(pi/4 * 8192)
  constant C_LIMIT_P : signed(31 downto 0) := to_signed(16383, 32);
  constant C_LIMIT_N : signed(31 downto 0) := to_signed(-16384, 32);
begin
  assert G_PRE_SHIFT <= 5
    report "G_PRE_SHIFT no puede exceder 5 para evitar overflow en 32 bits"
    severity failure;

  pilot_ready  <= '1' when state = COLLECT else '0';
  phase_valid  <= '1' when state = EMIT else '0';
  phase_q16    <= phase_q16_reg;
  phase_ip_q13 <= phase_ip_reg;
  tlast_error  <= err_last;

  s_valid <= '1' when state = SEND_IP else '0';
  m_ready <= '1' when state = WAIT_IP else '0';
  -- Paquete IP: X (I) bits 15:0; Y (Q) bits 31:16
  s_data  <= std_logic_vector(norm_q(15 downto 0)) &
             std_logic_vector(norm_i(15 downto 0));

  U_CORDIC_ARCTAN : entity work.cordic_phase_ip
    port map (
      aclk                    => clk,
      aresetn                 => not rst,
      s_axis_cartesian_tvalid => s_valid,
      s_axis_cartesian_tready => s_ready,
      s_axis_cartesian_tlast  => '1',
      s_axis_cartesian_tdata  => s_data,
      m_axis_dout_tvalid      => m_valid,
      m_axis_dout_tready      => m_ready,
      m_axis_dout_tlast       => m_last,
      m_axis_dout_tdata       => m_data
    );

  process(clk)
    variable next_i, next_q : signed(25 downto 0);
    variable delta_q13 : signed(31 downto 0);
  begin
    if rising_edge(clk) then
      if rst = '1' then
        state <= COLLECT;
        pilot_count <= 0;
        acc_i <= (others => '0');
        acc_q <= (others => '0');
        norm_i <= (others => '0');
        norm_q <= (others => '0');
        phase_q16_reg <= (others => '0');
        phase_ip_reg <= (others => '0');
        err_last <= '0';
      else
        case state is
          when COLLECT =>
            if pilot_valid = '1' then  -- pilot_ready es 1 en COLLECT
              next_i := acc_i + resize(pilot_i, 26);
              next_q := acc_q + resize(pilot_q, 26);
              acc_i <= next_i;
              acc_q <= next_q;
              if pilot_count = 3 then
                pilot_count <= 0;
                norm_i <= shift_left(resize(next_i,32), G_PRE_SHIFT);
                norm_q <= shift_left(resize(next_q,32), G_PRE_SHIFT);
                state <= NORMALIZE;
              else
                pilot_count <= pilot_count + 1;
              end if;
            end if;

          when NORMALIZE =>
            -- Desplaza I y Q juntos para mantener atan2(Q,I) SIN clipping
            -- Convierte los valores brutos a una codificacion valida Q2.14
            -- con -1 <= I,Q <= 1.
            if (norm_i > C_LIMIT_P) or (norm_i < C_LIMIT_N) or
               (norm_q > C_LIMIT_P) or (norm_q < C_LIMIT_N) then
              norm_i <= shift_right(norm_i,1);
              norm_q <= shift_right(norm_q,1);
            else
              state <= SEND_IP;
            end if;

          when SEND_IP =>
            if s_ready = '1' then  -- s_valid = 1 en SEND_IP
              state <= WAIT_IP;
            end if;

          when WAIT_IP =>
            if m_valid = '1' then -- m_ready = 1 en WAIT_IP
              phase_ip_reg <= signed(m_data);
              delta_q13 := resize(signed(m_data),32) -
                           to_signed(C_PI_OVER_4_Q13,32);
              -- Q3.13 -> Q16: multiplicar por 8
              phase_q16_reg <= shift_left(delta_q13,3);
              if m_last /= '1' then
                err_last <= '1';
              end if;
              state <= EMIT;
            end if;

          when EMIT =>
            if phase_ready = '1' then  -- phase_valid = 1 en EMIT
              acc_i <= (others => '0');
              acc_q <= (others => '0');
              state <= COLLECT;
            end if;
        end case;
      end if;
    end if;
  end process;
end architecture;
