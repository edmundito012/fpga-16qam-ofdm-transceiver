library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;

-- New vendor-independent TX CP -> RX CP integration check.
entity tb_cp_roundtrip is end entity;
architecture test of tb_cp_roundtrip is
    constant FRAMES : positive := 2;
    constant TOTAL : positive := FRAMES * 64;
    signal clk : std_logic := '0';
    signal rst : std_logic := '1';
    signal si, sq, mi, mq, oi, oq : signed(23 downto 0) := (others => '0');
    signal sv, sl, sr, mv, ml, mr, ov, ol, ore : std_logic := '0';
    signal tx_done, rx_done, tx_error, rx_error : std_logic;
    signal received : natural := 0;
    signal stalls : natural := 0;
    signal cp_received : natural := 0;
begin
    clk <= not clk after 5 ns;
    tx : entity work.ofdm_cp_inserter
        generic map (G_NUM_FRAMES => FRAMES)
        port map (clk, rst, si, sq, sv, sr, sl, mi, mq, mv, mr, ml, tx_done, tx_error);
    rx : entity work.ofdm_cp_remover
        generic map (G_NUM_FRAMES => FRAMES)
        port map (clk, rst, mi, mq, mv, mr, ml, oi, oq, ov, ore, ol, rx_done, rx_error);

    stimulus : process
    begin
        wait for 30 ns;
        wait until falling_edge(clk);
        rst <= '0';
        for n in 0 to TOTAL - 1 loop
            si <= to_signed(n * 7 - 300, 24);
            sq <= to_signed(400 - n * 9, 24);
            sv <= '1';
            if n mod 64 = 63 then sl <= '1'; else sl <= '0'; end if;
            loop
                wait until rising_edge(clk);
                exit when sr = '1';
            end loop;
            wait until falling_edge(clk);
        end loop;
        sv <= '0';
        sl <= '0';
        wait until rx_done = '1' for 100 us;
        wait until falling_edge(clk);
        assert tx_done = '1' and rx_done = '1' severity failure;
        assert tx_error = '0' and rx_error = '0' severity failure;
        assert received = TOTAL and cp_received = FRAMES * 80 severity failure;
        assert stalls > 0 report "No backpressure observed" severity failure;
        report "SUPERADO: CP roundtrip, 128 recovered samples, 160 CP samples" severity note;
        stop;
        wait;
    end process;

    ready_driver : process(clk)
        variable cycle : natural := 0;
    begin
        if rising_edge(clk) then
            if rst = '1' then
                cycle := 0;
                ore <= '0';
            else
                cycle := cycle + 1;
                if cycle mod 11 < 4 then ore <= '0'; else ore <= '1'; end if;
            end if;
        end if;
    end process;

    monitor : process(clk)
        variable held : boolean := false;
        variable held_i, held_q : signed(23 downto 0);
        variable held_last : std_logic;
    begin
        if rising_edge(clk) then
            if rst = '0' then
                if held then
                    assert ov = '1' and oi = held_i and oq = held_q and ol = held_last
                        report "Output changed while stalled" severity failure;
                end if;
                held := ov = '1' and ore = '0';
                if held then
                    held_i := oi; held_q := oq; held_last := ol;
                    stalls <= stalls + 1;
                end if;
                if mv = '1' and mr = '1' then
                    cp_received <= cp_received + 1;
                end if;
                if ov = '1' and ore = '1' then
                    assert received < TOTAL severity failure;
                    assert oi = to_signed(received * 7 - 300, 24) severity failure;
                    assert oq = to_signed(400 - received * 9, 24) severity failure;
                    assert (ol = '1') = (received mod 64 = 63) severity failure;
                    received <= received + 1;
                end if;
            end if;
        end if;
    end process;

    watchdog : process
    begin
        wait for 200 us;
        assert false report "CP roundtrip timeout" severity failure;
        wait;
    end process;
end architecture;
