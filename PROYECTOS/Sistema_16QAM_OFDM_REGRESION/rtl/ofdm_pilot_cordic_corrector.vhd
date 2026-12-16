library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Receptor OFDM: estima fase a partir de 4 pilotos 1+j y la compensa
-- mediante CORDIC VECTORING + CORDIC ROTATION. Entrada por trama:
-- 4 pilotos, 48 datos, TLAST en el dato 48. Todos en amplitud FFT/64.
-- Internamente se opera sobre muestras *64, sin divisiones.
-- ANGLE: Q16 (radianes * 65536), 17 iteraciones.
-- Interfaz AXI-stream con backpressure; almacena 52 muestras por trama.
entity ofdm_pilot_cordic_corrector is
    generic (G_NUM_FRAMES : positive := 43);
    port (
        clk             : in  std_logic;
        rst             : in  std_logic;
        in_i            : in  signed(23 downto 0);
        in_q            : in  signed(23 downto 0);
        in_valid        : in  std_logic;
        in_ready        : out std_logic;
        in_last         : in  std_logic;
        in_is_pilot     : in  std_logic;
        out_i           : out signed(23 downto 0);
        out_q           : out signed(23 downto 0);
        out_valid       : out std_logic;
        out_ready       : in  std_logic;
        out_last        : out std_logic;
        out_is_pilot    : out std_logic;
        phase_q16       : out signed(31 downto 0);
        phase_valid     : out std_logic;
        done            : out std_logic;
        error_protocol  : out std_logic
    );
end entity;

architecture RTL of ofdm_pilot_cordic_corrector is
    constant C_ITER : integer := 17;
    -- atan(2^-k) en radianes Q16, k=0..16
    type atan_t is array (0 to C_ITER-1) of integer;
    constant ATAN_Q16 : atan_t :=
        (51472, 30386, 16055, 8150, 4091, 2047, 1024, 512,
         256, 128, 64, 32, 16, 8, 4, 2, 1);
    -- CORDIC de 17 iteraciones: prescalado aproximado 1/K=0.6072529,
    -- expresado como 19898 / 32768 (Q1.15).
    constant K_INV_Q15 : signed(15 downto 0) := to_signed(19898,16);
    type samples_t is array (0 to 51) of signed(23 downto 0);
    type state_t is (COLLECT, VECTOR_INIT, VECTOR_STEP,
                     ROTATE_INIT, ROTATE_STEP, PRESENT, WAIT_TRANSFER,
                     NEXT_FRAME, FINISHED);
    signal state : state_t := COLLECT;
    signal buffer_i, buffer_q : samples_t := (others=>(others=>'0'));
    signal write_index : natural range 0 to 52 := 0;
    signal read_index  : natural range 0 to 51 := 0;
    signal frame_index : natural range 0 to G_NUM_FRAMES := 0;
    signal pilot_sum_i, pilot_sum_q : signed(31 downto 0) := (others=>'0');
    signal x, y : signed(47 downto 0) := (others=>'0');
    signal z : signed(31 downto 0) := (others=>'0');
    signal phase_reg : signed(31 downto 0) := (others=>'0');
    signal iteration : natural range 0 to C_ITER-1 := 0;
    signal oi, oq : signed(23 downto 0) := (others=>'0');
    signal ov, ol, op : std_logic := '0';
    signal pvalid, err : std_logic := '0';
    signal ready_int : std_logic;

    function sat24(v : signed(47 downto 0)) return signed is
    begin
        if v > to_signed(8388607,48) then
            return to_signed(8388607,24);
        elsif v < to_signed(-8388608,48) then
            return to_signed(-8388608,24);
        else
            return resize(v,24);
        end if;
    end function;
begin
    ready_int <= '1' when state=COLLECT else '0';
    in_ready <= ready_int;
    out_i <= oi;
    out_q <= oq;
    out_valid <= ov;
    out_last <= ol;
    out_is_pilot <= op;
    phase_q16 <= phase_reg;
    phase_valid <= pvalid;
    error_protocol <= err;
    done <= '1' when state=FINISHED else '0';

    process(clk)
        variable pi, pq : signed(31 downto 0);
        variable xx, yy : signed(47 downto 0);
        variable mult_i, mult_q : signed(39 downto 0);
    begin
        if rising_edge(clk) then
            if rst='1' then
                state <= COLLECT;
                write_index <= 0;
                read_index <= 0;
                frame_index <= 0;
                pilot_sum_i <= (others=>'0');
                pilot_sum_q <= (others=>'0');
                x <= (others=>'0'); y <= (others=>'0');
                z <= (others=>'0'); phase_reg <= (others=>'0');
                iteration <= 0;
                oi <= (others=>'0'); oq <= (others=>'0');
                ov <= '0'; ol <= '0'; op <= '0';
                pvalid <= '0'; err <= '0';
            else
                pvalid <= '0';
                case state is
                    when COLLECT =>
                        if in_valid='1' and ready_int='1' then
                            buffer_i(write_index) <= in_i;
                            buffer_q(write_index) <= in_q;
                            if write_index < 4 then
                                if in_is_pilot/='1' then err<='1'; end if;
                                pilot_sum_i <= pilot_sum_i + resize(in_i,32);
                                pilot_sum_q <= pilot_sum_q + resize(in_q,32);
                            else
                                if in_is_pilot/='0' then err<='1'; end if;
                            end if;
                            if write_index=51 then
                                if in_last/='1' then err<='1'; end if;
                                state <= VECTOR_INIT;
                            else
                                if in_last/='0' then err<='1'; end if;
                                write_index <= write_index+1;
                            end if;
                        end if;

                    when VECTOR_INIT =>
                        -- Piloto conocido 1+j: (I+jQ)*(1-j)
                        -- x=I+Q, y=Q-I, angle=atan2(y,x).
                        -- Escala *4096 para precision en los desplazamientos.
                        xx := resize(pilot_sum_i,48) + resize(pilot_sum_q,48);
                        yy := resize(pilot_sum_q,48) - resize(pilot_sum_i,48);
                        if xx = to_signed(0,48) and yy = to_signed(0,48) then
                            err <= '1';
                        end if;
                        x <= shift_left(xx,12);
                        y <= shift_left(yy,12);
                        z <= (others=>'0');
                        iteration <= 0;
                        state <= VECTOR_STEP;

                    when VECTOR_STEP =>
                        -- CORDIC vectoring: lleva y hacia cero y acumula angulo.
                        if y >= to_signed(0,48) then
                            x <= x + shift_right(y,iteration);
                            y <= y - shift_right(x,iteration);
                            z <= z + to_signed(ATAN_Q16(iteration),32);
                        else
                            x <= x - shift_right(y,iteration);
                            y <= y + shift_right(x,iteration);
                            z <= z - to_signed(ATAN_Q16(iteration),32);
                        end if;
                        if iteration=C_ITER-1 then
                            state <= ROTATE_INIT;
                            -- El resultado de z se registra en el proximo estado.
                        else
                            iteration <= iteration+1;
                        end if;

                    when ROTATE_INIT =>
                        if read_index=0 then
                            phase_reg <= z;
                            pvalid <= '1';
                        end if;
                        -- Prescalado para anular la ganancia del CORDIC.
                        mult_i := buffer_i(read_index) * K_INV_Q15;
                        mult_q := buffer_q(read_index) * K_INV_Q15;
                        x <= resize(shift_right(mult_i,15),48);
                        y <= resize(shift_right(mult_q,15),48);
                        z <= -phase_reg;
                        -- Para el primer simbolo, phase_reg aun se actualiza.
                        if read_index=0 then z <= -z; end if;
                        iteration <= 0;
                        state <= ROTATE_STEP;

                    when ROTATE_STEP =>
                        -- CORDIC rotation con angulo -fase_estimada.
                        if z >= to_signed(0,32) then
                            x <= x - shift_right(y,iteration);
                            y <= y + shift_right(x,iteration);
                            z <= z - to_signed(ATAN_Q16(iteration),32);
                        else
                            x <= x + shift_right(y,iteration);
                            y <= y - shift_right(x,iteration);
                            z <= z + to_signed(ATAN_Q16(iteration),32);
                        end if;
                        if iteration=C_ITER-1 then
                            state <= PRESENT;
                        else
                            iteration <= iteration+1;
                        end if;

                    when PRESENT =>
                        oi <= sat24(x);
                        oq <= sat24(y);
                        if read_index < 4 then op <= '1'; else op <= '0'; end if;
                        if read_index=51 then ol <= '1'; else ol <= '0'; end if;
                        ov <= '1';
                        state <= WAIT_TRANSFER;

                    when WAIT_TRANSFER =>
                        if ov='1' and out_ready='1' then
                            ov <= '0';
                            ol <= '0';
                            if read_index=51 then
                                state <= NEXT_FRAME;
                            else
                                read_index <= read_index+1;
                                state <= ROTATE_INIT;
                            end if;
                        end if;

                    when NEXT_FRAME =>
                        if frame_index=G_NUM_FRAMES-1 then
                            state <= FINISHED;
                            frame_index <= G_NUM_FRAMES;
                        else
                            frame_index <= frame_index+1;
                            write_index <= 0;
                            read_index <= 0;
                            pilot_sum_i <= (others=>'0');
                            pilot_sum_q <= (others=>'0');
                            state <= COLLECT;
                        end if;

                    when FINISHED =>
                        null;
                end case;
            end if;
        end if;
    end process;
end architecture;
