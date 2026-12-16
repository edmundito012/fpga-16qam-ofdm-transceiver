
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

library work;
use work.rom_image_data_pkg.all;

entity rom_imagen is
    port (
        clk      : in  std_logic;
        rst      : in  std_logic;
        en       : in  std_logic;
        addr     : in  std_logic_vector(9 downto 0);
        data_out : out std_logic_vector(7 downto 0);
        valid    : out std_logic
    );
end rom_imagen;

architecture Behavioral of rom_imagen is
begin

    process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                data_out <= (others => '0');
                valid <= '0';

            elsif en = '1' then
                data_out <= IMAGE_ROM(
                    to_integer(unsigned(addr))
                );
                valid <= '1';

            else
                valid <= '0';
            end if;
        end if;
    end process;

end Behavioral;
