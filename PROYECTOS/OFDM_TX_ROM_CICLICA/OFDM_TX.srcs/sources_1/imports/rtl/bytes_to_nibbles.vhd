
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity bytes_to_nibbles is
    port (
        clk         : in  std_logic;
        rst         : in  std_logic;

        byte_in     : in  std_logic_vector(7 downto 0);
        byte_valid  : in  std_logic;
        byte_ready  : out std_logic;

        nibble_out  : out std_logic_vector(3 downto 0);
        nibble_valid: out std_logic;
        nibble_ready: in  std_logic
    );
end bytes_to_nibbles;

architecture Behavioral of bytes_to_nibbles is

    type state_t is (WAIT_BYTE, SEND_HIGH, SEND_LOW);
    signal state : state_t := WAIT_BYTE;

    signal byte_reg : std_logic_vector(7 downto 0)
        := (others => '0');

begin

    -- Solo aceptamos otro byte cuando no hay
    -- ninguno pendiente de convertir.
    byte_ready <= '1' when state = WAIT_BYTE
                  and rst = '0'
                  else '0';

    nibble_valid <= '1' when state = SEND_HIGH
                         or state = SEND_LOW
                    else '0';

    nibble_out <= byte_reg(7 downto 4)
                  when state = SEND_HIGH
                  else byte_reg(3 downto 0);

    process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                state <= WAIT_BYTE;
                byte_reg <= (others => '0');

            else
                case state is

                    when WAIT_BYTE =>
                        if byte_valid = '1' then
                            byte_reg <= byte_in;
                            state <= SEND_HIGH;
                        end if;

                    when SEND_HIGH =>
                        if nibble_ready = '1' then
                            state <= SEND_LOW;
                        end if;

                    when SEND_LOW =>
                        if nibble_ready = '1' then
                            state <= WAIT_BYTE;
                        end if;

                    when others =>
                        state <= WAIT_BYTE;

                end case;
            end if;
        end if;
    end process;

end Behavioral;
