library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Verifica CP insertado y eliminado en 3 tramas, con pausas AXI.
entity cp_case_checker is
    generic (
        G_CP_LEN : positive := 16;
        G_FRAMES : positive := 3
    );
    port (
        clk           : in  std_logic;
        rst           : in  std_logic;
        passed        : out std_logic
    );
end entity;

architecture TB of cp_case_checker is
    constant NFFT       : integer := 64;
    constant NSYM       : integer := NFFT + G_CP_LEN;
    constant TOTAL_TX   : integer := G_FRAMES * NSYM;
    constant TOTAL_DATA : integer := G_FRAMES * NFFT;

    signal in_i, in_q           : signed(23 downto 0) := (others => '0');
    signal in_valid, in_last    : std_logic := '0';
    signal in_ready            : std_logic;
    signal cp_i, cp_q          : signed(23 downto 0);
    signal cp_valid, cp_ready  : std_logic;
    signal cp_last             : std_logic;
    signal rx_i, rx_q          : signed(23 downto 0);
    signal rx_valid, rx_last   : std_logic;
    signal rx_ready            : std_logic := '0';
    signal tx_done, rx_done    : std_logic;
    signal err_tx, err_rx      : std_logic;
    signal cp_recibidas        : integer := 0;
    signal datos_recibidos     : integer := 0;
    signal pausas_rx           : integer := 0;
    signal passed_i            : std_logic := '0';
begin
    passed <= passed_i;

    TX_CP : entity work.ofdm_cp_inserter
        generic map (
            G_NUM_FRAMES => G_FRAMES,
            G_CP_LEN => G_CP_LEN
        )
        port map (
            clk => clk, rst => rst,
            in_i => in_i, in_q => in_q, in_valid => in_valid,
            in_ready => in_ready, in_last => in_last,
            out_i => cp_i, out_q => cp_q, out_valid => cp_valid,
            out_ready => cp_ready, out_last => cp_last,
            done => tx_done, error_protocol => err_tx
        );

    RX_CP : entity work.ofdm_cp_remover
        generic map (
            G_NUM_FRAMES => G_FRAMES,
            G_CP_LEN => G_CP_LEN
        )
        port map (
            clk => clk, rst => rst,
            in_i => cp_i, in_q => cp_q, in_valid => cp_valid,
            in_ready => cp_ready, in_last => cp_last,
            out_i => rx_i, out_q => rx_q, out_valid => rx_valid,
            out_ready => rx_ready, out_last => rx_last,
            done => rx_done, error_protocol => err_rx
        );

    -- Se detiene el consumidor 4 de cada 11 ciclos.
    READY_STIM : process(clk)
        variable ciclo : integer := 0;
    begin
        if rising_edge(clk) then
            if rst = '1' then
                ciclo := 0;
                rx_ready <= '0';
            else
                ciclo := ciclo + 1;
                if (ciclo mod 11) < 4 then
                    rx_ready <= '0';
                else
                    rx_ready <= '1';
                end if;
            end if;
        end if;
    end process;

    STIMULUS : process
        variable valor : integer;
    begin
        passed_i <= '0';
        wait until rst = '0';
        for f in 0 to G_FRAMES - 1 loop
            for n in 0 to NFFT - 1 loop
                wait until falling_edge(clk);
                valor := 1000 * f + n;
                in_valid <= '1';
                in_i <= to_signed(valor, 24);
                in_q <= to_signed(-valor, 24);
                if n = NFFT - 1 then
                    in_last <= '1';
                else
                    in_last <= '0';
                end if;
                loop
                    wait until rising_edge(clk);
                    exit when in_ready = '1';
                end loop;
            end loop;
        end loop;
        wait until falling_edge(clk);
        in_valid <= '0';
        in_last <= '0';

        wait until rx_done = '1' for 150 us;
        assert rx_done = '1' report "TIMEOUT EN RX CP=" & integer'image(G_CP_LEN) severity failure;
        wait until falling_edge(clk);
        assert tx_done = '1' report "TX no ha terminado" severity failure;
        assert cp_recibidas = TOTAL_TX report "Numero erroneo de muestras CP" severity failure;
        assert datos_recibidos = TOTAL_DATA report "Numero erroneo de muestras utiles RX" severity failure;
        assert err_tx = '0' and err_rx = '0'
            report "Error de protocolo TLAST TX o RX" severity failure;
        assert pausas_rx > 0 report "No se ha ejercitado backpressure" severity failure;
        report "CASO CP=" & integer'image(G_CP_LEN) &
            " SUPERADO: " & integer'image(TOTAL_TX) &
            " muestras TX, " & integer'image(TOTAL_DATA) &
            " utiles RX; I/Q exactas, TLAST y backpressure OK" severity note;
        passed_i <= '1';
        wait;
    end process;

    MONITOR : process(clk)
        variable f, p, src, valor : integer;
    begin
        if rising_edge(clk) then
            if rst = '1' then
                cp_recibidas <= 0;
                datos_recibidos <= 0;
                pausas_rx <= 0;
            else
                if rx_valid = '1' and rx_ready = '0' then
                    pausas_rx <= pausas_rx + 1;
                end if;

                -- Comprobacion exacta de las muestras insertadas en CP.
                if cp_valid = '1' and cp_ready = '1' then
                    assert cp_recibidas < TOTAL_TX report "Muestras TX sobrantes" severity failure;
                    f := cp_recibidas / NSYM;
                    p := cp_recibidas mod NSYM;
                    if p < G_CP_LEN then
                        src := NFFT - G_CP_LEN + p;
                    else
                        src := p - G_CP_LEN;
                    end if;
                    valor := 1000 * f + src;
                    assert cp_i = to_signed(valor, 24) and cp_q = to_signed(-valor, 24)
                        report "Muestra I/Q del CP incorrecta para CP=" & integer'image(G_CP_LEN) severity failure;
                    if p = NSYM - 1 then
                        assert cp_last = '1' report "TLAST de CP ausente" severity failure;
                    else
                        assert cp_last = '0' report "TLAST de CP adelantado" severity failure;
                    end if;
                    cp_recibidas <= cp_recibidas + 1;
                end if;

                -- Comprobacion de las 64 muestras utiles recuperadas.
                if rx_valid = '1' and rx_ready = '1' then
                    assert datos_recibidos < TOTAL_DATA report "Muestras RX sobrantes" severity failure;
                    f := datos_recibidos / NFFT;
                    p := datos_recibidos mod NFFT;
                    valor := 1000 * f + p;
                    assert rx_i = to_signed(valor, 24) and rx_q = to_signed(-valor, 24)
                        report "Muestra recuperada incorrecta para CP=" & integer'image(G_CP_LEN) severity failure;
                    if p = NFFT - 1 then
                        assert rx_last = '1' report "TLAST RX ausente" severity failure;
                    else
                        assert rx_last = '0' report "TLAST RX adelantado" severity failure;
                    end if;
                    datos_recibidos <= datos_recibidos + 1;
                end if;
            end if;
        end if;
    end process;
end architecture;
