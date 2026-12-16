library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Adaptador del IP AMD/Xilinx CORDIC v6.0 (Rotate).
-- Conserva exactamente el criterio de escalado y redondeo original:
--   I/Q de 24 bits -> Q2.14: valor * 32, saturado a +/-16384
--   Q2.14 -> 24 bits: redondeo simetrico (magnitud+16)/32.
--
-- MEJORA PARA TIMING:
--   IP CORDIC -> registro RAW -> registro MAGNITUD+16
--             -> registro salida I/Q -> demapper.
-- No realiza conversion aritmetica combinacional desde m_axis_dout_tdata
-- hasta el demapper. Un unico elemento en vuelo, sin perdida con backpressure.
-- Compatible con el mismo entity y los mismos puertos existentes.
--
-- Configuracion IP: Rotate, 16/16, SignedFraction, Radians,
-- Parallel, Maximum pipelining, Blocking, Embedded Multiplier,
-- Cartesian TLAST, Pass Cartesian TLAST, ARESETn.
entity ofdm_cordic_rotate_ip_adapter is
  port (
    clk            : in  std_logic;
    rst            : in  std_logic;
    in_i           : in  signed(23 downto 0);
    in_q           : in  signed(23 downto 0);
    in_phase_q16   : in  signed(31 downto 0);
    in_valid       : in  std_logic;
    in_ready       : out std_logic;
    in_last        : in  std_logic;
    out_i          : out signed(23 downto 0);
    out_q          : out signed(23 downto 0);
    out_valid      : out std_logic;
    out_ready      : in  std_logic;
    out_last       : out std_logic;
    scale_overflow : out std_logic
  );
end entity;

architecture RTL of ofdm_cordic_rotate_ip_adapter is
  type state_t is (
    IDLE, SEND_CHANNELS, WAIT_RESULT,
    PREPARE_ROUND, FORMAT_OUTPUT, HOLD_OUTPUT
  );
  signal state : state_t := IDLE;

  signal cart_pending, phase_pending : std_logic := '0';
  signal cart_data_reg : std_logic_vector(31 downto 0) := (others => '0');
  signal phase_reg     : std_logic_vector(15 downto 0) := (others => '0');
  signal last_reg      : std_logic := '0';
  signal over_reg      : std_logic := '0';

  signal c_valid, c_ready : std_logic;
  signal p_valid, p_ready : std_logic;
  signal m_valid, m_ready, m_last : std_logic;
  signal m_data : std_logic_vector(31 downto 0);

  -- Etapas de pipeline de SALIDA.
  signal raw_data_reg : std_logic_vector(31 downto 0) := (others => '0');
  signal raw_last_reg : std_logic := '0';
  signal magnitude_i_reg : unsigned(16 downto 0) := (others => '0');
  signal magnitude_q_reg : unsigned(16 downto 0) := (others => '0');
  signal negative_i_reg, negative_q_reg : std_logic := '0';
  signal result_i_reg, result_q_reg : signed(23 downto 0) := (others => '0');
  signal result_last_reg : std_logic := '0';

  function to_cart_q14(v : signed(23 downto 0))
    return std_logic_vector is
    variable w : signed(23 downto 0);
  begin
    if v > to_signed(512,24) then
      return std_logic_vector(to_signed(16384,16));
    elsif v < to_signed(-512,24) then
      return std_logic_vector(to_signed(-16384,16));
    end if;
    w := shift_left(v,5);
    return std_logic_vector(resize(w,16));
  end function;

  function phase_to_q13(v : signed(31 downto 0))
    return std_logic_vector is
    variable w : signed(31 downto 0);
  begin
    w := shift_right(v,3);
    return std_logic_vector(resize(w,16));
  end function;

  -- Primera mitad del redondeo original:
  --   valor >=0: magnitud = valor+16
  --   valor < 0: magnitud = -valor+16
  -- Trabaja en 17 bits para admitir -32768 sin desbordamiento.
  function magnitude_plus_half(v : signed(15 downto 0))
    return unsigned is
    variable ext : signed(16 downto 0);
  begin
    ext := resize(v,17);
    if v(15) = '1' then
      return unsigned(to_signed(16,17) - ext);
    else
      return unsigned(ext + to_signed(16,17));
    end if;
  end function;

  -- Segunda mitad del mismo redondeo: division entera de magnitud
  -- por 32 y reposicion del signo. Es BIT-A-BIT equivalente a:
  --   si n>=0:  (n+16)/32
  --   si n<0:  -((-n+16)/32)
  function finish_round(mag : unsigned(16 downto 0); negative : std_logic)
    return signed is
    variable value : signed(17 downto 0);
  begin
    value := signed('0' & mag);
    value := shift_right(value,5);
    if negative = '1' then
      value := -value;
    end if;
    return resize(value,24);
  end function;
begin
  in_ready <= '1' when state = IDLE else '0';
  scale_overflow <= over_reg;

  c_valid <= '1' when state = SEND_CHANNELS and cart_pending = '1' else '0';
  p_valid <= '1' when state = SEND_CHANNELS and phase_pending = '1' else '0';

  -- Se acepta el resultado del IP SOLO cuando hay espacio en raw_data_reg.
  -- Un unico elemento en vuelo: no hay riesgos de sobrescritura.
  m_ready <= '1' when state = WAIT_RESULT else '0';

  out_i <= result_i_reg;
  out_q <= result_q_reg;
  out_valid <= '1' when state = HOLD_OUTPUT else '0';
  out_last <= result_last_reg when state = HOLD_OUTPUT else '0';

  U_CORDIC_ROTATE : entity work.cordic_rotate_ip
    port map (
      aclk                     => clk,
      aresetn                  => not rst,
      s_axis_phase_tvalid      => p_valid,
      s_axis_phase_tready      => p_ready,
      s_axis_phase_tdata       => phase_reg,
      s_axis_cartesian_tvalid  => c_valid,
      s_axis_cartesian_tready  => c_ready,
      s_axis_cartesian_tlast   => last_reg,
      s_axis_cartesian_tdata   => cart_data_reg,
      m_axis_dout_tvalid       => m_valid,
      m_axis_dout_tready       => m_ready,
      m_axis_dout_tlast        => m_last,
      m_axis_dout_tdata        => m_data
    );

  process(clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        state <= IDLE;
        cart_pending <= '0';
        phase_pending <= '0';
        cart_data_reg <= (others => '0');
        phase_reg <= (others => '0');
        last_reg <= '0';
        over_reg <= '0';
        raw_data_reg <= (others => '0');
        raw_last_reg <= '0';
        magnitude_i_reg <= (others => '0');
        magnitude_q_reg <= (others => '0');
        negative_i_reg <= '0';
        negative_q_reg <= '0';
        result_i_reg <= (others => '0');
        result_q_reg <= (others => '0');
        result_last_reg <= '0';
      else
        case state is
          when IDLE =>
            if in_valid = '1' then -- in_ready = '1'
              cart_data_reg <= to_cart_q14(in_q) & to_cart_q14(in_i);
              phase_reg <= phase_to_q13(in_phase_q16);
              last_reg <= in_last;
              cart_pending <= '1';
              phase_pending <= '1';
              if in_i > to_signed(512,24) or in_i < to_signed(-512,24) or
                 in_q > to_signed(512,24) or in_q < to_signed(-512,24) then
                over_reg <= '1'; -- Sticky hasta reset (igual que antes).
              end if;
              state <= SEND_CHANNELS;
            end if;

          when SEND_CHANNELS =>
            -- Cada canal AXI admite una transferencia independiente.
            if cart_pending = '1' and c_ready = '1' then
              cart_pending <= '0';
            end if;
            if phase_pending = '1' and p_ready = '1' then
              phase_pending <= '0';
            end if;
            if (cart_pending = '0' or c_ready = '1') and
               (phase_pending = '0' or p_ready = '1') then
              state <= WAIT_RESULT;
            end if;

          when WAIT_RESULT =>
            if m_valid = '1' then -- m_ready='1'
              raw_data_reg <= m_data; -- SOLO REGISTROS desde el IP.
              raw_last_reg <= m_last;
              state <= PREPARE_ROUND;
            end if;

          when PREPARE_ROUND =>
            magnitude_i_reg <= magnitude_plus_half(signed(raw_data_reg(15 downto 0)));
            magnitude_q_reg <= magnitude_plus_half(signed(raw_data_reg(31 downto 16)));
            negative_i_reg <= raw_data_reg(15);
            negative_q_reg <= raw_data_reg(31);
            state <= FORMAT_OUTPUT;

          when FORMAT_OUTPUT =>
            result_i_reg <= finish_round(magnitude_i_reg, negative_i_reg);
            result_q_reg <= finish_round(magnitude_q_reg, negative_q_reg);
            result_last_reg <= raw_last_reg;
            state <= HOLD_OUTPUT;

          when HOLD_OUTPUT =>
            -- VALID y datos permanecen estables hasta la aceptacion.
            if out_ready = '1' then -- out_valid='1'
              state <= IDLE;
            end if;
        end case;
      end if;
    end if;
  end process;
end architecture;
