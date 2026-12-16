library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use STD.TEXTIO.ALL;
use STD.ENV.ALL;

-- 43 tramas reales desde ROM, con canal +0.35 rad.
-- Comprueba CP, TLAST, contadores y AXI; exporta muestras y pilotos.
-- No exige BER=0: todavia NO hay compensacion CORDIC.
entity tb_rom_fifo_qam_ofdm_phase_fft_extract_top is end entity;
architecture TB of tb_rom_fifo_qam_ofdm_phase_fft_extract_top is
    constant ROM_HALF : time := 8929 ps;
    constant PROC_HALF : time := 2358 ps;
    type vals16_t is array(0 to 15) of signed(23 downto 0);
    type bins4_t is array(0 to 3) of integer;
    constant PILOT_BINS : bins4_t := (12,26,38,52);
    type bins48_t is array(0 to 47) of integer;
    constant DATA_BINS : bins48_t := (
        6,7,8,9,10,11,13,14,15,16,17,18,
        19,20,21,22,23,24,25,27,28,29,30,31,
        33,34,35,36,37,39,40,41,42,43,44,45,
        46,47,48,49,50,51,53,54,55,56,57,58
    );
    signal clk_rom, clk_proc : std_logic := '0';
    signal rst : std_logic := '1';
    signal extract_ready : std_logic := '0';
    signal extract_i, extract_q, ch_i, ch_q, td_i, td_q, fft_i, fft_q : signed(23 downto 0);
    signal extract_valid, extract_last, extract_pilot : std_logic;
    signal ch_valid, ch_ready, ch_last, td_valid, td_ready, td_last : std_logic;
    signal fft_valid, fft_ready, fft_last : std_logic;
    signal tx_done, phase_done, cp_rem_done, fft_done, extract_done : std_logic;
    signal fifo_overflow, fifo_underflow, error_protocol : std_logic;
    signal received_channel : integer range 0 to 3440 := 0;
    signal received_time, received_fft : integer range 0 to 2752 := 0;
    signal received_extract : integer range 0 to 2236 := 0;
    signal pilots : integer range 0 to 172 := 0;
    signal stalls : integer := 0;
    signal test_done : std_logic := '0';
begin
    clk_rom <= not clk_rom after ROM_HALF;
    clk_proc <= not clk_proc after PROC_HALF;
    DUT : entity work.rom_fifo_qam_ofdm_phase_fft_extract_top
        port map (
            clk_rom=>clk_rom, clk_proc=>clk_proc, rst=>rst,
            extract_ready=>extract_ready,
            extract_i=>extract_i, extract_q=>extract_q,
            extract_valid=>extract_valid, extract_last=>extract_last,
            extract_pilot=>extract_pilot,
            tx_done=>tx_done, phase_done=>phase_done,
            cp_rem_done=>cp_rem_done, fft_done=>fft_done,
            extract_done=>extract_done,
            fifo_overflow=>fifo_overflow, fifo_underflow=>fifo_underflow,
            error_protocol=>error_protocol,
            channel_i=>ch_i, channel_q=>ch_q, channel_valid=>ch_valid,
            channel_ready=>ch_ready, channel_last=>ch_last,
            time_i=>td_i, time_q=>td_q, time_valid=>td_valid,
            time_ready=>td_ready, time_last=>td_last,
            fft_i=>fft_i, fft_q=>fft_q, fft_valid=>fft_valid,
            fft_ready=>fft_ready, fft_last=>fft_last
        );
    READY_DRIVER : process(clk_proc)
        variable c : natural := 0;
    begin
        if rising_edge(clk_proc) then
            if rst='1' then c:=0; extract_ready<='0';
            else
                c:=c+1;
                if (c mod 37)<13 then extract_ready<='0';
                else extract_ready<='1'; end if;
            end if;
        end if;
    end process;

    MONITOR : process
        file csv_ch : text open write_mode is
          "./canal_phase_035_vivado.csv";
        file csv_ex : text open write_mode is
          "./subportadoras_phase_035_vivado.csv";
        variable l : line;
        variable cp_i, cp_q : vals16_t;
        variable chpos, tpos, fpos, expos, bin_num : integer;
        variable was_stalled : boolean := false;
        variable held_i, held_q : signed(23 downto 0);
        variable held_last, held_pilot : std_logic;
    begin
        write(l,string'("Trama,Pos,I,Q")); writeline(csv_ch,l);
        write(l,string'("Trama,EsPiloto,Bin,I,Q")); writeline(csv_ex,l);
        loop
            wait until rising_edge(clk_proc);
            if rst='1' then
                received_channel<=0;
                received_time<=0;
                received_fft<=0;
                received_extract<=0;
                pilots<=0;
                stalls<=0;
                was_stalled:=false;
            else
                if ch_valid='1' and ch_ready='1' then
                    assert received_channel<3440 report "Canal: muestras extra" severity failure;
                    chpos:=received_channel mod 80;
                    if chpos<16 then
                        cp_i(chpos):=ch_i; cp_q(chpos):=ch_q;
                    elsif chpos>=64 then
                        assert ch_i=cp_i(chpos-64) and ch_q=cp_q(chpos-64)
                          report "CP roto por canal, trama=" & integer'image(received_channel/80)
                          severity failure;
                    end if;
                    if chpos=79 then
                        assert ch_last='1' report "Canal: falta TLAST" severity failure;
                    else
                        assert ch_last='0' report "Canal: TLAST anticipado" severity failure;
                    end if;
                    write(l, received_channel/80); write(l,string'(","));
                    write(l, chpos); write(l,string'(","));
                    write(l, to_integer(ch_i)); write(l,string'(","));
                    write(l, to_integer(ch_q)); writeline(csv_ch,l);
                    received_channel<=received_channel+1;
                end if;
                if td_valid='1' and td_ready='1' then
                    assert received_time<2752 report "CP remover: salidas extra" severity failure;
                    tpos:=received_time mod 64;
                    if tpos=63 then
                        assert td_last='1' report "CP remover: falta TLAST" severity failure;
                    else
                        assert td_last='0' report "CP remover: TLAST prematuro" severity failure;
                    end if;
                    received_time<=received_time+1;
                end if;
                if fft_valid='1' and fft_ready='1' then
                    assert received_fft<2752 report "FFT: salidas extra" severity failure;
                    fpos:=received_fft mod 64;
                    if fpos=63 then
                        assert fft_last='1' report "FFT: falta TLAST" severity failure;
                    else
                        assert fft_last='0' report "FFT: TLAST prematuro" severity failure;
                    end if;
                    received_fft<=received_fft+1;
                end if;
                if was_stalled then
                    assert extract_valid='1' and extract_i=held_i and
                           extract_q=held_q and extract_last=held_last and
                           extract_pilot=held_pilot
                      report "Extractor cambio dato durante pausa AXI" severity failure;
                end if;
                was_stalled:=(extract_valid='1' and extract_ready='0');
                if was_stalled then
                    stalls<=stalls+1;
                    held_i:=extract_i; held_q:=extract_q;
                    held_last:=extract_last; held_pilot:=extract_pilot;
                end if;
                if extract_valid='1' and extract_ready='1' then
                    assert received_extract<2236 report "Extractor: salidas extra" severity failure;
                    expos:=received_extract mod 52;
                    if expos<4 then
                        assert extract_pilot='1' report "No se marco piloto" severity failure;
                        bin_num:=PILOT_BINS(expos);
                        pilots<=pilots+1;
                    else
                        assert extract_pilot='0' report "Dato marcado como piloto" severity failure;
                        bin_num:=DATA_BINS(expos-4);
                    end if;
                    if expos=51 then
                        assert extract_last='1' report "Extractor: falta TLAST" severity failure;
                    else
                        assert extract_last='0' report "Extractor: TLAST prematuro" severity failure;
                    end if;
                    write(l, received_extract/52); write(l,string'(","));
                    if expos<4 then write(l,1); else write(l,0); end if;
                    write(l,string'(",")); write(l,bin_num);
                    write(l,string'(",")); write(l,to_integer(extract_i));
                    write(l,string'(",")); write(l,to_integer(extract_q));
                    writeline(csv_ex,l);
                    received_extract<=received_extract+1;
                end if;
            end if;
        end loop;
    end process;
    STIMULUS : process
    begin
        wait for 200 ns;
        wait until falling_edge(clk_proc); rst<='0';
        wait until extract_done='1' for 750 us;
        assert extract_done='1' report "TIMEOUT integrado canal + FFT + extractor" severity failure;
        wait until falling_edge(clk_proc);
        assert tx_done='1' and phase_done='1' and cp_rem_done='1' and fft_done='1'
            report "Falta fin de alguno de los bloques" severity failure;
        assert received_channel=3440 report "Muestras de canal distintas de 3440" severity failure;
        assert received_time=2752 and received_fft=2752
            report "Recuento CP remover / FFT erroneo" severity failure;
        assert received_extract=2236 and pilots=172
            report "Recuento extractor / pilotos erroneo" severity failure;
        assert fifo_overflow='0' and fifo_underflow='0' and error_protocol='0'
            report "Overflow / Underflow / protocolo" severity failure;
        assert stalls>0 report "No se comprobaron pausas" severity failure;
        test_done<='1';
        report "TEST TX + CANAL FASE + CP REMOVER + FFT + EXTRACTOR SUPERADO" severity note;
        report "43 TRAMAS / 3440 ROTADAS / 2752 FFT / 2236 EXTRAIDAS" severity note;
        report "172 PILOTOS, 2064 DATOS, CP EXACTO, TLAST/READY OK" severity note;
        report "SIN COMPENSACION TODAVIA: BER=0 NO EXIGIDO" severity note;
        report "CSV: canal_phase_035_vivado.csv" severity note;
        report "CSV: subportadoras_phase_035_vivado.csv" severity note;
        stop;
        wait;
    end process;
    WATCHDOG : process
    begin
        wait for 770 us;
        assert test_done='1' report "TIMEOUT GENERAL" severity failure;
        wait;
    end process;
end architecture;
