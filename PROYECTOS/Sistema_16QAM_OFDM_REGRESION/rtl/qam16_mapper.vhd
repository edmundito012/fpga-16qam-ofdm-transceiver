
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity qam16_mapper is
    port (
        clk          : in  std_logic;
        rst          : in  std_logic;

        nibble_in    : in  std_logic_vector(3 downto 0);
        nibble_valid : in  std_logic;
        nibble_ready : out std_logic;

        i_out        : out signed(3 downto 0);
        q_out        : out signed(3 downto 0);
        symbol_valid : out std_logic;
        symbol_ready : in  std_logic
    );
end qam16_mapper;

architecture Behavioral of qam16_mapper is

    signal i_reg : signed(3 downto 0) := (others => '0');
    signal q_reg : signed(3 downto 0) := (others => '0');
    signal valid_reg : std_logic := '0';

    function gray_level(bits : std_logic_vector(1 downto 0))
        return signed is
    begin
        case bits is
            when "00" => return to_signed(-3, 4);
            when "01" => return to_signed(-1, 4);
            when "11" => return to_signed( 1, 4);
            when "10" => return to_signed( 3, 4);
            when others => return to_signed(0, 4);
        end case;
    end function;

begin

    -- Puede aceptar otro nibble cuando el registro
    -- está libre o cuando el símbolo actual se consume.
    nibble_ready <= '1' when rst = '0' and
                    (valid_reg = '0' or symbol_ready = '1')
                    else '0';

    i_out <= i_reg;
    q_out <= q_reg;
    symbol_valid <= valid_reg;

    process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                i_reg <= (others => '0');
                q_reg <= (others => '0');
                valid_reg <= '0';

            elsif valid_reg = '0' or symbol_ready = '1' then

                if nibble_valid = '1' then
                    i_reg <= gray_level(nibble_in(3 downto 2));
                    q_reg <= gray_level(nibble_in(1 downto 0));
                    valid_reg <= '1';
                else
                    valid_reg <= '0';
                end if;

            end if;
        end if;
    end process;

end Behavioral;
