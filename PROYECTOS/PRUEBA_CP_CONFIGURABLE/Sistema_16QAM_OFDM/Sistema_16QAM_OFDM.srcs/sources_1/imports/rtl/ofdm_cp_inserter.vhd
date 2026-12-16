library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Inserta CP=G_CP_LEN ante cada bloque IFFT de 64 muestras.
-- En cada trama emite las ultimas G_CP_LEN muestras y luego las 64 utiles.
-- Las muestras solo se consumen/producen si VALID=READY='1'.
entity ofdm_cp_inserter is
    generic (
        G_NUM_FRAMES : positive := 43;
        G_CP_LEN     : positive := 16
    );
    port (
        clk            : in  std_logic;
        rst            : in  std_logic;  -- reset sincrono, activo a '1'
        -- Entrada desde IFFT (64 muestras/trama)
        in_i           : in  signed(23 downto 0);
        in_q           : in  signed(23 downto 0);
        in_valid       : in  std_logic;
        in_ready       : out std_logic;
        in_last        : in  std_logic;
        -- Salida con CP (64+G_CP_LEN muestras/trama)
        out_i          : out signed(23 downto 0);
        out_q          : out signed(23 downto 0);
        out_valid      : out std_logic;
        out_ready      : in  std_logic;
        out_last       : out std_logic;
        -- Diagnostico
        done           : out std_logic;
        error_protocol : out std_logic
    );
end entity ofdm_cp_inserter;

architecture RTL of ofdm_cp_inserter is
    constant NFFT : natural := 64;
    constant NCP  : natural := G_CP_LEN;
    constant NSYM : natural := NFFT + NCP;

    type sample_array is array (0 to NFFT - 1) of signed(23 downto 0);
    type state_t is (COLLECT, EMIT, FINISHED);

    signal state           : state_t := COLLECT;
    signal buffer_i        : sample_array := (others => (others => '0'));
    signal buffer_q        : sample_array := (others => (others => '0'));
    signal input_index     : natural range 0 to NFFT - 1 := 0;
    signal output_index    : natural range 0 to NSYM - 1 := 0;
    signal frames_emitted  : natural range 0 to G_NUM_FRAMES := 0;
    signal error_reg       : std_logic := '0';
    signal done_reg        : std_logic := '0';
begin
    assert G_CP_LEN <= 64 report "G_CP_LEN debe estar entre 1 y 64" severity failure;
    in_ready       <= '1' when state = COLLECT else '0';
    out_valid      <= '1' when state = EMIT else '0';
    out_last       <= '1' when state = EMIT and output_index = NSYM - 1 else '0';
    error_protocol <= error_reg;
    done           <= done_reg;

    -- Multiplexor de lectura: CP primero, bloque completo despues.
    OUTPUT_MUX : process (state, output_index, buffer_i, buffer_q)
        variable read_index : natural range 0 to NFFT - 1;
    begin
        out_i <= (others => '0');
        out_q <= (others => '0');
        read_index := 0;
        if state = EMIT then
            if output_index < NCP then
                read_index := NFFT - NCP + output_index;
            else
                read_index := output_index - NCP;
            end if;
            out_i <= buffer_i(read_index);
            out_q <= buffer_q(read_index);
        end if;
    end process;

    SEQUENCER : process (clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                state          <= COLLECT;
                input_index    <= 0;
                output_index   <= 0;
                frames_emitted <= 0;
                error_reg      <= '0';
                done_reg       <= '0';
            else
                case state is
                    when COLLECT =>
                        if in_valid = '1' then
                            -- COLLECT implica in_ready = '1'.
                            buffer_i(input_index) <= in_i;
                            buffer_q(input_index) <= in_q;
                            if input_index = NFFT - 1 then
                                if in_last /= '1' then
                                    error_reg <= '1';
                                end if;
                                input_index  <= 0;
                                output_index <= 0;
                                state        <= EMIT;
                            else
                                if in_last /= '0' then
                                    error_reg <= '1';
                                end if;
                                input_index <= input_index + 1;
                            end if;
                        end if;

                    when EMIT =>
                        if out_ready = '1' then
                            -- EMIT implica out_valid = '1'.
                            if output_index = NSYM - 1 then
                                output_index   <= 0;
                                frames_emitted <= frames_emitted + 1;
                                if frames_emitted = G_NUM_FRAMES - 1 then
                                    done_reg <= '1';
                                    state    <= FINISHED;
                                else
                                    state <= COLLECT;
                                end if;
                            else
                                output_index <= output_index + 1;
                            end if;
                        end if;

                    when FINISHED =>
                        null;
                end case;
            end if;
        end if;
    end process;
end architecture RTL;
