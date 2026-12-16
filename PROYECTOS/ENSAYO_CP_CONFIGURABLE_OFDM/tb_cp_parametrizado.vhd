library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use STD.ENV.ALL;

entity tb_cp_parametrizado is
end entity;

architecture TB of tb_cp_parametrizado is
    constant HALF : time := 2358 ps;
    signal clk       : std_logic := '0';
    signal rst       : std_logic := '1';
    signal pass16    : std_logic := '0';
    signal pass08    : std_logic := '0';
    signal test_done : std_logic := '0';
begin
    clk <= not clk after HALF;
    RESET_STIM : process
    begin
        rst <= '1';
        wait for 100 ns;
        wait until falling_edge(clk);
        rst <= '0';
        wait;
    end process;

    CASE_16 : entity work.cp_case_checker
        generic map (G_CP_LEN => 16, G_FRAMES => 3)
        port map (clk => clk, rst => rst, passed => pass16);

    CASE_08 : entity work.cp_case_checker
        generic map (G_CP_LEN => 8, G_FRAMES => 3)
        port map (clk => clk, rst => rst, passed => pass08);

    RESULTADOS : process
    begin
        wait until pass16 = '1' and pass08 = '1' for 150 us;
        assert pass16 = '1' and pass08 = '1'
            report "TIMEOUT: no han terminado ambos casos" severity failure;
        test_done <= '1';
        wait for 1 ns;
        report "========================================" severity note;
        report "PRUEBA CP CONFIGURABLE SUPERADA" severity note;
        report "CP=16: 240 muestras transmitidas -> 192 utiles" severity note;
        report "CP=8: 216 muestras transmitidas -> 192 utiles" severity note;
        report "3 tramas por configuracion: I/Q, TLAST y backpressure OK" severity note;
        report "========================================" severity note;
        stop;
        wait;
    end process;
end architecture;
