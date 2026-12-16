library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Une dos nibbles Gray ya decididos en un byte:
-- primer nibble = bits [7:4], segundo = bits [3:0].
-- TLAST de entrada solo en el ultimo nibble UTIL.
entity nibbles_to_bytes is
    generic (G_NUM_BYTES : positive := 1024);
    port (
        clk            : in  std_logic;
        rst            : in  std_logic;
        in_nibble      : in  std_logic_vector(3 downto 0);
        in_valid       : in  std_logic;
        in_ready       : out std_logic;
        in_last        : in  std_logic;
        out_byte       : out std_logic_vector(7 downto 0);
        out_valid      : out std_logic;
        out_ready      : in  std_logic;
        out_last       : out std_logic;
        done           : out std_logic;
        error_protocol : out std_logic
    );
end entity;

architecture RTL of nibbles_to_bytes is
    signal high_nibble : std_logic_vector(3 downto 0) := (others => '0');
    signal have_high   : std_logic := '0';
    signal byte_reg    : std_logic_vector(7 downto 0) := (others => '0');
    signal valid_reg   : std_logic := '0';
    signal last_reg    : std_logic := '0';
    signal byte_count  : natural range 0 to G_NUM_BYTES := 0;
    signal finished    : std_logic := '0';
    signal err_reg     : std_logic := '0';
    signal ready_int   : std_logic;
begin
    ready_int <= '1' when finished = '0' and (valid_reg = '0' or out_ready = '1')
                 else '0';
    in_ready  <= ready_int;
    out_byte  <= byte_reg;
    out_valid <= valid_reg;
    out_last  <= last_reg;
    done      <= '1' when finished = '1' and valid_reg = '0' else '0';
    error_protocol <= err_reg;

    process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                high_nibble <= (others => '0');
                have_high <= '0';
                byte_reg <= (others => '0');
                valid_reg <= '0';
                last_reg <= '0';
                byte_count <= 0;
                finished <= '0';
                err_reg <= '0';
            else
                if valid_reg = '1' and out_ready = '1' then
                    valid_reg <= '0';
                    last_reg <= '0';
                end if;
                if in_valid = '1' and ready_int = '1' then
                    if have_high = '0' then
                        high_nibble <= in_nibble;
                        have_high <= '1';
                        if in_last = '1' then
                            err_reg <= '1';
                        end if;
                    else
                        byte_reg <= high_nibble & in_nibble;
                        valid_reg <= '1';
                        have_high <= '0';
                        if byte_count = G_NUM_BYTES - 1 then
                            last_reg <= '1';
                            if in_last /= '1' then
                                err_reg <= '1';
                            end if;
                            finished <= '1';
                        else
                            last_reg <= '0';
                            if in_last /= '0' then
                                err_reg <= '1';
                            end if;
                        end if;
                        byte_count <= byte_count + 1;
                    end if;
                end if;
            end if;
        end if;
    end process;
end architecture;
