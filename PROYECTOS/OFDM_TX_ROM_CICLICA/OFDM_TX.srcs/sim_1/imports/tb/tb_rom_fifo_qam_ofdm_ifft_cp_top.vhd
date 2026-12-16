library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use STD.TEXTIO.ALL;
use STD.ENV.ALL;

entity tb_rom_fifo_qam_ofdm_ifft_cp_top is
end entity;

architecture TB of tb_rom_fifo_qam_ofdm_ifft_cp_top is
    constant ROM_HALF      : time := 8929 ps;
    constant PROC_HALF     : time := 2358 ps;
    constant NUM_TRAMAS    : integer := 43;
    constant TOTAL_SALIDAS : integer := NUM_TRAMAS * 80;
    type prefix_t is array (0 to 15) of signed(23 downto 0);

    signal clk_rom, clk_proc : std_logic := '0';
    signal rst              : std_logic := '1';
    signal sample_ready     : std_logic := '0';
    signal sample_i         : signed(23 downto 0);
    signal sample_q         : signed(23 downto 0);
    signal sample_valid     : std_logic;
    signal sample_last      : std_logic;
    signal tx_done          : std_logic;
    signal fifo_overflow    : std_logic;
    signal fifo_underflow   : std_logic;
    signal error_protocol   : std_logic;
    signal recibidos        : integer range 0 to TOTAL_SALIDAS := 0;
    signal tramas           : integer range 0 to NUM_TRAMAS := 0;
    signal test_done        : std_logic := '0';
begin
    clk_rom  <= not clk_rom after ROM_HALF;
    clk_proc <= not clk_proc after PROC_HALF;

    DUT : entity work.rom_fifo_qam_ofdm_ifft_cp_top
        port map (
            clk_rom => clk_rom, clk_proc => clk_proc, rst => rst,
            sample_ready => sample_ready,
            sample_i => sample_i, sample_q => sample_q,
            sample_valid => sample_valid, sample_last => sample_last,
            tx_done => tx_done,
            fifo_overflow => fifo_overflow,
            fifo_underflow => fifo_underflow,
            error_protocol => error_protocol
        );

    -- La salida recibe pausas periodicas, por lo que se verifica READY/VALID.
    READY_STIM : process (clk_proc)
        variable ciclo : integer := 0;
    begin
        if rising_edge(clk_proc) then
            if rst = '1' then
                ciclo := 0;
                sample_ready <= '0';
            else
                ciclo := ciclo + 1;
                if (ciclo mod 13) < 3 then
                    sample_ready <= '0';
                else
                    sample_ready <= '1';
                end if;
            end if;
        end if;
    end process;

    STIMULUS : process
    begin
        wait for 200 ns;
        wait until falling_edge(clk_proc);
        rst <= '0';

        wait until tx_done = '1' for 500 us;
        assert tx_done = '1' report "TIMEOUT: CP no finalizo" severity failure;
        wait until falling_edge(clk_proc);
        assert recibidos = TOTAL_SALIDAS
            report "ERROR: faltan muestras OFDM+CP" severity failure;
        assert tramas = NUM_TRAMAS
            report "ERROR: numero de tramas incorrecto" severity failure;
        assert fifo_overflow = '0' report "ERROR: overflow FIFO" severity failure;
        assert fifo_underflow = '0' report "ERROR: underflow FIFO" severity failure;
        assert error_protocol = '0' report "ERROR: protocolo IFFT/CP" severity failure;
        test_done <= '1';
        report "==============================================" severity note;
        report "TEST ROM FIFO QAM OFDM IFFT + CP SUPERADO" severity note;
        report "43 TRAMAS DE 80 MUESTRAS CORRECTAS" severity note;
        report "3440 MUESTRAS RECIBIDAS Y EXPORTADAS A CSV" severity note;
        report "CP=16 VERIFICADO EXACTAMENTE EN I Y Q" severity note;
        report "0 ERRORES DE PROTOCOLO" severity note;
        report "==============================================" severity note;
        stop;
        wait;
    end process;

    MONITOR_AND_CSV : process
        file archivo_csv : text open write_mode is
            "../../../../muestras_ofdm_cp_vivado.csv";
        variable linea : line;
        variable cp_i, cp_q : prefix_t;
        variable pos : integer;
    begin
        write(linea, string'("I,Q"));
        writeline(archivo_csv, linea);
        loop
            wait until rising_edge(clk_proc);
            if rst = '1' then
                recibidos <= 0;
                tramas <= 0;
            elsif sample_valid = '1' and sample_ready = '1' then
                assert recibidos < TOTAL_SALIDAS
                    report "ERROR: muestras OFDM+CP sobrantes" severity failure;
                pos := recibidos mod 80;

                -- Los 16 primeros elementos de cada trama son su prefijo.
                if pos < 16 then
                    cp_i(pos) := sample_i;
                    cp_q(pos) := sample_q;
                end if;

                -- Los 16 ultimos datos utiles deben ser identicos al CP.
                -- Posiciones de salida: 64..79 frente a 0..15.
                if pos >= 64 then
                    assert sample_i = cp_i(pos - 64)
                        report "ERROR: prefijo ciclico I no coincide en muestra " &
                               integer'image(recibidos) severity failure;
                    assert sample_q = cp_q(pos - 64)
                        report "ERROR: prefijo ciclico Q no coincide en muestra " &
                               integer'image(recibidos) severity failure;
                end if;

                if pos = 79 then
                    assert sample_last = '1'
                        report "ERROR: falta TLAST al final de trama CP" severity failure;
                    tramas <= tramas + 1;
                else
                    assert sample_last = '0'
                        report "ERROR: TLAST adelantado en CP" severity failure;
                end if;

                write(linea, to_integer(sample_i));
                write(linea, string'(","));
                write(linea, to_integer(sample_q));
                writeline(archivo_csv, linea);
                recibidos <= recibidos + 1;
            end if;
        end loop;
    end process;

    WATCHDOG : process
    begin
        wait for 600 us;
        assert test_done = '1' report "TIMEOUT GENERAL DEL TEST CP" severity failure;
        wait;
    end process;
end architecture TB;
