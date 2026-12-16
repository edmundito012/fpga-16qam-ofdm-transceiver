
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

library work;
use work.rom_image_data_pkg.all;

entity tb_rom_fifo_top is
end tb_rom_fifo_top;

architecture Behavioral of tb_rom_fifo_top is

    signal clk_rom  : std_logic := '0';
    signal clk_proc : std_logic := '0';
    signal rst      : std_logic := '1';
    signal rd_ready : std_logic := '0';

    signal data_out  : std_logic_vector(7 downto 0);
    signal valid_out : std_logic;
    signal tx_done   : std_logic;

    signal fifo_full      : std_logic;
    signal fifo_empty     : std_logic;
    signal fifo_overflow  : std_logic;
    signal fifo_underflow : std_logic;

    signal recibidos : integer range 0 to 1025 := 0;
    signal errores   : integer := 0;

begin

    -- Relojes aproximados:
    -- ROM: 56 MHz
    -- Procesamiento: 212 MHz
    clk_rom  <= not clk_rom after 8.928571 ns;
    clk_proc <= not clk_proc after 2.358491 ns;

    DUT : entity work.rom_fifo_top
        port map (
            clk_rom        => clk_rom,
            clk_proc       => clk_proc,
            rst            => rst,
            rd_ready       => rd_ready,
            data_out       => data_out,
            valid_out      => valid_out,
            tx_done        => tx_done,
            fifo_full      => fifo_full,
            fifo_empty     => fifo_empty,
            fifo_overflow  => fifo_overflow,
            fifo_underflow => fifo_underflow
        );

    -- Comprobacion automatica de los bytes recibidos
    process(clk_proc)
    begin
        if rising_edge(clk_proc) then
            if rst = '1' then
                recibidos <= 0;
                errores   <= 0;
            else
                if valid_out = '1' then
                    assert recibidos < 1024
                        report "ERROR: Se recibieron mas de 1024 bytes"
                        severity failure;

                    if data_out /= IMAGE_ROM(recibidos) then
                        report "ERROR EN BYTE " &
                               integer'image(recibidos)
                               severity error;
                        errores <= errores + 1;
                    end if;

                    recibidos <= recibidos + 1;
                end if;

                assert fifo_overflow = '0'
                    report "ERROR: Overflow en FIFO"
                    severity failure;

                assert fifo_underflow = '0'
                    report "ERROR: Underflow en FIFO"
                    severity failure;
            end if;
        end if;
    end process;

    -- Estimulos de la simulacion
    process
    begin
        rst      <= '1';
        rd_ready <= '0';

        wait for 200 ns;
        rst <= '0';

        -- Dejamos tiempo para inicializar y llenar la FIFO
        wait for 2 us;

        rd_ready <= '1';

        wait until recibidos = 1024 for 100 us;

        assert recibidos = 1024
            report "ERROR: No se recibieron los 1024 bytes"
            severity failure;

        wait until rising_edge(clk_proc);
        wait for 1 ns;

        assert errores = 0
            report "ERROR: Hay bytes incorrectos"
            severity failure;

        assert tx_done = '1'
            report "ERROR: El transmisor no ha terminado"
            severity failure;

        report "TEST FIFO: 1024 BYTES RECIBIDOS"
            severity note;

        report "TEST FIFO: 0 ERRORES"
            severity note;

        report "TODAS LAS PRUEBAS ROM + FIFO SUPERADAS"
            severity note;

        std.env.stop;
        wait;
    end process;

end Behavioral;
