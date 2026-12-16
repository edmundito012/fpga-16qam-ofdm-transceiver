-- Testbench de 3 tramas de 4 pilotos con el IP CORDIC oficial.
-- Requiere ofdm_pilot_phase_ip_estimator.vhd y cordic_phase_ip generado.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;

entity tb_ofdm_pilot_phase_ip_estimator is
end entity;

architecture tb of tb_ofdm_pilot_phase_ip_estimator is
  constant HALF : time := 2358 ps; -- ~212 MHz
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal pi24, pq24 : signed(23 downto 0) := (others => '0');
  signal p_valid, p_ready : std_logic := '0';
  signal phase_q16 : signed(31 downto 0);
  signal phase_ip_q13 : signed(15 downto 0);
  signal phase_valid : std_logic;
  signal phase_ready : std_logic := '0';
  signal tlast_error : std_logic;
begin
  clk <= not clk after HALF;

  DUT : entity work.ofdm_pilot_phase_ip_estimator
    port map(
      clk => clk, rst => rst,
      pilot_i => pi24, pilot_q => pq24,
      pilot_valid => p_valid, pilot_ready => p_ready,
      phase_q16 => phase_q16, phase_ip_q13 => phase_ip_q13,
      phase_valid => phase_valid, phase_ready => phase_ready,
      tlast_error => tlast_error
    );

  STIMULUS : process
    procedure send_pilot(x : integer; y : integer) is
    begin
      pi24 <= to_signed(x,24);
      pq24 <= to_signed(y,24);
      p_valid <= '1';
      loop
        wait until rising_edge(clk);
        exit when p_ready = '1';
      end loop;
      p_valid <= '0';
    end procedure;

    procedure send_frame(x : integer; y : integer) is
    begin
      for k in 1 to 4 loop
        send_pilot(x,y);
      end loop;
    end procedure;

    procedure check_phase(expected : real) is
      variable measured : real;
      variable saved : signed(31 downto 0);
    begin
      wait until phase_valid = '1' for 20 us;
      assert phase_valid = '1'
        report "TIMEOUT esperando a cordic_phase_ip"
        severity failure;
      saved := phase_q16;
      -- Bloqueamos la salida cinco flancos: phase_valid y el dato no deben cambiar.
      for k in 1 to 5 loop
        wait until rising_edge(clk);
        assert phase_valid = '1' and phase_q16 = saved
          report "Error: salida inestable durante backpressure"
          severity failure;
      end loop;
      measured := real(to_integer(saved)) / 65536.0;
      assert abs(measured - expected) < 0.025
        report "Fase incorrecta: obtenido " & real'image(measured) &
               " esperado " & real'image(expected)
        severity failure;
      assert tlast_error = '0'
        report "El TLAST del CORDIC no coincide"
        severity failure;
      report "Fase estimada: " & real'image(measured) severity note;
      phase_ready <= '1';
      wait until rising_edge(clk);
      phase_ready <= '0';
      wait until rising_edge(clk);
    end procedure;
  begin
    wait for 50 ns;
    wait until rising_edge(clk);
    rst <= '0';
    -- Pilotos originales = (64,64), fase residual aproximadamente 0.
    send_frame(64,64);
    check_phase(0.0);
    -- (38,82) representa un piloto girado aproximadamente +0.35 rad.
    send_frame(38,82);
    check_phase(0.35);
    -- (82,38) representa un piloto girado aproximadamente -0.35 rad.
    send_frame(82,38);
    check_phase(-0.35);

    report "TEST IP CORDIC ARCTAN SUPERADO: 3 TRAMAS, 12 PILOTOS, TLAST/READY OK"
      severity note;
    stop;
    wait;
  end process;

  WATCHDOG : process
  begin
    wait for 80 us;
    assert false report "TIMEOUT general testbench IP CORDIC" severity failure;
  end process;
end architecture;
