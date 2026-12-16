
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use STD.ENV.ALL;

use work.rom_image_data_pkg.all;

entity tb_rom_fifo_qam_ofdm_top is
end tb_rom_fifo_qam_ofdm_top;

architecture Behavioral of tb_rom_fifo_qam_ofdm_top is

    constant ROM_HALF  : time := 8929 ps;
    constant PROC_HALF : time := 2358 ps;

    signal clk_rom  : std_logic := '0';
    signal clk_proc : std_logic := '0';
    signal rst      : std_logic := '1';

    signal subcarrier_ready : std_logic := '0';

    signal subcarrier_i     : signed(3 downto 0);
    signal subcarrier_q     : signed(3 downto 0);
    signal subcarrier_index : unsigned(5 downto 0);
    signal subcarrier_valid : std_logic;

    signal frame_last  : std_logic;
    signal packet_last : std_logic;

    signal tx_done        : std_logic;
    signal fifo_overflow  : std_logic;
    signal fifo_underflow : std_logic;

    signal recibidos : integer := 0;
    signal tramas    : integer := 0;
    signal errores   : integer := 0;

    function is_null(k : integer) return boolean is
    begin
        return k <= 5 or k = 32 or k >= 59;
    end function;

    function is_pilot(k : integer) return boolean is
    begin
        return k = 12 or k = 26 or k = 38 or k = 52;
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

    -- Nibble Gray 16-QAM:
    -- 00 -> -3, 01 -> -1, 11 -> +1, 10 -> +3
    function gray_level(b : std_logic_vector(1 downto 0))
        return integer is
    begin
        case b is
            when "00" => return -3;
            when "01" => return -1;
            when "11" => return  1;
            when "10" => return  3;
            when others => return 0;
        end case;
    end function;

    function expected_i(n : integer) return integer is
        variable byte_idx : integer;
        variable b        : std_logic_vector(7 downto 0);
        variable nib      : std_logic_vector(3 downto 0);
    begin
        byte_idx := n / 2;
        b := IMAGE_ROM(byte_idx);

        if n mod 2 = 0 then
            nib := b(7 downto 4);
        else
            nib := b(3 downto 0);
        end if;

        return gray_level(nib(3 downto 2));
    end function;

    function expected_q(n : integer) return integer is
        variable byte_idx : integer;
        variable b        : std_logic_vector(7 downto 0);
        variable nib      : std_logic_vector(3 downto 0);
    begin
        byte_idx := n / 2;
        b := IMAGE_ROM(byte_idx);

        if n mod 2 = 0 then
            nib := b(7 downto 4);
        else
            nib := b(3 downto 0);
        end if;

        return gray_level(nib(1 downto 0));
    end function;

begin

    clk_rom  <= not clk_rom after ROM_HALF;
    clk_proc <= not clk_proc after PROC_HALF;

    DUT : entity work.rom_fifo_qam_ofdm_top
        port map (
            clk_rom          => clk_rom,
            clk_proc         => clk_proc,
            rst              => rst,

            subcarrier_ready => subcarrier_ready,

            subcarrier_i     => subcarrier_i,
            subcarrier_q     => subcarrier_q,
            subcarrier_index => subcarrier_index,
            subcarrier_valid => subcarrier_valid,

            frame_last       => frame_last,
            packet_last      => packet_last,

            tx_done          => tx_done,
            fifo_overflow    => fifo_overflow,
            fifo_underflow   => fifo_underflow
        );

    -- Pausas en la salida OFDM
    process(clk_proc)
        variable count : integer := 0;
    begin
        if falling_edge(clk_proc) then
            if rst = '1' then
                count := 0;
                subcarrier_ready <= '0';
            else
                count := count + 1;

                if count mod 13 < 9 then
                    subcarrier_ready <= '1';
                else
                    subcarrier_ready <= '0';
                end if;
            end if;
        end if;
    end process;

    -- Comprobador de cada subportadora
    process(clk_proc)
        variable k          : integer;
        variable f          : integer;
        variable p          : integer;
        variable global_idx : integer;
        variable ei         : integer;
        variable eq         : integer;
    begin
        if rising_edge(clk_proc) then

            if rst = '1' then
                recibidos <= 0;
                tramas <= 0;
                errores <= 0;

            elsif subcarrier_valid = '1' and
                  subcarrier_ready = '1' then

                assert recibidos < 2752
                    report "Se han recibido mas de 2752 posiciones"
                    severity failure;

                f := recibidos / 64;
                k := recibidos mod 64;

                assert to_integer(subcarrier_index) = k
                    report "Indice OFDM incorrecto"
                    severity failure;

                ei := 0;
                eq := 0;

                if is_pilot(k) then
                    ei := 1;
                    eq := 1;

                elsif not is_null(k) then
                    p := data_position(k);
                    global_idx := f * 48 + p;

                    if global_idx < 2048 then
                        ei := expected_i(global_idx);
                        eq := expected_q(global_idx);
                    end if;
                end if;

                if to_integer(subcarrier_i) /= ei or
                   to_integer(subcarrier_q) /= eq then

                    errores <= errores + 1;

                    report "ERROR EN SUBPORTADORA " &
                           integer'image(recibidos) &
                           " | I esperado=" & integer'image(ei) &
                           " I recibido=" &
                           integer'image(to_integer(subcarrier_i)) &
                           " | Q esperado=" & integer'image(eq) &
                           " Q recibido=" &
                           integer'image(to_integer(subcarrier_q))
                           severity error;
                end if;

                if k = 63 then
                    assert frame_last = '1'
                        report "Falta frame_last"
                        severity failure;

                    tramas <= tramas + 1;
                else
                    assert frame_last = '0'
                        report "frame_last adelantado"
                        severity failure;
                end if;

                if recibidos = 2751 then
                    assert packet_last = '1'
                        report "Falta packet_last"
                        severity failure;
                else
                    assert packet_last = '0'
                        report "packet_last adelantado"
                        severity failure;
                end if;

                recibidos <= recibidos + 1;
            end if;
        end if;
    end process;

    -- Control final
    process
    begin
        rst <= '1';
        wait for 200 ns;
        wait until falling_edge(clk_proc);
        rst <= '0';

        wait until recibidos = 2752 for 500 us;

        assert recibidos = 2752
            report "TIMEOUT: no llegaron todas las subportadoras"
            severity failure;

        assert tramas = 43
            report "Numero de tramas incorrecto"
            severity failure;

        assert errores = 0
            report "Errores al comparar con IMAGE_ROM"
            severity failure;

        assert tx_done = '1'
            report "La ROM no ha finalizado"
            severity failure;

        assert fifo_overflow = '0'
            report "Overflow en FIFO"
            severity failure;

        assert fifo_underflow = '0'
            report "Underflow en FIFO"
            severity failure;

        report "INTEGRACION ROM FIFO QAM OFDM SUPERADA"
            severity note;

        report "43 TRAMAS, 2752 SUBPORTADORAS CORRECTAS"
            severity note;

        report "2048 SIMBOLOS DE IMAGE_ROM, 16 PADDING"
            severity note;

        report "0 ERRORES, 0 OVERFLOW, 0 UNDERFLOW"
            severity note;

        stop;
        wait;
    end process;

end Behavioral;
