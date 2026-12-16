library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use STD.TEXTIO.ALL;
use STD.ENV.ALL;
use work.rom_image_data_pkg.all;

-- Test integrado: ROM -> TX -> CP remover -> FFT -> extractor ->
-- demapper Gray -> nibbles a bytes. Scoreboard contra IMAGE_ROM.
entity tb_rom_fifo_qam_ofdm_ifft_cp_fft_extract_bytes_rx_top is end entity;

architecture TB of tb_rom_fifo_qam_ofdm_ifft_cp_fft_extract_bytes_rx_top is
    constant ROM_HALF : time := 8929 ps;
    constant PROC_HALF : time := 2358 ps;
    signal clk_rom, clk_proc : std_logic := '0';
    signal rst : std_logic := '1';
    signal byte_ready : std_logic := '0';
    signal byte_data : std_logic_vector(7 downto 0);
    signal byte_valid, byte_last : std_logic;
    signal tx_done, cp_rem_done, fft_done, extract_done : std_logic;
    signal qam_done, bytes_done : std_logic;
    signal fifo_overflow, fifo_underflow, error_protocol : std_logic;
    signal extract_valid, extract_ready, extract_pilot : std_logic;
    signal nibble_data : std_logic_vector(3 downto 0);
    signal nibble_valid, nibble_ready, nibble_last : std_logic;
    signal recibidos : integer range 0 to 1024 := 0;
    signal nibbles : integer range 0 to 2048 := 0;
    signal extractos : integer range 0 to 2236 := 0;
    signal pilotos : integer range 0 to 172 := 0;
    signal pausas : integer := 0;
    signal test_done : std_logic := '0';
begin
    clk_rom <= not clk_rom after ROM_HALF;
    clk_proc <= not clk_proc after PROC_HALF;

    DUT : entity work.rom_fifo_qam_ofdm_ifft_cp_fft_extract_bytes_rx_top
        port map (
            clk_rom => clk_rom, clk_proc => clk_proc, rst => rst,
            byte_ready => byte_ready,
            byte_data => byte_data, byte_valid => byte_valid,
            byte_last => byte_last,
            tx_done => tx_done, cp_rem_done => cp_rem_done,
            fft_done => fft_done, extract_done => extract_done,
            qam_done => qam_done, bytes_done => bytes_done,
            fifo_overflow => fifo_overflow, fifo_underflow => fifo_underflow,
            error_protocol => error_protocol,
            extract_valid => extract_valid, extract_ready => extract_ready,
            extract_pilot => extract_pilot,
            nibble_data => nibble_data, nibble_valid => nibble_valid,
            nibble_ready => nibble_ready, nibble_last => nibble_last
        );

    READY_DRIVER : process(clk_proc)
        variable cycle : integer := 0;
    begin
        if rising_edge(clk_proc) then
            if rst = '1' then
                cycle := 0;
                byte_ready <= '0';
            else
                cycle := cycle + 1;
                if (cycle mod 31) < 12 then
                    byte_ready <= '0';
                else
                    byte_ready <= '1';
                end if;
            end if;
        end if;
    end process;

    MONITOR : process
        file csv : text open write_mode is
           "./bytes_rx_vivado.csv";
        variable l : line;
        variable exp_nib : std_logic_vector(3 downto 0);
        variable stalled : boolean := false;
        variable hold_byte : std_logic_vector(7 downto 0);
        variable hold_last : std_logic;
    begin
        write(l, string'("Indice,Byte"));
        writeline(csv, l);
        loop
            wait until rising_edge(clk_proc);
            if rst = '1' then
                recibidos <= 0;
                nibbles <= 0;
                extractos <= 0;
                pilotos <= 0;
                pausas <= 0;
                stalled := false;
            else
                if stalled then
                    assert byte_valid = '1' and byte_data = hold_byte and
                           byte_last = hold_last
                        report "Byte cambio mientras READY=0" severity failure;
                end if;
                stalled := (byte_valid = '1' and byte_ready = '0');
                if stalled then
                    hold_byte := byte_data;
                    hold_last := byte_last;
                    pausas <= pausas + 1;
                end if;

                if extract_valid = '1' and extract_ready = '1' then
                    assert extractos < 2236 report "Demasiadas salidas extractor" severity failure;
                    if extract_pilot = '1' then
                        pilotos <= pilotos + 1;
                    end if;
                    extractos <= extractos + 1;
                end if;

                if nibble_valid = '1' and nibble_ready = '1' then
                    assert nibbles < 2048 report "Demasiados nibbles" severity failure;
                    if (nibbles mod 2) = 0 then
                        exp_nib := IMAGE_ROM(nibbles/2)(7 downto 4);
                    else
                        exp_nib := IMAGE_ROM(nibbles/2)(3 downto 0);
                    end if;
                    assert nibble_data = exp_nib
                        report "Nibble incorrecto en posicion " & integer'image(nibbles)
                        severity failure;
                    if nibbles = 2047 then
                        assert nibble_last = '1' report "Falta LAST de datos utiles" severity failure;
                    else
                        assert nibble_last = '0' report "LAST de nibble prematuro" severity failure;
                    end if;
                    nibbles <= nibbles + 1;
                end if;

                if byte_valid = '1' and byte_ready = '1' then
                    assert recibidos < 1024 report "Demasiados bytes" severity failure;
                    assert byte_data = IMAGE_ROM(recibidos)
                        report "BYTE INCORRECTO indice=" & integer'image(recibidos) &
                               " esperado=" & integer'image(to_integer(unsigned(IMAGE_ROM(recibidos)))) &
                               " recibido=" & integer'image(to_integer(unsigned(byte_data)))
                        severity failure;
                    if recibidos = 1023 then
                        assert byte_last = '1' report "Falta TLAST byte 1024" severity failure;
                    else
                        assert byte_last = '0' report "TLAST byte adelantado" severity failure;
                    end if;
                    write(l, recibidos);
                    write(l, string'(","));
                    write(l, to_integer(unsigned(byte_data)));
                    writeline(csv, l);
                    recibidos <= recibidos + 1;
                end if;
            end if;
        end loop;
    end process;

    STIMULUS : process
    begin
        wait for 200 ns;
        wait until falling_edge(clk_proc);
        rst <= '0';
        wait until qam_done = '1' and bytes_done = '1' and extract_done = '1' for 750 us;
        assert qam_done = '1' and bytes_done = '1' and extract_done = '1'
            report "TIMEOUT demapper + bytes integrados" severity failure;
        wait until falling_edge(clk_proc);
        assert extractos = 2236 and pilotos = 172
            report "Recuento de salida extractor incorrecto" severity failure;
        assert nibbles = 2048 report "Recuento nibbles incorrecto" severity failure;
        assert recibidos = 1024 report "Recuento bytes incorrecto" severity failure;
        assert tx_done = '1' and cp_rem_done = '1' and fft_done = '1'
            report "Bloques anteriores sin terminar" severity failure;
        assert fifo_overflow = '0' and fifo_underflow = '0'
            report "Overflow / Underflow FIFO" severity failure;
        assert error_protocol = '0' report "Error protocolo" severity failure;
        assert pausas > 0 report "No se comprobaron pausas READY" severity failure;
        test_done <= '1';
        report "========================================================" severity note;
        report "TEST TX + RX + DEMAPPER 16QAM + BYTES SUPERADO" severity note;
        report "43 TRAMAS, 172 PILOTOS IGNORADOS, 16 PADDING DESCARTADOS" severity note;
        report "2048 NIBBLES -> 1024 BYTES IDENTICOS A IMAGE_ROM" severity note;
        report "0 BITS ERRONEOS / 8192, BER = 0 (CANAL IDEAL)" severity note;
        report "TLAST, READY Y FIFO SIN ERRORES" severity note;
        report "CSV: bytes_rx_vivado.csv" severity note;
        report "========================================================" severity note;
        stop;
        wait;
    end process;

    WATCHDOG : process
    begin
        wait for 770 us;
        assert test_done = '1' report "TIMEOUT GENERAL RX BYTES" severity failure;
        wait;
    end process;
end architecture;
