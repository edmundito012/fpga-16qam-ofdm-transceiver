library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Extrae 4 pilotos y 48 datos de cada trama FFT de 64 bins (orden FFTSHIFT).
-- Entrada: 64 bins en orden de indice 0..63, TLAST en bin 63.
-- Salida: primero pilotos (12, 26, 38, 52), despues 48 datos en
-- orden creciente de indice. El ultimo dato lleva TLAST.
-- Bins nulos: 0..5, 32, 59..63. Se conserva I/Q de 24 bits SIN escalar.
-- En toda interfaz una transferencia ocurre solo con VALID=READY=1.
entity ofdm_subcarrier_extractor is
    generic (
        G_NUM_FRAMES : positive := 43
    );
    port (
        clk            : in  std_logic;
        rst            : in  std_logic;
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
        out_is_pilot   : out std_logic;
        done           : out std_logic;
        error_protocol : out std_logic
    );
end entity;

architecture RTL of ofdm_subcarrier_extractor is
    type state_t is (COLLECT, SEND_PILOTS, SEND_DATA, FINISHED);
    type sample_array_t is array (0 to 63) of signed(23 downto 0);
    type bin_array_t is array (natural range <>) of natural range 0 to 63;

    constant C_PILOT_BINS : bin_array_t(0 to 3) := (12, 26, 38, 52);
    constant C_DATA_BINS  : bin_array_t(0 to 47) := (
         6,  7,  8,  9, 10, 11, 13, 14,
        15, 16, 17, 18, 19, 20, 21, 22,
        23, 24, 25, 27, 28, 29, 30, 31,
        33, 34, 35, 36, 37, 39, 40, 41,
        42, 43, 44, 45, 46, 47, 48, 49,
        50, 51, 53, 54, 55, 56, 57, 58
    );

    signal state       : state_t := COLLECT;
    signal memory_i    : sample_array_t := (others => (others => '0'));
    signal memory_q    : sample_array_t := (others => (others => '0'));
    signal bin_count   : natural range 0 to 63 := 0;
    signal pilot_count : natural range 0 to 3 := 0;
    signal data_count  : natural range 0 to 47 := 0;
    signal frame_count : natural range 0 to G_NUM_FRAMES := 0;
    signal err_reg     : std_logic := '0';
begin
    in_ready       <= '1' when state = COLLECT else '0';
    out_valid      <= '1' when state = SEND_PILOTS or state = SEND_DATA else '0';
    out_is_pilot   <= '1' when state = SEND_PILOTS else '0';
    out_last       <= '1' when state = SEND_DATA and data_count = 47 else '0';
    out_i <= memory_i(C_PILOT_BINS(pilot_count)) when state = SEND_PILOTS else
             memory_i(C_DATA_BINS(data_count))   when state = SEND_DATA else
             (others => '0');
    out_q <= memory_q(C_PILOT_BINS(pilot_count)) when state = SEND_PILOTS else
             memory_q(C_DATA_BINS(data_count))   when state = SEND_DATA else
             (others => '0');
    done           <= '1' when state = FINISHED else '0';
    error_protocol <= err_reg;

    process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                state       <= COLLECT;
                bin_count   <= 0;
                pilot_count <= 0;
                data_count  <= 0;
                frame_count <= 0;
                err_reg     <= '0';
            else
                case state is
                    when COLLECT =>
                        if in_valid = '1' then -- in_ready = 1 en este estado
                            memory_i(bin_count) <= in_i;
                            memory_q(bin_count) <= in_q;
                            if bin_count = 63 then
                                if in_last /= '1' then
                                    err_reg <= '1';
                                end if;
                                bin_count   <= 0;
                                pilot_count <= 0;
                                state       <= SEND_PILOTS;
                            else
                                if in_last = '1' then
                                    err_reg <= '1';
                                end if;
                                bin_count <= bin_count + 1;
                            end if;
                        end if;

                    when SEND_PILOTS =>
                        if out_ready = '1' then -- out_valid = 1
                            if pilot_count = 3 then
                                pilot_count <= 0;
                                data_count  <= 0;
                                state       <= SEND_DATA;
                            else
                                pilot_count <= pilot_count + 1;
                            end if;
                        end if;

                    when SEND_DATA =>
                        if out_ready = '1' then -- out_valid = 1
                            if data_count = 47 then
                                data_count <= 0;
                                if frame_count = G_NUM_FRAMES - 1 then
                                    frame_count <= G_NUM_FRAMES;
                                    state       <= FINISHED;
                                else
                                    frame_count <= frame_count + 1;
                                    state       <= COLLECT;
                                end if;
                            else
                                data_count <= data_count + 1;
                            end if;
                        end if;

                    when FINISHED =>
                        null;
                end case;
            end if;
        end if;
    end process;
end architecture;
