library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use STD.ENV.ALL;

-- Prueba aislada conjunta: demapper Gray + bytes.
-- 2 tramas: 8 pilotos, 96 datos. 80 datos validos -> 40 bytes,
-- y 16 simbolos de padding descartados. Valida 16 combinaciones Gray.
entity tb_qam16_demapper_bytes is end entity;

architecture TB of tb_qam16_demapper_bytes is
    constant HALF : time := 2358 ps;
    constant NUM_USEFUL : integer := 80;
    constant NUM_BYTES  : integer := NUM_USEFUL/2;
    signal clk : std_logic := '0';
    signal rst : std_logic := '1';
    signal in_i, in_q : signed(23 downto 0) := (others => '0');
    signal in_valid : std_logic := '0';
    signal in_ready : std_logic;
    signal in_last, in_is_pilot : std_logic := '0';
    signal nibble : std_logic_vector(3 downto 0);
    signal nib_v, nib_r, nib_l : std_logic;
    signal b : std_logic_vector(7 downto 0);
    signal b_v, b_r, b_l : std_logic;
    signal demap_done, bytes_done, err_demap, err_bytes : std_logic;
    signal entries, nibbles_seen, bytes_seen : integer := 0;
    signal stalls : integer := 0;
    signal test_done : std_logic := '0';

    function expected_nibble(k : integer) return integer is
    begin
        return (k*7 + 3) mod 16;
    end function;

    function level_from_gray(k : integer) return integer is
    begin
        case k is
            when 0 => return -3; -- 00
            when 1 => return -1; -- 01
            when 2 => return 3;  -- 10
            when others => return 1; -- 11
        end case;
    end function;
begin
    clk <= not clk after HALF;

    DUT_DEMAP : entity work.qam16_demapper
        generic map (G_NUM_FRAMES => 2, G_NUM_USEFUL_QAM => NUM_USEFUL)
        port map (
            clk => clk, rst => rst,
            in_i => in_i, in_q => in_q,
            in_valid => in_valid, in_ready => in_ready,
            in_last => in_last, in_is_pilot => in_is_pilot,
            nibble_out => nibble, nibble_valid => nib_v,
            nibble_ready => nib_r, nibble_last => nib_l,
            done => demap_done, error_protocol => err_demap
        );

    DUT_BYTES : entity work.nibbles_to_bytes
        generic map (G_NUM_BYTES => NUM_BYTES)
        port map (
            clk => clk, rst => rst,
            in_nibble => nibble, in_valid => nib_v,
            in_ready => nib_r, in_last => nib_l,
            out_byte => b, out_valid => b_v,
            out_ready => b_r, out_last => b_l,
            done => bytes_done, error_protocol => err_bytes
        );

    OUTPUT_READY : process(clk)
        variable count : integer := 0;
    begin
        if rising_edge(clk) then
            if rst = '1' then
                count := 0;
                b_r <= '0';
            else
                count := count + 1;
                if (count mod 23) < 10 then
                    b_r <= '0';
                else
                    b_r <= '1';
                end if;
            end if;
        end if;
    end process;

    MONITOR : process(clk)
        variable expected_b : integer;
    begin
        if rising_edge(clk) then
            if rst = '1' then
                entries <= 0;
                nibbles_seen <= 0;
                bytes_seen <= 0;
                stalls <= 0;
            else
                if in_valid = '1' and in_ready = '1' then
                    entries <= entries + 1;
                end if;
                if nib_v = '1' and nib_r = '1' then
                    assert nibbles_seen < NUM_USEFUL
                        report "Demasiados nibbles" severity failure;
                    assert unsigned(nibble) = to_unsigned(expected_nibble(nibbles_seen), 4)
                        report "Nibble incorrecto en indice " & integer'image(nibbles_seen)
                        severity failure;
                    if nibbles_seen = NUM_USEFUL - 1 then
                        assert nib_l = '1' report "Falta LAST en ultimo nibble" severity failure;
                    else
                        assert nib_l = '0' report "LAST prematuro en nibble" severity failure;
                    end if;
                    nibbles_seen <= nibbles_seen + 1;
                end if;
                if b_v = '1' and b_r = '0' then
                    stalls <= stalls + 1;
                end if;
                if b_v = '1' and b_r = '1' then
                    assert bytes_seen < NUM_BYTES
                        report "Demasiados bytes" severity failure;
                    expected_b := 16*expected_nibble(2*bytes_seen) +
                                  expected_nibble(2*bytes_seen + 1);
                    assert unsigned(b) = to_unsigned(expected_b, 8)
                        report "Byte incorrecto en indice " & integer'image(bytes_seen)
                        severity failure;
                    if bytes_seen = NUM_BYTES - 1 then
                        assert b_l = '1' report "Falta LAST en ultimo byte" severity failure;
                    else
                        assert b_l = '0' report "LAST prematuro en byte" severity failure;
                    end if;
                    bytes_seen <= bytes_seen + 1;
                end if;
            end if;
        end if;
    end process;

    STIMULUS : process
        procedure send_sample(
            constant ii : in integer;
            constant qq : in integer;
            constant is_pilot : in std_logic;
            constant is_last : in std_logic
        ) is
        begin
            wait until falling_edge(clk);
            in_i <= to_signed(ii, 24);
            in_q <= to_signed(qq, 24);
            in_is_pilot <= is_pilot;
            in_last <= is_last;
            in_valid <= '1';
            loop
                wait until rising_edge(clk);
                exit when in_ready = '1';
            end loop;
            wait until falling_edge(clk);
            in_valid <= '0';
            in_last <= '0';
            in_is_pilot <= '0';
        end procedure;
        variable idx : integer;
        variable n : integer;
        variable jitter : integer;
        variable vi, vq : integer;
        variable last_symbol : std_logic;
    begin
        wait for 100 ns;
        wait until falling_edge(clk);
        rst <= '0';

        for frame in 0 to 1 loop
            for p in 0 to 3 loop
                send_sample(64, 64, '1', '0');
            end loop;
            for k in 0 to 47 loop
                idx := frame*48 + k;
                if idx < NUM_USEFUL then
                    n := expected_nibble(idx);
                    jitter := ((idx mod 5)-2)*3;
                    vi := 64*level_from_gray(n/4) + jitter;
                    vq := 64*level_from_gray(n mod 4) - jitter;
                else
                    vi := 0; -- simbolos de padding
                    vq := 0;
                end if;
                last_symbol := '0';
                if k = 47 then
                    last_symbol := '1';
                end if;
                send_sample(vi, vq, '0', last_symbol);
            end loop;
        end loop;

        -- Pueden haberse completado ambos bloques antes de acabar de enviar
        -- los 16 simbolos de padding. Evitar esperar un evento ya ocurrido.
        if not (demap_done = '1' and bytes_done = '1') then
            wait until demap_done = '1' and bytes_done = '1' for 100 us;
        end if;
        assert demap_done = '1' and bytes_done = '1'
            report "TIMEOUT demapper / bytes" severity failure;
        wait until falling_edge(clk);
        assert entries = 104 report "Entradas != 104" severity failure;
        assert nibbles_seen = NUM_USEFUL report "Nibbles != 80" severity failure;
        assert bytes_seen = NUM_BYTES report "Bytes != 40" severity failure;
        assert stalls > 0 report "No se han probado pausas READY" severity failure;
        assert err_demap = '0' and err_bytes = '0'
            report "Error de protocolo" severity failure;
        test_done <= '1';
        report "================================================" severity note;
        report "TEST DEMAPPER + BYTES AISLADO SUPERADO" severity note;
        report "2 TRAMAS, 104 ENTRADAS, 80 NIBBLES, 40 BYTES" severity note;
        report "8 PILOTOS Y 16 SIMBOLOS DE PADDING DESCARTADOS" severity note;
        report "GRAY 16-QAM, TLAST Y BACKPRESSURE OK" severity note;
        report "0 ERRORES" severity note;
        report "================================================" severity note;
        stop;
        wait;
    end process;

    WATCHDOG : process
    begin
        wait for 110 us;
        assert test_done = '1' report "TIMEOUT general aislado" severity failure;
        wait;
    end process;
end architecture;
