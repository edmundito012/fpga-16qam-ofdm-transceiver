library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Canal sintetizable: rotacion de fase constante +0.35 rad.
-- I/Q: signed(23 downto 0), coeficientes Q1.15.
-- Misma aritmetica que la version original:
--   I' = sat24((I*30781 - Q*11236 + 16384) sra 15)
--   Q' = sat24((Q*30781 + I*11236 + 16384) sra 15)
-- Cinco etapas con valid/ready elastico, TLAST y drenaje de fin.
-- Este bloque modela un canal; NO sustituye al CORDIC del receptor.
entity ofdm_phase_channel is
    generic (G_NUM_FRAMES : positive := 43);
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
        done           : out std_logic;
        error_protocol : out std_logic
    );
end entity;

architecture RTL of ofdm_phase_channel is
    constant C_COS  : signed(15 downto 0) := to_signed(30781, 16);
    constant C_SIN  : signed(15 downto 0) := to_signed(11236, 16);
    constant C_HALF : signed(40 downto 0) := to_signed(16384, 41);
    constant C_MAX  : signed(40 downto 0) := to_signed(8388607, 41);
    constant C_MIN  : signed(40 downto 0) := to_signed(-8388608, 41);

    function sat24(x : signed(40 downto 0)) return signed is
    begin
        if x > C_MAX then
            return to_signed(8388607, 24);
        elsif x < C_MIN then
            return to_signed(-8388608, 24);
        else
            return resize(x, 24);
        end if;
    end function;

    -- ETAPA 0: captura de I y Q (aisla la RAM del CP de los DSP).
    signal s0_i, s0_q : signed(23 downto 0) := (others => '0');
    signal v0, last0  : std_logic := '0';

    -- ETAPA 1: cuatro productos signed 24 x signed 16 -> signed 40.
    signal p_ic, p_qs, p_qc, p_is : signed(39 downto 0) := (others => '0');
    signal v1, last1 : std_logic := '0';

    -- ETAPA 2: sumas/restas con 41 bits, sin perder signo.
    signal a_i, a_q : signed(40 downto 0) := (others => '0');
    signal v2, last2 : std_logic := '0';

    -- ETAPA 3: redondeo exactamente igual que en la funcion original.
    signal r_i, r_q : signed(40 downto 0) := (others => '0');
    signal v3, last3 : std_logic := '0';

    -- ETAPA 4: saturacion y salida AXI.
    signal o_i, o_q : signed(23 downto 0) := (others => '0');
    signal v4, last4 : std_logic := '0';

    -- rN=1 si la etapa N puede recibir un nuevo elemento este ciclo.
    signal r0, r1, r2, r3, r4 : std_logic;
    signal finished, err_reg : std_logic := '0';
    signal pos    : natural range 0 to 79 := 0;
    signal frames : natural range 0 to G_NUM_FRAMES := 0;
begin
    r4 <= '1' when (v4 = '0' or out_ready = '1') else '0';
    r3 <= '1' when (v3 = '0' or r4 = '1') else '0';
    r2 <= '1' when (v2 = '0' or r3 = '1') else '0';
    r1 <= '1' when (v1 = '0' or r2 = '1') else '0';
    r0 <= '1' when (v0 = '0' or r1 = '1') else '0';

    in_ready       <= r0 when finished = '0' else '0';
    out_i          <= o_i;
    out_q          <= o_q;
    out_valid      <= v4;
    out_last       <= last4 when v4 = '1' else '0';
    done           <= '1' when finished = '1' and
                               v0 = '0' and v1 = '0' and v2 = '0' and
                               v3 = '0' and v4 = '0' else '0';
    error_protocol <= err_reg;

    process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                s0_i <= (others => '0');
                s0_q <= (others => '0');
                p_ic <= (others => '0');
                p_qs <= (others => '0');
                p_qc <= (others => '0');
                p_is <= (others => '0');
                a_i <= (others => '0');
                a_q <= (others => '0');
                r_i <= (others => '0');
                r_q <= (others => '0');
                o_i <= (others => '0');
                o_q <= (others => '0');
                v0 <= '0'; v1 <= '0'; v2 <= '0'; v3 <= '0'; v4 <= '0';
                last0 <= '0'; last1 <= '0'; last2 <= '0';
                last3 <= '0'; last4 <= '0';
                finished <= '0';
                err_reg <= '0';
                pos <= 0;
                frames <= 0;
            else
                -- Actualizar primero conceptualmente la ultima etapa.
                -- Las asignaciones de senal VHDL leen valores anteriores,
                -- por lo que las cinco etapas avanzan sin mezclar tramas.
                if r4 = '1' then
                    v4 <= v3;
                    if v3 = '1' then
                        o_i <= sat24(r_i);
                        o_q <= sat24(r_q);
                        last4 <= last3;
                    else
                        last4 <= '0';
                    end if;
                end if;

                if r3 = '1' then
                    v3 <= v2;
                    if v2 = '1' then
                        r_i <= shift_right(a_i + C_HALF, 15);
                        r_q <= shift_right(a_q + C_HALF, 15);
                        last3 <= last2;
                    else
                        last3 <= '0';
                    end if;
                end if;

                if r2 = '1' then
                    v2 <= v1;
                    if v1 = '1' then
                        a_i <= resize(p_ic, 41) - resize(p_qs, 41);
                        a_q <= resize(p_qc, 41) + resize(p_is, 41);
                        last2 <= last1;
                    else
                        last2 <= '0';
                    end if;
                end if;

                if r1 = '1' then
                    v1 <= v0;
                    if v0 = '1' then
                        p_ic <= s0_i * C_COS;
                        p_qs <= s0_q * C_SIN;
                        p_qc <= s0_q * C_COS;
                        p_is <= s0_i * C_SIN;
                        last1 <= last0;
                    else
                        last1 <= '0';
                    end if;
                end if;

                if r0 = '1' then
                    if finished = '0' then
                        v0 <= in_valid;
                        if in_valid = '1' then
                            s0_i <= in_i;
                            s0_q <= in_q;
                            last0 <= in_last;

                            -- Cuenta exclusivamente transferencias aceptadas.
                            if pos = 79 then
                                if in_last /= '1' then
                                    err_reg <= '1';
                                end if;
                                pos <= 0;
                                frames <= frames + 1;
                                if frames = G_NUM_FRAMES - 1 then
                                    finished <= '1';
                                end if;
                            else
                                if in_last /= '0' then
                                    err_reg <= '1';
                                end if;
                                pos <= pos + 1;
                            end if;
                        else
                            last0 <= '0';
                        end if;
                    else
                        -- No aceptar nuevas entradas, pero drenar la tuberia.
                        v0 <= '0';
                        last0 <= '0';
                    end if;
                end if;
            end if;
        end if;
    end process;
end architecture;
