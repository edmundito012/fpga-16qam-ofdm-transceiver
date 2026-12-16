library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Receptor OFDM: elimina G_CP_LEN muestras de cada trama de 64+G_CP_LEN.
-- Entrada : [CP(G_CP_LEN), datos(64)] y TLAST en el final de trama.
-- Salida  : 64 datos (24 bits I y Q), TLAST sobre la muestra util 63.
-- Una unica etapa registrada soporta backpressure AXI-Stream.
-- El inicio de trama es conocido tras rst; sin sincronizador de RF.
entity ofdm_cp_remover is
    generic (
        G_NUM_FRAMES : positive := 43;
        G_CP_LEN     : positive := 16
    );
    port (
        clk            : in  std_logic;
        rst            : in  std_logic; -- sincrono, activo a '1'
        in_i           : in  signed(23 downto 0);
        in_q           : in  signed(23 downto 0);
        in_valid       : in  std_logic;
        in_ready       : out std_logic;
        in_last        : in  std_logic;
        out_i          : out signed(23 downto 0);
        out_q          : out signed(23 downto 0);
        out_valid      : out std_logic;
        out_ready      : in  std_logic;
        out_last       : out std_logic;
        done           : out std_logic;
        error_protocol : out std_logic
    );
end entity ofdm_cp_remover;

architecture RTL of ofdm_cp_remover is
    constant NCP  : natural := G_CP_LEN;
    constant NSYM : natural := 64 + NCP;

    signal pos_in       : natural range 0 to NSYM - 1 := 0;
    signal frames_in    : natural range 0 to G_NUM_FRAMES := 0;
    signal frames_out   : natural range 0 to G_NUM_FRAMES := 0;
    signal input_end    : std_logic := '0';
    signal val_reg      : std_logic := '0';
    signal last_reg     : std_logic := '0';
    signal i_reg        : signed(23 downto 0) := (others => '0');
    signal q_reg        : signed(23 downto 0) := (others => '0');
    signal ready_int    : std_logic;
    signal error_reg    : std_logic := '0';
    signal done_reg     : std_logic := '0';
begin
    assert G_CP_LEN <= 64 report "G_CP_LEN debe estar entre 1 y 64" severity failure;
    -- Durante el CP se descartan muestras sin ocupar el registro de salida.
    -- Durante los datos, aceptar solo si el registro esta libre o se vacia
    -- simultaneamente: nunca sobrescribe un dato detenido por READY='0'.
    ready_int <= '1' when input_end = '0' and
        (pos_in < NCP or val_reg = '0' or out_ready = '1') else '0';

    in_ready       <= ready_int;
    out_i          <= i_reg;
    out_q          <= q_reg;
    out_valid      <= val_reg;
    out_last       <= last_reg when val_reg = '1' else '0';
    done           <= done_reg;
    error_protocol <= error_reg;

    SEQUENCER : process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                pos_in       <= 0;
                frames_in    <= 0;
                frames_out   <= 0;
                input_end    <= '0';
                val_reg      <= '0';
                last_reg     <= '0';
                i_reg        <= (others => '0');
                q_reg        <= (others => '0');
                error_reg    <= '0';
                done_reg     <= '0';
            else
                -- Transferencia de salida. Se libera la etapa registrada.
                if val_reg = '1' and out_ready = '1' then
                    val_reg <= '0';
                    if last_reg = '1' then
                        frames_out <= frames_out + 1;
                        if frames_out = G_NUM_FRAMES - 1 then
                            done_reg <= '1';
                        end if;
                    end if;
                end if;

                -- Transferencia de entrada. Avanza SOLO con VALID/READY.
                if in_valid = '1' and ready_int = '1' then
                    if pos_in = NSYM - 1 then
                        if in_last /= '1' then
                            error_reg <= '1';
                        end if;
                    elsif in_last /= '0' then
                        error_reg <= '1';
                    end if;

                    if pos_in >= NCP then
                        i_reg    <= in_i;
                        q_reg    <= in_q;
                        val_reg  <= '1';
                        if pos_in = NSYM - 1 then
                            last_reg <= '1';
                        else
                            last_reg <= '0';
                        end if;
                    end if;

                    if pos_in = NSYM - 1 then
                        pos_in    <= 0;
                        frames_in <= frames_in + 1;
                        if frames_in = G_NUM_FRAMES - 1 then
                            input_end <= '1';
                        end if;
                    else
                        pos_in <= pos_in + 1;
                    end if;
                end if;
            end if;
        end if;
    end process;
end architecture RTL;
