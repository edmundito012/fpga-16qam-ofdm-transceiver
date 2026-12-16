
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- ============================================================
-- ROM + FIFO DE DOBLE RELOJ
-- Sistema de comunicaciones 16-QAM OFDM
--
-- MODOS:
-- G_CYCLIC_ROM = false:
--   Lee 1024 bytes y finaliza.
--   tx_done permanece activo al terminar.
--
-- G_CYCLIC_ROM = true:
--   Repite las direcciones 0..1023.
--   tx_done genera un pulso por vuelta completa.
--
-- RELOJES:
-- clk_rom  = 56 MHz
-- clk_proc = 212 MHz
--
-- La FIFO realiza el cruce entre dominios.
-- ============================================================

entity rom_fifo_top is
    generic (
        G_CYCLIC_ROM : boolean := false
    );
    port (
        clk_rom  : in std_logic;
        clk_proc : in std_logic;
        rst      : in std_logic;
        rd_ready : in std_logic;

        -- Salida de bytes
        data_out  : out std_logic_vector(7 downto 0);
        valid_out : out std_logic;
        tx_done   : out std_logic;

        -- Diagnostico FIFO
        fifo_full      : out std_logic;
        fifo_empty     : out std_logic;
        fifo_overflow  : out std_logic;
        fifo_underflow : out std_logic
    );
end entity rom_fifo_top;

architecture Behavioral of rom_fifo_top is

    -- ========================================================
    -- 1. MAQUINA DE ESTADOS
    -- ========================================================

    type state_t is (
        WAIT_RESET,
        ISSUE_ROM,
        WAIT_ROM,
        WRITE_FIFO,
        FINISHED
    );

    signal state : state_t := WAIT_RESET;

    -- ========================================================
    -- 2. DIRECCIONAMIENTO ROM
    -- ========================================================

    -- 10 bits: direcciones 0..1023
    signal addr_cnt : unsigned(9 downto 0) :=
        (others => '0');

    signal rom_en    : std_logic := '0';
    signal rom_data  : std_logic_vector(7 downto 0);
    signal rom_valid : std_logic;

    -- ========================================================
    -- 3. SEÑALES FIFO
    -- ========================================================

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

    -- ========================================================
    -- 4. INDICADOR DE FINALIZACION
    -- ========================================================

    signal done_i : std_logic := '0';

begin

    -- ========================================================
    -- 5. INSTANCIA DE MEMORIA ROM
    -- ========================================================

    ROM_U : entity work.rom_imagen
        port map (
            clk      => clk_rom,
            rst      => rst,
            en       => rom_en,
            addr     => std_logic_vector(addr_cnt),
            data_out => rom_data,
            valid    => rom_valid
        );

    -- ========================================================
    -- 6. INSTANCIA FIFO DOBLE RELOJ
    -- ========================================================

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

    -- ========================================================
    -- 7. CONTROL DE LECTURA FIFO
    -- ========================================================

    -- Solo solicitar una lectura cuando:
    -- 1. El consumidor esta preparado.
    -- 2. La FIFO contiene datos.
    -- 3. El dominio de lectura no esta en reset.
    -- 4. No existe operacion de reset activa.

    fifo_rd_en <= rd_ready
                  and not fifo_empty_i
                  and not rd_busy
                  and not rst;

    -- ========================================================
    -- 8. CONEXIONES DE SALIDA
    -- ========================================================

    data_out  <= fifo_dout;
    valid_out <= fifo_valid;

    fifo_full      <= fifo_full_i;
    fifo_empty     <= fifo_empty_i;

    fifo_overflow  <= overflow_i;
    fifo_underflow <= underflow_i;

    tx_done <= done_i;

    -- ========================================================
    -- 9. CONTROL PRINCIPAL ROM -> FIFO
    -- ========================================================

    ROM_CONTROLLER : process(clk_rom)
    begin

        if rising_edge(clk_rom) then

            -- =================================================
            -- RESET
            -- =================================================

            if rst = '1' then

                state <= WAIT_RESET;

                addr_cnt <= (others => '0');

                rom_en     <= '0';
                fifo_wr_en <= '0';

                done_i <= '0';

            else

                -- Valores por defecto:
                -- pulsos de control desactivados.
                rom_en     <= '0';
                fifo_wr_en <= '0';

                -- En modo ciclico, tx_done debe durar
                -- solamente un ciclo de clk_rom.
                if G_CYCLIC_ROM then
                    done_i <= '0';
                end if;

                case state is

                    -- =========================================
                    -- WAIT_RESET
                    -- Esperar a que la FIFO este preparada.
                    -- =========================================

                    when WAIT_RESET =>

                        if wr_busy = '0' then
                            state <= ISSUE_ROM;
                        end if;

                    -- =========================================
                    -- ISSUE_ROM
                    -- Solicitar lectura de memoria.
                    -- =========================================

                    when ISSUE_ROM =>

                        if fifo_full_i = '0' and
                           wr_busy = '0' then

                            rom_en <= '1';

                            state <= WAIT_ROM;

                        end if;

                    -- =========================================
                    -- WAIT_ROM
                    -- Esperar al dato valido de la ROM.
                    -- =========================================

                    when WAIT_ROM =>

                        if rom_valid = '1' then

                            state <= WRITE_FIFO;

                        end if;

                    -- =========================================
                    -- WRITE_FIFO
                    -- Solicitar escritura de un byte.
                    -- Gestionar el final de la imagen.
                    -- =========================================

                    when WRITE_FIFO =>

                        if fifo_full_i = '0' and
                           wr_busy = '0' then

                            fifo_wr_en <= '1';

                            -- Ultimo byte de la imagen
                            if addr_cnt = to_unsigned(1023, 10) then

                                if G_CYCLIC_ROM then

                                    -- Fin de una vuelta:
                                    -- emitir un pulso tx_done.
                                    done_i <= '1';

                                    -- Reiniciar direccion ROM.
                                    addr_cnt <= (others => '0');

                                    -- Continuar lectura.
                                    state <= ISSUE_ROM;

                                else

                                    -- Modo original:
                                    -- terminar tras una imagen.
                                    state <= FINISHED;

                                end if;

                            else

                                -- Siguiente direccion.
                                addr_cnt <= addr_cnt + 1;

                                state <= ISSUE_ROM;

                            end if;

                        end if;

                    -- =========================================
                    -- FINISHED
                    -- Finalizacion del modo normal.
                    -- =========================================

                    when FINISHED =>

                        -- Indicador permanente de fin.
                        done_i <= '1';

                    -- =========================================
                    -- RECUPERACION
                    -- =========================================

                    when others =>

                        state <= WAIT_RESET;

                end case;

            end if;

        end if;

    end process ROM_CONTROLLER;

end architecture Behavioral;
