-- Testbench autosuficiente del adaptador CORDIC Rotate IP.
-- Prueba 16 vectores 16-QAM, dos fases, backpressure, TLAST,
-- conteo y precision. Seno/coseno/real aparecen SOLO en el testbench.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use std.env.all;

entity tb_ofdm_cordic_rotate_ip_adapter is
end entity;

architecture tb of tb_ofdm_cordic_rotate_ip_adapter is
  constant HALF : time := 2358 ps;
  constant PHI : real := 0.35;
  constant N : integer := 16;
  constant TOLERANCE : integer := 5;
  constant PHI_Q16 : integer := 22938; -- round(0.35*65536)

  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal in_i, in_q, out_i, out_q : signed(23 downto 0) := (others => '0');
  signal in_phase_q16 : signed(31 downto 0) := (others => '0');
  signal in_valid, in_ready, in_last : std_logic := '0';
  signal out_valid, out_ready, out_last : std_logic := '0';
  signal scale_overflow : std_logic;
  signal sent, received, stalls : integer := 0;
  signal test_done : std_logic := '0';

  function orig_i(pos : integer) return integer is
  begin
    case pos mod 8 is
      when 0 => return 64;
      when 1 => return -64;
      when 2 => return 192;
      when 3 => return -192;
      when 4 => return 64;
      when 5 => return -64;
      when 6 => return 192;
      when others => return -192;
    end case;
  end function;

  function orig_q(pos : integer) return integer is
  begin
    case pos mod 8 is
      when 0 => return 64;
      when 1 => return -64;
      when 2 => return 64;
      when 3 => return 64;
      when 4 => return -192;
      when 5 => return 192;
      when 6 => return 192;
      when others => return -192;
    end case;
  end function;
begin
  clk <= not clk after HALF;

  DUT : entity work.ofdm_cordic_rotate_ip_adapter
    port map (
      clk => clk, rst => rst,
      in_i => in_i, in_q => in_q, in_phase_q16 => in_phase_q16,
      in_valid => in_valid, in_ready => in_ready, in_last => in_last,
      out_i => out_i, out_q => out_q,
      out_valid => out_valid, out_ready => out_ready, out_last => out_last,
      scale_overflow => scale_overflow
    );

  READY_DRIVER : process(clk)
    variable tick : natural := 0;
  begin
    if rising_edge(clk) then
      if rst = '1' then
        tick := 0;
        out_ready <= '0';
      else
        tick := tick + 1;
        if tick < 90 or (tick mod 31) < 10 then
          out_ready <= '0';
        else
          out_ready <= '1';
        end if;
      end if;
    end if;
  end process;

  MONITOR : process(clk)
    variable paused : boolean := false;
    variable held_i, held_q : signed(23 downto 0);
    variable held_last : std_logic;
    variable pos : integer;
  begin
    if rising_edge(clk) then
      if rst = '1' then
        paused := false;
        received <= 0;
        stalls <= 0;
      else
        if paused then
          assert out_valid = '1' and out_i = held_i and
                 out_q = held_q and out_last = held_last
            report "ROTATE: salida inestable con out_ready=0"
            severity failure;
        end if;
        paused := (out_valid = '1' and out_ready = '0');
        if paused then
          held_i := out_i;
          held_q := out_q;
          held_last := out_last;
          stalls <= stalls + 1;
        end if;
        if out_valid = '1' and out_ready = '1' then
          assert received < N
            report "ROTATE: se recibieron salidas de mas" severity failure;
          pos := received;
          assert abs(to_integer(out_i) - orig_i(pos)) <= TOLERANCE
            report "ROTATE: diferencia excesiva en I de muestra " & integer'image(pos) &
                   "; obtenido " & integer'image(to_integer(out_i)) &
                   "; esperado " & integer'image(orig_i(pos))
            severity failure;
          assert abs(to_integer(out_q) - orig_q(pos)) <= TOLERANCE
            report "ROTATE: diferencia excesiva en Q de muestra " & integer'image(pos) &
                   "; obtenido " & integer'image(to_integer(out_q)) &
                   "; esperado " & integer'image(orig_q(pos))
            severity failure;
          if (pos mod 8) = 7 then
            assert out_last = '1' report "ROTATE: falta TLAST" severity failure;
          else
            assert out_last = '0' report "ROTATE: TLAST inesperado" severity failure;
          end if;
          received <= received + 1;
        end if;
      end if;
    end if;
  end process;

  STIMULUS : process
    variable a, b : integer;
    variable theta : real;
    variable accepted : boolean;
  begin
    wait for 100 ns;
    wait until falling_edge(clk);
    rst <= '0';
    -- Dos tramas de 8 simbolos. Primeras 8 con canal +0.35 y
    -- compensacion -0.35; siguientes con canal -0.35, correccion +0.35.
    for k in 0 to N-1 loop
      wait until falling_edge(clk);
      a := orig_i(k);
      b := orig_q(k);
      if k < 8 then
        theta := PHI;
        in_phase_q16 <= to_signed(-PHI_Q16,32);
      else
        theta := -PHI;
        in_phase_q16 <= to_signed(PHI_Q16,32);
      end if;
      in_i <= to_signed(integer(round(real(a)*cos(theta)-real(b)*sin(theta))),24);
      in_q <= to_signed(integer(round(real(a)*sin(theta)+real(b)*cos(theta))),24);
      if (k mod 8) = 7 then in_last <= '1';
      else in_last <= '0'; end if;
      in_valid <= '1';
      accepted := false;
      for cycle in 1 to 2000 loop
        wait until rising_edge(clk);
        if in_ready = '1' then
          accepted := true;
          exit;
        end if;
      end loop;
      assert accepted report "ROTATE: timeout de entrada READY" severity failure;
      -- Nunca cambiar VALID, I/Q o fase en el mismo flanco de captura.
      wait until falling_edge(clk);
      in_valid <= '0';
      in_last <= '0';
      sent <= k+1;
    end loop;
    if received /= N then
      wait until received = N for 30 us;
    end if;
    assert received = N report "ROTATE: no se recibieron 16 muestras" severity failure;
    assert sent = N report "ROTATE: error de conteo de entradas" severity failure;
    assert stalls > 0 report "ROTATE: no se probo backpressure" severity failure;
    assert scale_overflow = '0'
      report "ROTATE: hubo clipping de entrada Q2.14" severity failure;
    wait until falling_edge(clk);
    test_done <= '1';
    report "TEST CORDIC ROTATE IP SUPERADO: 16 MUESTRAS, 2 FASES +/-0.35" severity note;
    report "DATOS I/Q CORREGIDOS, TLAST, READY Y BACKPRESSURE OK" severity note;
    stop;
    wait;
  end process;

  WATCHDOG : process
  begin
    wait for 60 us;
    assert test_done = '1'
      report "TIMEOUT GENERAL en testbench del IP ROTATE" severity failure;
    wait;
  end process;
end architecture;
