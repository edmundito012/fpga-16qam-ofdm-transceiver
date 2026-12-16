library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Demapper Gray 16-QAM para los datos salidos del extractor OFDM.
-- Entrada por trama: 4 pilotos y despues 48 datos, con TLAST en el dato 48.
-- 43 tramas x 48 = 2064 datos; solo 2048 contienen imagen.
-- Los 16 ultimos se consumen, pero NO producen nibbles.
-- Con FFT e IFFT sin escalado, los niveles esperados son +/-64, +/-192.
-- VALID/READY: una transferencia tiene lugar en flanco con ambos a '1'.
entity qam16_demapper is
    generic (
        G_NUM_FRAMES       : positive := 43;
        G_NUM_USEFUL_QAM   : positive := 2048
    );
    port (
        clk            : in  std_logic;
        rst            : in  std_logic;
        in_i           : in  signed(23 downto 0);
        in_q           : in  signed(23 downto 0);
        in_valid       : in  std_logic;
        in_ready       : out std_logic;
        in_last        : in  std_logic;
        in_is_pilot    : in  std_logic;
        nibble_out     : out std_logic_vector(3 downto 0);
        nibble_valid   : out std_logic;
        nibble_ready   : in  std_logic;
        nibble_last    : out std_logic; -- ultimo nibble UTIL, no fin de trama
        done           : out std_logic;
        error_protocol : out std_logic
    );
end entity;

architecture RTL of qam16_demapper is
    -- Nivel / Gray (2 bits): -3=00, -1=01, +1=11, +3=10.
    -- Limites de decision en punto fijo: -128, 0, +128.
    function decide_gray(x : signed(23 downto 0)) return std_logic_vector is
    begin
        if x < to_signed(-128, 24) then
            return "00";
        elsif x < to_signed(0, 24) then
            return "01";
        elsif x < to_signed(128, 24) then
            return "11";
        else
            return "10";
        end if;
    end function;

    signal position       : natural range 0 to 51 := 0;
    signal frame_count    : natural range 0 to G_NUM_FRAMES := 0;
    signal data_count     : natural range 0 to G_NUM_FRAMES*48 := 0;
    signal finished       : std_logic := '0';
    signal err_reg        : std_logic := '0';
    signal v_reg          : std_logic := '0';
    signal last_reg       : std_logic := '0';
    signal nibble_reg     : std_logic_vector(3 downto 0) := (others => '0');
    signal ready_int      : std_logic;
begin
    assert G_NUM_USEFUL_QAM <= G_NUM_FRAMES * 48
        report "qam16_demapper: mas simbolos utiles que posiciones OFDM" severity failure;
    assert (G_NUM_USEFUL_QAM mod 2) = 0
        report "qam16_demapper: cantidad util debe ser par (dos nibbles por byte)"
        severity failure;

    ready_int    <= '1' when finished = '0' and (v_reg = '0' or nibble_ready = '1')
                    else '0';
    in_ready     <= ready_int;
    nibble_out   <= nibble_reg;
    nibble_valid <= v_reg;
    nibble_last  <= last_reg;
    done         <= '1' when finished = '1' and v_reg = '0' else '0';
    error_protocol <= err_reg;

    process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                position    <= 0;
                frame_count <= 0;
                data_count  <= 0;
                finished    <= '0';
                err_reg     <= '0';
                v_reg       <= '0';
                last_reg    <= '0';
                nibble_reg  <= (others => '0');
            else
                if v_reg = '1' and nibble_ready = '1' then
                    v_reg <= '0';
                    last_reg <= '0';
                end if;

                if in_valid = '1' and ready_int = '1' then
                    if position < 4 then
                        if in_is_pilot /= '1' or in_last /= '0' then
                            err_reg <= '1';
                        end if;
                    else
                        if in_is_pilot /= '0' then
                            err_reg <= '1';
                        end if;
                        if data_count < G_NUM_USEFUL_QAM then
                            nibble_reg <= decide_gray(in_i) & decide_gray(in_q);
                            v_reg <= '1';
                            if data_count = G_NUM_USEFUL_QAM - 1 then
                                last_reg <= '1';
                            else
                                last_reg <= '0';
                            end if;
                        end if;
                        data_count <= data_count + 1;
                    end if;

                    if position = 51 then
                        if in_last /= '1' then
                            err_reg <= '1';
                        end if;
                        position <= 0;
                        if frame_count = G_NUM_FRAMES - 1 then
                            frame_count <= G_NUM_FRAMES;
                            finished <= '1';
                        else
                            frame_count <= frame_count + 1;
                        end if;
                    else
                        if in_last /= '0' then
                            err_reg <= '1';
                        end if;
                        position <= position + 1;
                    end if;
                end if;
            end if;
        end if;
    end process;
end architecture;
