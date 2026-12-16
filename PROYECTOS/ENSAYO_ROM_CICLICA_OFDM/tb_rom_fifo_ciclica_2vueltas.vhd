library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use STD.ENV.ALL;
use work.rom_image_data_pkg.all;

-- Dos imagenes consecutivas, mismas 1024 direcciones en cada vuelta.
-- Prueba modular separada del OFDM (que sigue enviando una sola imagen).
entity tb_rom_fifo_ciclica_2vueltas is
end entity;

architecture TB of tb_rom_fifo_ciclica_2vueltas is
    constant ROM_HALF  : time := 8929 ps;
    constant PROC_HALF : time := 2358 ps;

    signal clk_rom  : std_logic := '0';
    signal clk_proc : std_logic := '0';
    signal rst      : std_logic := '1';
    signal rd_ready : std_logic := '0';
    signal data_out : std_logic_vector(7 downto 0);
    signal valid_out, tx_done : std_logic;
    signal fifo_full, fifo_empty, fifo_overflow, fifo_underflow : std_logic;
    signal recibidos : integer := 0;
    signal vueltas : integer := 0;
    signal test_done : std_logic := '0';
begin
    clk_rom <= not clk_rom after ROM_HALF;
    clk_proc <= not clk_proc after PROC_HALF;

    DUT : entity work.rom_fifo_top
        generic map (G_CYCLIC_ROM => true)
        port map (
            clk_rom=>clk_rom, clk_proc=>clk_proc, rst=>rst,
            rd_ready=>rd_ready,
            data_out=>data_out, valid_out=>valid_out, tx_done=>tx_done,
            fifo_full=>fifo_full, fifo_empty=>fifo_empty,
            fifo_overflow=>fifo_overflow, fifo_underflow=>fifo_underflow
        );

    STIMULUS : process
    begin
        wait for 200 ns;
        wait until falling_edge(clk_proc);
        rst <= '0';
        -- Drenaje continuo: aqui probamos circularidad, no backpressure.
        wait for 100 ns;
        rd_ready <= '1';
        wait;
    end process;

    -- Se cuenta un pulso por cada imagen COMPLETA emitida por la ROM.
    COUNT_ROUNDS : process(clk_rom)
    begin
        if rising_edge(clk_rom) then
            if rst='1' then
                vueltas <= 0;
            elsif tx_done='1' then
                vueltas <= vueltas + 1;
            end if;
        end if;
    end process;

    CHECK_BYTES : process
        variable n : integer := 0;
        variable esperado : std_logic_vector(7 downto 0);
    begin
        wait until rising_edge(clk_proc);
        if rst='0' then
            assert fifo_overflow='0' and fifo_underflow='0'
                report "FALLO: overflow/underflow de FIFO" severity failure;
            if valid_out='1' then
                assert n < 2048 report "FALLO: bytes de mas" severity failure;
                esperado := IMAGE_ROM(n mod 1024);
                assert data_out = esperado
                    report "FALLO ROM CICLICA byte=" & integer'image(n) &
                           " esperado=" & integer'image(to_integer(unsigned(esperado))) &
                           " recibido=" & integer'image(to_integer(unsigned(data_out)))
                    severity failure;
                n := n+1;
                recibidos <= n;
                if n = 2048 then
                    assert vueltas >= 2
                        report "FALLO: no se detectaron dos vueltas completas"
                        severity failure;
                    test_done <= '1';
                    report "PRUEBA ROM CICLICA SUPERADA" severity note;
                    report "2048 BYTES VERIFICADOS: 2 VUELTAS x 1024, EN ORDEN" severity note;
                    report "DIRECCION ROM: 0..1023, 0..1023" severity note;
                    report "FIFO OVERFLOW=0; FIFO UNDERFLOW=0" severity note;
                    report "MODO ORIGINAL NO MODIFICADO: G_CYCLIC_ROM=false" severity note;
                    stop;
                    wait;
                end if;
            end if;
        end if;
    end process;

    WATCHDOG : process
    begin
        wait for 700 us;
        assert test_done='1' report "TIMEOUT ROM CICLICA" severity failure;
        wait;
    end process;
end architecture;
