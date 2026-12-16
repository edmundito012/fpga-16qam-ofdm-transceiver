library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Una etapa AXI elastic de un elemento, entre corrector y demapper.
-- Conserva en el mismo ciclo los campos I, Q, TLAST e IS_PILOT.
-- Cuando la salida esta bloqueada, mantiene todos los campos estables.
entity ofdm_rx_iq_pipeline is
    port (
        clk          : in  std_logic;
        rst          : in  std_logic;
        in_i         : in  signed(23 downto 0);
        in_q         : in  signed(23 downto 0);
        in_valid     : in  std_logic;
        in_ready     : out std_logic;
        in_last      : in  std_logic;
        in_is_pilot  : in  std_logic;
        out_i        : out signed(23 downto 0);
        out_q        : out signed(23 downto 0);
        out_valid    : out std_logic;
        out_ready    : in  std_logic;
        out_last     : out std_logic;
        out_is_pilot : out std_logic
    );
end entity;

architecture RTL of ofdm_rx_iq_pipeline is
    signal i_reg, q_reg : signed(23 downto 0) := (others => '0');
    signal v_reg, last_reg, pilot_reg : std_logic := '0';
    signal ready_int : std_logic;
begin
    ready_int <= '1' when v_reg = '0' or out_ready = '1' else '0';
    in_ready <= ready_int;

    out_i <= i_reg;
    out_q <= q_reg;
    out_valid <= v_reg;
    out_last <= last_reg when v_reg = '1' else '0';
    out_is_pilot <= pilot_reg when v_reg = '1' else '0';

    process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                i_reg <= (others => '0');
                q_reg <= (others => '0');
                v_reg <= '0';
                last_reg <= '0';
                pilot_reg <= '0';
            elsif ready_int = '1' then
                v_reg <= in_valid;
                if in_valid = '1' then
                    i_reg <= in_i;
                    q_reg <= in_q;
                    last_reg <= in_last;
                    pilot_reg <= in_is_pilot;
                end if;
            end if;
        end if;
    end process;
end architecture;
