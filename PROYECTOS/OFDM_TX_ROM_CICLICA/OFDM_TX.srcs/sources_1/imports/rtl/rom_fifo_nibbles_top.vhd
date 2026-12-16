
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity rom_fifo_nibbles_top is
    port (
        clk_rom      : in  std_logic;
        clk_proc     : in  std_logic;
        rst          : in  std_logic;

        nibble_ready : in  std_logic;
        nibble_out   : out std_logic_vector(3 downto 0);
        nibble_valid : out std_logic;

        tx_done      : out std_logic;

        fifo_overflow  : out std_logic;
        fifo_underflow : out std_logic
    );
end rom_fifo_nibbles_top;

architecture Behavioral of rom_fifo_nibbles_top is

    signal fifo_data  : std_logic_vector(7 downto 0);
    signal fifo_valid : std_logic;
    signal fifo_ready : std_logic;

    signal byte_ready : std_logic;

    signal fifo_full  : std_logic;
    signal fifo_empty : std_logic;

    -- Registro intermedio para desacoplar la FIFO
    -- del protocolo valid/ready del conversor.
    signal buffer_data  : std_logic_vector(7 downto 0)
        := (others => '0');
    signal buffer_valid : std_logic := '0';

    -- Indica que existe una lectura de FIFO pendiente.
    signal read_pending : std_logic := '0';

begin

    ROM_FIFO_U : entity work.rom_fifo_top
        port map (
            clk_rom        => clk_rom,
            clk_proc       => clk_proc,
            rst            => rst,
            rd_ready       => fifo_ready,
            data_out       => fifo_data,
            valid_out      => fifo_valid,
            tx_done        => tx_done,
            fifo_full      => fifo_full,
            fifo_empty     => fifo_empty,
            fifo_overflow  => fifo_overflow,
            fifo_underflow => fifo_underflow
        );

    CONVERTER_U : entity work.bytes_to_nibbles
        port map (
            clk          => clk_proc,
            rst          => rst,
            byte_in      => buffer_data,
            byte_valid   => buffer_valid,
            byte_ready   => byte_ready,
            nibble_out   => nibble_out,
            nibble_valid => nibble_valid,
            nibble_ready => nibble_ready
        );

    -- Solo solicitamos una lectura cuando no hay
    -- otro byte almacenado ni una lectura pendiente.
    fifo_ready <= '1' when buffer_valid = '0'
                          and read_pending = '0'
                          and rst = '0'
                  else '0';

    process(clk_proc)
    begin
        if rising_edge(clk_proc) then
            if rst = '1' then
                buffer_data  <= (others => '0');
                buffer_valid <= '0';
                read_pending <= '0';

            else
                -- Registramos que hemos solicitado una lectura.
                if fifo_ready = '1' and fifo_empty = '0' then
                    read_pending <= '1';
                end if;

                -- Guardamos el byte cuando la FIFO lo entrega.
                if fifo_valid = '1' then
                    buffer_data  <= fifo_data;
                    buffer_valid <= '1';
                    read_pending <= '0';
                end if;

                -- El conversor acepta el byte.
                if buffer_valid = '1' and byte_ready = '1' then
                    buffer_valid <= '0';
                end if;
            end if;
        end if;
    end process;

end Behavioral;
