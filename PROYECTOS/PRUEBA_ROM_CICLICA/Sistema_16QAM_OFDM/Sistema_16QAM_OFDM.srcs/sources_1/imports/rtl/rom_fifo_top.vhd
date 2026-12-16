
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity rom_fifo_top is
    generic (
        G_CYCLIC_ROM : boolean := false
    );
    port (
        clk_rom  : in  std_logic;
        clk_proc : in  std_logic;
        rst      : in  std_logic;
        rd_ready : in  std_logic;

        data_out : out std_logic_vector(7 downto 0);
        valid_out: out std_logic;
        tx_done  : out std_logic;

        fifo_full      : out std_logic;
        fifo_empty     : out std_logic;
        fifo_overflow  : out std_logic;
        fifo_underflow : out std_logic
    );
end rom_fifo_top;

architecture Behavioral of rom_fifo_top is

    type state_t is (WAIT_RESET, ISSUE_ROM, WAIT_ROM, WRITE_FIFO, FINISHED);
    signal state : state_t := WAIT_RESET;

    signal addr_cnt : unsigned(9 downto 0) := (others => '0');
    signal rom_en   : std_logic := '0';
    signal rom_data : std_logic_vector(7 downto 0);
    signal rom_valid: std_logic;

    signal fifo_wr_en : std_logic := '0';
    signal fifo_rd_en : std_logic;
    signal fifo_dout  : std_logic_vector(7 downto 0);
    signal fifo_valid : std_logic;
    signal fifo_full_i  : std_logic;
    signal fifo_empty_i : std_logic;

    signal wr_busy : std_logic;
    signal rd_busy : std_logic;
    signal wr_ack  : std_logic;
    signal overflow_i  : std_logic;
    signal underflow_i : std_logic;

    signal done_i : std_logic := '0';

begin

    ROM_U : entity work.rom_imagen
        port map (
            clk      => clk_rom,
            rst      => rst,
            en       => rom_en,
            addr     => std_logic_vector(addr_cnt),
            data_out => rom_data,
            valid    => rom_valid
        );

    FIFO_U : entity work.fifo_imagen
        port map (
            rst         => rst,
            wr_clk      => clk_rom,
            rd_clk      => clk_proc,
            din         => rom_data,
            wr_en       => fifo_wr_en,
            rd_en       => fifo_rd_en,
            dout        => fifo_dout,
            full        => fifo_full_i,
            empty       => fifo_empty_i,
            wr_ack      => wr_ack,
            valid       => fifo_valid,
            overflow    => overflow_i,
            underflow   => underflow_i,
            wr_rst_busy => wr_busy,
            rd_rst_busy => rd_busy
        );

    -- La FIFO solo se lee si hay datos y el receptor puede aceptarlos.
    fifo_rd_en <= rd_ready and not fifo_empty_i
                  and not rd_busy and not rst;

    data_out       <= fifo_dout;
    valid_out      <= fifo_valid;
    fifo_full      <= fifo_full_i;
    fifo_empty     <= fifo_empty_i;
    fifo_overflow  <= overflow_i;
    fifo_underflow <= underflow_i;
    tx_done        <= done_i;

    process(clk_rom)
    begin
        if rising_edge(clk_rom) then
            if rst = '1' then
                state      <= WAIT_RESET;
                addr_cnt   <= (others => '0');
                rom_en     <= '0';
                fifo_wr_en <= '0';
                done_i     <= '0';
            else
                rom_en     <= '0';
                fifo_wr_en <= '0';
                -- Modo continuo: tx_done es un pulso por vuelta completa.
                -- Modo normal: tx_done permanece a 1 al terminar la imagen.
                if G_CYCLIC_ROM then
                    done_i <= '0';
                end if;

                case state is
                    when WAIT_RESET =>
                        if wr_busy = '0' then
                            state <= ISSUE_ROM;
                        end if;

                    when ISSUE_ROM =>
                        if fifo_full_i = '0' then
                            rom_en <= '1';
                            state  <= WAIT_ROM;
                        end if;

                    when WAIT_ROM =>
                        -- La ROM es síncrona; esperamos a que
                        -- su dato válido esté disponible.
                        if rom_valid = '1' then
                            state <= WRITE_FIFO;
                        end if;

                    when WRITE_FIFO =>
                        if fifo_full_i = '0' then
                            fifo_wr_en <= '1';

                            if addr_cnt = 1023 then
                                if G_CYCLIC_ROM then
                                    addr_cnt <= (others => '0');
                                    done_i <= '1';
                                    state <= ISSUE_ROM;
                                else
                                    state <= FINISHED;
                                end if;
                            else
                                addr_cnt <= addr_cnt + 1;
                                state <= ISSUE_ROM;
                            end if;
                        end if;

                    when FINISHED =>
                        done_i <= '1';

                    when others =>
                        state <= WAIT_RESET;
                end case;
            end if;
        end if;
    end process;

end Behavioral;
