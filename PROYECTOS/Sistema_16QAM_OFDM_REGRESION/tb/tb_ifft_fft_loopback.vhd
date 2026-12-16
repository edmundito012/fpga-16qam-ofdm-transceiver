
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;

entity tb_ifft_fft_loopback is
end entity;

architecture sim of tb_ifft_fft_loopback is

    signal clk : std_logic := '0';
    signal rst : std_logic := '1';

    signal bin_i : signed(3 downto 0) := (others => '0');
    signal bin_q : signed(3 downto 0) := (others => '0');
    signal bin_index : unsigned(5 downto 0) := (others => '0');
    signal bin_valid : std_logic := '0';
    signal bin_ready : std_logic;

    signal td_i, td_q : signed(23 downto 0);
    signal td_valid, td_ready, td_last : std_logic;

    signal rx_i, rx_q : signed(23 downto 0);
    signal rx_valid, rx_last : std_logic;
    signal rx_ready : std_logic := '1';

    signal fft_done : std_logic;
    signal error_ifft, error_fft : std_logic;

begin

    -- Reloj aproximado de 212 MHz
    clk <= not clk after 2358 ps;

    TX_IFFT : entity work.ofdm_ifft64_wrapper
        port map (
            clk => clk,
            rst => rst,
            bin_i => bin_i,
            bin_q => bin_q,
            bin_index => bin_index,
            bin_valid => bin_valid,
            bin_ready => bin_ready,
            sample_i => td_i,
            sample_q => td_q,
            sample_valid => td_valid,
            sample_ready => td_ready,
            sample_last => td_last,
            error_protocol => error_ifft
        );

    RX_FFT : entity work.ofdm_fft64_rx_wrapper
        generic map (
            G_NUM_FRAMES => 1
        )
        port map (
            clk => clk,
            rst => rst,
            in_i => td_i,
            in_q => td_q,
            in_valid => td_valid,
            in_ready => td_ready,
            in_last => td_last,
            out_i => rx_i,
            out_q => rx_q,
            out_valid => rx_valid,
            out_ready => rx_ready,
            out_last => rx_last,
            done => fft_done,
            error_protocol => error_fft
        );

    STIMULUS : process
    begin
        rst <= '1';
        bin_valid <= '0';

        for n in 1 to 12 loop
            wait until rising_edge(clk);
        end loop;

        rst <= '0';

        for k in 0 to 63 loop
            wait until falling_edge(clk);

            bin_index <= to_unsigned(k, 6);
            bin_q <= to_signed(0, 4);

            if k = 12 then
                bin_i <= to_signed(1, 4);
            elsif k = 25 then
                bin_i <= to_signed(-1, 4);
            elsif k = 40 then
                bin_i <= to_signed(2, 4);
            else
                bin_i <= to_signed(0, 4);
            end if;

            bin_valid <= '1';

            loop
                wait until rising_edge(clk);
                exit when bin_ready = '1';
            end loop;

            bin_valid <= '0';
        end loop;

        wait;
    end process;

    CHECK_OUTPUT : process
        variable n : integer := 0;
        variable expected_i : integer;
        variable err_i, err_q : integer;
        variable max_error_i : integer := 0;
        variable max_error_q : integer := 0;
    begin
        loop
            wait until rising_edge(clk);

            if rst = '0' and
               rx_valid = '1' and
               rx_ready = '1' then

                assert n < 64
                    report "Demasiadas muestras FFT"
                    severity failure;

                expected_i := 0;

                if n = 12 then
                    expected_i := 64;
                elsif n = 25 then
                    expected_i := -64;
                elsif n = 40 then
                    expected_i := 128;
                end if;

                err_i := abs(to_integer(rx_i) - expected_i);
                err_q := abs(to_integer(rx_q));

                if err_i > max_error_i then
                    max_error_i := err_i;
                end if;

                if err_q > max_error_q then
                    max_error_q := err_q;
                end if;

                report "k=" & integer'image(n) &
                       " I_RX=" & integer'image(to_integer(rx_i)) &
                       " I_REF=" & integer'image(expected_i) &
                       " Q_RX=" & integer'image(to_integer(rx_q));

                if n = 63 then
                    assert rx_last = '1'
                        report "Falta TLAST en posicion 63"
                        severity failure;
                else
                    assert rx_last = '0'
                        report "TLAST adelantado"
                        severity failure;
                end if;

                n := n + 1;

                if n = 64 then
                    wait until rising_edge(clk);

                    assert error_ifft = '0'
                        report "Error protocolo IFFT"
                        severity failure;

                    assert error_fft = '0'
                        report "Error protocolo FFT"
                        severity failure;

                    report "T5 COMPLETADA: 64 muestras";
                    report "ERROR MAXIMO I = " &
                           integer'image(max_error_i);
                    report "ERROR MAXIMO Q = " &
                           integer'image(max_error_q);

                    stop;
                end if;
            end if;
        end loop;
    end process;

    WATCHDOG : process
    begin
        wait for 2 ms;
        assert false
            report "TIMEOUT T5: no se completaron 64 salidas"
            severity failure;
        wait;
    end process;

end architecture;
