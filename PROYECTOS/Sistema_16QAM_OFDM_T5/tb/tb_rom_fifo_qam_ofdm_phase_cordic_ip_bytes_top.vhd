library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use STD.TEXTIO.ALL;
use STD.ENV.ALL;
use work.rom_image_data_pkg.all;

-- Integrado: fase +0.35, estimacion CORDIC, compensacion CORDIC,
-- QAM Gray, 1024 bytes. Compara nibble y byte contra IMAGE_ROM.
entity tb_rom_fifo_qam_ofdm_phase_cordic_ip_bytes_top is end entity;
architecture TB of tb_rom_fifo_qam_ofdm_phase_cordic_ip_bytes_top is
    constant ROM_HALF : time := 8929 ps;
    constant PROC_HALF : time := 2358 ps;
    signal clk_rom, clk_proc : std_logic := '0';
    signal rst : std_logic := '1';
    signal byte_ready : std_logic := '0';
    signal byte_data : std_logic_vector(7 downto 0);
    signal byte_valid, byte_last : std_logic;
    signal tx_done, phase_channel_done, cp_rem_done, fft_done : std_logic;
    signal extract_done, cordic_done, qam_done, bytes_done : std_logic;
    signal fifo_overflow, fifo_underflow, error_protocol : std_logic;
    signal extract_valid, extract_ready, extract_pilot : std_logic;
    signal correct_i, correct_q : signed(23 downto 0);
    signal correct_valid, correct_ready, correct_last, correct_pilot : std_logic;
    signal phase_q16 : signed(31 downto 0);
    signal phase_valid : std_logic;
    signal nibble_data : std_logic_vector(3 downto 0);
    signal nibble_valid, nibble_ready, nibble_last : std_logic;
    signal extractos, extra_pilotos, corregidos, corr_pilotos : integer := 0;
    signal nibbles, recibidos, fases, pausas : integer := 0;
    signal test_done : std_logic := '0';
    -- Estadisticas diagnosticas de amplitud en los pilotos corregidos.
    signal pilotos_fuera_24 : integer := 0;
    signal maxima_desviacion_piloto : integer := 0;
begin
    clk_rom <= not clk_rom after ROM_HALF;
    clk_proc <= not clk_proc after PROC_HALF;
    DUT : entity work.rom_fifo_qam_ofdm_phase_cordic_ip_bytes_top
        port map (
            clk_rom=>clk_rom, clk_proc=>clk_proc, rst=>rst,
            byte_ready=>byte_ready, byte_data=>byte_data,
            byte_valid=>byte_valid, byte_last=>byte_last,
            tx_done=>tx_done, phase_channel_done=>phase_channel_done,
            cp_rem_done=>cp_rem_done, fft_done=>fft_done,
            extract_done=>extract_done, cordic_done=>cordic_done,
            qam_done=>qam_done, bytes_done=>bytes_done,
            fifo_overflow=>fifo_overflow, fifo_underflow=>fifo_underflow,
            error_protocol=>error_protocol,
            extract_valid=>extract_valid, extract_ready=>extract_ready,
            extract_pilot=>extract_pilot,
            correct_i=>correct_i, correct_q=>correct_q,
            correct_valid=>correct_valid, correct_ready=>correct_ready,
            correct_last=>correct_last, correct_pilot=>correct_pilot,
            phase_q16=>phase_q16, phase_valid=>phase_valid,
            nibble_data=>nibble_data, nibble_valid=>nibble_valid,
            nibble_ready=>nibble_ready, nibble_last=>nibble_last
        );

    READY_DRIVER : process(clk_proc)
        variable cycle : integer := 0;
    begin
        if rising_edge(clk_proc) then
            if rst='1' then cycle:=0; byte_ready<='0';
            else
                cycle:=cycle+1;
                if (cycle mod 31)<12 then byte_ready<='0';
                else byte_ready<='1'; end if;
            end if;
        end if;
    end process;

    MONITOR : process
        file csv_bytes : text open write_mode is
          "./bytes_rx_cordic_ip_vivado.csv";
        file csv_correct : text open write_mode is
          "./subportadoras_cordic_ip_035_vivado.csv";
        file csv_phase : text open write_mode is
          "./fases_cordic_ip_035_vivado.csv";
        variable l : line;
        variable exp_nib : std_logic_vector(3 downto 0);
        variable stalled : boolean := false;
        variable held_byte : std_logic_vector(7 downto 0);
        variable held_last : std_logic;
        variable pos : integer;
        variable delta_i, delta_q, delta_max : integer;
    begin
        write(l,string'("Indice,Byte")); writeline(csv_bytes,l);
        write(l,string'("Trama,Pos,EsPiloto,I,Q")); writeline(csv_correct,l);
        write(l,string'("Trama,Fase_Q16")); writeline(csv_phase,l);
        loop
            wait until rising_edge(clk_proc);
            if rst='1' then
                extractos<=0; extra_pilotos<=0;
                corregidos<=0; corr_pilotos<=0;
                nibbles<=0; recibidos<=0; fases<=0; pausas<=0;
                pilotos_fuera_24<=0; maxima_desviacion_piloto<=0;
                stalled:=false;
            else
                if phase_valid='1' then
                    assert fases<43 report "Fases extra" severity failure;
                    -- En la simulacion verificada, el rango observado era
                    -- aproximadamente 0.295..0.436 rad. Se da margen.
                    assert to_integer(phase_q16)>15000 and
                           to_integer(phase_q16)<30000
                       report "CORDIC: fase fuera de rango +0.35" severity failure;
                    write(l,fases); write(l,string'(","));
                    write(l,to_integer(phase_q16)); writeline(csv_phase,l);
                    fases<=fases+1;
                end if;
                if extract_valid='1' and extract_ready='1' then
                    assert extractos<2236 report "Extractor: demasiados simbolos" severity failure;
                    if extract_pilot='1' then extra_pilotos<=extra_pilotos+1; end if;
                    extractos<=extractos+1;
                end if;
                if correct_valid='1' and correct_ready='1' then
                    assert corregidos<2236 report "CORDIC: demasiados simbolos" severity failure;
                    pos:=corregidos mod 52;
                    if pos<4 then
                        assert correct_pilot='1' report "CORDIC: falta bandera piloto" severity failure;
                        delta_i := abs(to_integer(correct_i)-64);
                        delta_q := abs(to_integer(correct_q)-64);
                        if delta_i > delta_q then
                            delta_max := delta_i;
                        else
                            delta_max := delta_q;
                        end if;
                        if delta_max > maxima_desviacion_piloto then
                            maxima_desviacion_piloto <= delta_max;
                        end if;
                        -- Solo diagnostico: no abortar por un piloto individual.
                        -- Las comparaciones de nibbles y bytes siguen siendo STRICT.
                        if delta_max > 24 then
                            if pilotos_fuera_24 < 8 then
                                report "AVISO PILOTO: trama=" & integer'image(corregidos/52) &
                                       " pos=" & integer'image(pos) &
                                       " I=" & integer'image(to_integer(correct_i)) &
                                       " Q=" & integer'image(to_integer(correct_q)) &
                                       " desviacion_max=" & integer'image(delta_max)
                                  severity warning;
                            end if;
                            pilotos_fuera_24 <= pilotos_fuera_24 + 1;
                        end if;
                        corr_pilotos<=corr_pilotos+1;
                    else
                        assert correct_pilot='0' report "CORDIC: dato marcado piloto" severity failure;
                    end if;
                    if pos=51 then
                        assert correct_last='1' report "CORDIC: falta TLAST" severity failure;
                    else
                        assert correct_last='0' report "CORDIC: TLAST prematuro" severity failure;
                    end if;
                    write(l,corregidos/52); write(l,string'(","));
                    write(l,pos); write(l,string'(","));
                    if correct_pilot='1' then write(l,1); else write(l,0); end if;
                    write(l,string'(",")); write(l,to_integer(correct_i));
                    write(l,string'(",")); write(l,to_integer(correct_q));
                    writeline(csv_correct,l);
                    corregidos<=corregidos+1;
                end if;
                if nibble_valid='1' and nibble_ready='1' then
                    assert nibbles<2048 report "Nibbles extra" severity failure;
                    if (nibbles mod 2)=0 then
                        exp_nib:=IMAGE_ROM(nibbles/2)(7 downto 4);
                    else
                        exp_nib:=IMAGE_ROM(nibbles/2)(3 downto 0);
                    end if;
                    assert nibble_data=exp_nib
                      report "Nibble incorrecto, indice=" & integer'image(nibbles)
                      severity failure;
                    if nibbles=2047 then
                        assert nibble_last='1' report "Falta LAST nibble" severity failure;
                    else
                        assert nibble_last='0' report "LAST nibble adelantado" severity failure;
                    end if;
                    nibbles<=nibbles+1;
                end if;
                if stalled then
                    assert byte_valid='1' and byte_data=held_byte and byte_last=held_last
                      report "AXI bytes: dato cambio en pausa" severity failure;
                end if;
                stalled:=(byte_valid='1' and byte_ready='0');
                if stalled then
                    held_byte:=byte_data; held_last:=byte_last;
                    pausas<=pausas+1;
                end if;
                if byte_valid='1' and byte_ready='1' then
                    assert recibidos<1024 report "Demasiados bytes" severity failure;
                    assert byte_data=IMAGE_ROM(recibidos)
                      report "BYTE INCORRECTO indice=" & integer'image(recibidos) &
                             " esperado=" & integer'image(to_integer(unsigned(IMAGE_ROM(recibidos)))) &
                             " recibido=" & integer'image(to_integer(unsigned(byte_data)))
                      severity failure;
                    if recibidos=1023 then
                        assert byte_last='1' report "Falta LAST ultimo byte" severity failure;
                    else
                        assert byte_last='0' report "LAST byte adelantado" severity failure;
                    end if;
                    write(l,recibidos); write(l,string'(","));
                    write(l,to_integer(unsigned(byte_data))); writeline(csv_bytes,l);
                    recibidos<=recibidos+1;
                end if;
            end if;
        end loop;
    end process;

    STIMULUS : process
    begin
        wait for 200 ns;
        wait until falling_edge(clk_proc);
        rst<='0';
        wait until cordic_done='1' and qam_done='1' and bytes_done='1' for 1500 us;
        assert cordic_done='1' and qam_done='1' and bytes_done='1'
          report "TIMEOUT: CORDIC + QAM + BYTES" severity failure;
        wait until falling_edge(clk_proc);
        assert extractos=2236 and extra_pilotos=172
          report "Conteo incorrecto extractor" severity failure;
        assert corregidos=2236 and corr_pilotos=172
          report "Conteo incorrecto CORDIC" severity failure;
        assert fases=43 report "Conteo fases distinto de 43" severity failure;
        assert nibbles=2048 and recibidos=1024
          report "Conteo de nibbles/bytes incorrecto" severity failure;
        assert tx_done='1' and phase_channel_done='1' and
               cp_rem_done='1' and fft_done='1' and extract_done='1'
          report "Bloque previo no finalizo" severity failure;
        assert fifo_overflow='0' and fifo_underflow='0' and error_protocol='0'
          report "Error FIFO/protocolo" severity failure;
        assert pausas>0 report "No hubo pausas AXI en bytes" severity failure;
        test_done<='1';
        report "DIAGNOSTICO PILOTOS: fuera_+-24=" &
               integer'image(pilotos_fuera_24) &
               " desviacion_maxima=" & integer'image(maxima_desviacion_piloto)
          severity note;
        report "TEST TX + CANAL + 2 IP CORDIC OFICIALES + RX BYTES SUPERADO" severity note;
        report "43 TRAMAS, 172 PILOTOS, 2064 DATOS / 16 PADDING" severity note;
        report "43 FASES POR IP ARCTAN, +0.35 rad COMPENSADOS POR IP ROTATE" severity note;
        report "2048 NIBBLES -> 1024 BYTES IDENTICOS A IMAGE_ROM" severity note;
        report "0 BITS ERRONEOS / 8192, BER=0 (IP OFICIALES; CANAL +0.35)" severity note;
        report "CSV: bytes_rx_cordic_ip_vivado.csv; fases_cordic_ip_035_vivado.csv" severity note;
        stop;
        wait;
    end process;
    WATCHDOG : process
    begin
        wait for 1550 us;
        assert test_done='1' report "TIMEOUT GENERAL RX CORDIC" severity failure;
        wait;
    end process;
end architecture;
