
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity ofdm_frame_builder is
    port (
        clk              : in  std_logic;
        rst              : in  std_logic;

        -- Entrada desde el mapeador 16-QAM
        symbol_i         : in  signed(3 downto 0);
        symbol_q         : in  signed(3 downto 0);
        symbol_valid     : in  std_logic;
        symbol_ready     : out std_logic;

        -- Salida hacia la futura IFFT
        subcarrier_i     : out signed(3 downto 0);
        subcarrier_q     : out signed(3 downto 0);
        subcarrier_index : out unsigned(5 downto 0);
        subcarrier_valid : out std_logic;
        subcarrier_ready : in  std_logic;

        frame_last       : out std_logic;
        packet_last      : out std_logic
    );
end ofdm_frame_builder;

architecture Behavioral of ofdm_frame_builder is

    type state_t is (COLLECT, EMIT);
    signal state : state_t := COLLECT;

    type iq_array_t is array (0 to 47) of signed(3 downto 0);

    signal buffer_i : iq_array_t := (others => (others => '0'));
    signal buffer_q : iq_array_t := (others => (others => '0'));

    signal collected    : integer range 0 to 48 := 0;
    signal emitted_idx  : integer range 0 to 63 := 0;
    signal total_input  : integer range 0 to 2048 := 0;
    signal frame_number : integer range 0 to 42 := 0;

    function is_null(k : integer) return boolean is
    begin
        return (k <= 5) or (k = 32) or (k >= 59);
    end function;

    function is_pilot(k : integer) return boolean is
    begin
        return (k = 12) or (k = 26) or
               (k = 38) or (k = 52);
    end function;

    function data_position(k : integer) return integer is
        variable n : integer := 0;
    begin
        for j in 0 to 63 loop
            if not is_null(j) and not is_pilot(j) then
                if j = k then
                    return n;
                end if;
                n := n + 1;
            end if;
        end loop;
        return 0;
    end function;

begin

    symbol_ready <= '1' when
        state = COLLECT and rst = '0' and
        total_input < 2048
        else '0';

    subcarrier_valid <= '1' when
        state = EMIT and rst = '0'
        else '0';

    subcarrier_index <= to_unsigned(emitted_idx, 6);

    frame_last <= '1' when
        state = EMIT and emitted_idx = 63 and rst = '0'
        else '0';

    packet_last <= '1' when
        state = EMIT and frame_number = 42 and
        emitted_idx = 63 and rst = '0'
        else '0';

    -- Seleccion de datos, pilotos y nulas
    process(state, emitted_idx, buffer_i, buffer_q)
        variable p : integer;
    begin
        subcarrier_i <= (others => '0');
        subcarrier_q <= (others => '0');

        if state = EMIT then

            if is_pilot(emitted_idx) then
                -- Piloto MATLAB: 1 + 1j
                subcarrier_i <= to_signed(1, 4);
                subcarrier_q <= to_signed(1, 4);

            elsif not is_null(emitted_idx) then
                p := data_position(emitted_idx);
                subcarrier_i <= buffer_i(p);
                subcarrier_q <= buffer_q(p);
            end if;

        end if;
    end process;

    -- Control de recogida y emision
    process(clk)
        variable next_total : integer;
    begin
        if rising_edge(clk) then

            if rst = '1' then
                state        <= COLLECT;
                collected    <= 0;
                emitted_idx  <= 0;
                total_input  <= 0;
                frame_number <= 0;
                buffer_i     <= (others => (others => '0'));
                buffer_q     <= (others => (others => '0'));

            else
                case state is

                    when COLLECT =>

                        if symbol_valid = '1' and
                           total_input < 2048 then

                            buffer_i(collected) <= symbol_i;
                            buffer_q(collected) <= symbol_q;

                            next_total := total_input + 1;
                            total_input <= next_total;

                            if collected = 47 or
                               next_total = 2048 then

                                -- Relleno de la ultima trama
                                if next_total = 2048 then
                                    for j in 0 to 47 loop
                                        if j > collected then
                                            buffer_i(j) <= (others => '0');
                                            buffer_q(j) <= (others => '0');
                                        end if;
                                    end loop;
                                end if;

                                collected <= 0;
                                emitted_idx <= 0;
                                state <= EMIT;

                            else
                                collected <= collected + 1;
                            end if;

                        end if;

                    when EMIT =>

                        if subcarrier_ready = '1' then

                            if emitted_idx = 63 then

                                if frame_number = 42 then
                                    -- Paquete completo.
                                    -- Se mantiene inactivo hasta reset.
                                    state <= COLLECT;
                                else
                                    frame_number <= frame_number + 1;
                                    state <= COLLECT;
                                end if;

                                emitted_idx <= 0;

                            else
                                emitted_idx <= emitted_idx + 1;
                            end if;

                        end if;

                end case;
            end if;
        end if;
    end process;

end Behavioral;
