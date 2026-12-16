%% ENTREGABLE 1 - T8: AWGN sobre muestras REALES exportadas por Vivado.
% Solo requiere MATLAB base (sin Communications Toolbox ni awgn()).
% Toma canal_phase_035_vivado.csv: Trama,Pos,I,Q (fase +0.35 ya aplicada).
% Genera seis CSV de 3440 muestras y una referencia MATLAB BER/SNR.
clear; clc; close all;

base = fileparts(fileparts(mfilename('fullpath')));
f_canal = fullfile(base, 'canal_phase_035_vivado.csv');
f_hex = fullfile(base, 'matlab', 'imagen_32x32.hex');
if ~isfile(f_hex)
    f_hex = fullfile(base, 'imagen_32x32.hex');
end
assert(isfile(f_canal), 'Falta el CSV del canal: %s', f_canal);
assert(isfile(f_hex), 'Falta la ROM original: %s', f_hex);

m = readmatrix(f_canal);
m = m(all(isfinite(m), 2), :); % elimina posible cabecera leida como NaN
assert(size(m,2)>=2, 'CSV sin dos columnas I/Q');
raw_iq = double(m(:,end-1:end)); % compatibilidad con Trama,Pos,I,Q
assert(isequal(size(raw_iq),[3440 2]), 'Se esperan 3440 muestras I/Q');
assert(all(raw_iq(:)>=-8388608 & raw_iq(:)<=8388607), 'Muestras fuera de signed 24 bits');
x = complex(raw_iq(:,1),raw_iq(:,2));

fid = fopen(f_hex,'rt');
assert(fid>0, 'No se pudo abrir el HEX');
tok = textscan(fid,'%s'); fclose(fid);
bytes_ref = uint8(hex2dec(tok{1}));
bytes_ref = bytes_ref(:);
assert(numel(bytes_ref)==1024,'El HEX debe tener 1024 bytes');

N = 64; L = 16; TRAMAS = 43; KDAT = 48;
pilotos = [13 27 39 53]; % MATLAB 1..64, orden fftshift
nulas = [1:6 33 60:64];
datos = setdiff(1:N, [pilotos nulas]);
assert(numel(datos)==KDAT,'Asignacion de portadoras incorrecta');

snrs = [5 10 15 20 25 30];
P = mean(abs(x).^2);
assert(P>0,'Potencia de entrada nula');
resultados = zeros(numel(snrs),7);

for z=1:numel(snrs)
    snr = snrs(z);
    rng(20261104 + snr, 'twister');
    sigma = sqrt(P / (2*10^(snr/10))); % AWGN complejo, SNR medida
    ruido = sigma*(randn(size(x))+1j*randn(size(x)));
    y = x + ruido; % NO rotar otra vez: el CSV YA tiene +0.35 rad
    iq = round([real(y), imag(y)]);
    iq = min(max(iq,-8388608),8388607); % saturacion signed(23 downto 0)
    yc = complex(iq(:,1),iq(:,2));
    snr_real = 10*log10(P/mean(abs(yc-x).^2));

    % 3440 filas + cabecera: lector TEXTIO del testbench VHDL.
    f_out = fullfile(base,sprintf('t8_awgn_%02d.csv',snr));
    fid = fopen(f_out,'wt');
    assert(fid>0,'No se pudo crear %s',f_out);
    fprintf(fid,'I,Q\n');
    fprintf(fid,'%d,%d\n',iq.');
    fclose(fid);

    % RX de referencia MATLAB, compatible con IFFT sin escalado de Xilinx.
    % fft(raw_ifft)/64 -> constelacion 16-QAM de niveles +/-1 y +/-3.
    simbolos = complex(zeros(TRAMAS*KDAT,1));
    fases = zeros(TRAMAS,1);
    for t=1:TRAMAS
        muestras = yc((t-1)*80+(1:80));
        sin_cp = muestras(L+1:end);
        Y = fftshift(fft(sin_cp))/N;
        fases(t) = angle(sum(Y(pilotos)*conj(1+1j)));
        Ycorr = Y*exp(-1j*fases(t));
        simbolos((t-1)*KDAT+(1:KDAT)) = Ycorr(datos);
    end
    simbolos = simbolos(1:2048); % 16 simbolos de padding descartados
    ibits = gray_axis(real(simbolos));
    qbits = gray_axis(imag(simbolos));
    nibbles = uint8(4*ibits + qbits);
    bytes_rx = bitor(bitshift(nibbles(1:2:end),4), nibbles(2:2:end));
    assert(numel(bytes_rx)==1024);
    xor_b = bitxor(bytes_rx, bytes_ref);
    errores_bits = 0;
    for b=1:8
        errores_bits=errores_bits+sum(bitget(xor_b,b));
    end
    errores_pix = nnz(bytes_rx~=bytes_ref);
    ber = errores_bits / 8192;
    mse = mean((double(bytes_rx)-double(bytes_ref)).^2);
    fase_media = angle(mean(exp(1j*fases)));
    resultados(z,:) = [snr snr_real errores_bits ber errores_pix mse fase_media];
    fprintf('SNR=%2d dB (medido %.2f): bits=%4d BER=%.6g, pix=%d, fase=%.4f rad\n', ...
        snr,snr_real,errores_bits,ber,errores_pix,fase_media);
end

T = array2table(resultados, 'VariableNames', ...
    {'SNR_objetivo_dB','SNR_medido_dB','Bits_errados_MATLAB', ...
     'BER_MATLAB','Pixeles_errados_MATLAB','MSE_MATLAB','Fase_media_rad'});
writetable(T, fullfile(base,'t8_resumen_matlab.csv'));

fig=figure('Color','w','Visible','off');
semilogy(T.SNR_objetivo_dB, max(T.BER_MATLAB,1/8192),'-o','LineWidth',1.4);
grid on; xlabel('SNR objetivo (dB)'); ylabel('BER de referencia MATLAB');
title('T8: robustez 16-QAM-OFDM, canal +0.35 rad y AWGN');
text(0.04,0.08,'Los puntos BER=0 se dibujan en 1/8192 para usar escala log', ...
    'Units','normalized','FontSize',9);
saveas(fig,fullfile(base,'t8_ber_matlab.png')); close(fig);

fprintf('\nGENERACION T8 FINALIZADA.\n');
fprintf('6 CSV con 3440 muestras + cabecera cada uno: t8_awgn_05..30.csv\n');
fprintf('Resumen: %s\n',fullfile(base,'t8_resumen_matlab.csv'));
fprintf('IMPORTANTE: BER_MATLAB es una referencia, NO BER medida en VHDL.\n');

function g=gray_axis(v)
% Niveles Gray usados en TX: -3=00, -1=01, +1=11, +3=10.
    g = zeros(size(v));
    g(v>=-2 & v<0)=1;
    g(v>=0 & v<2)=3;
    g(v>=2)=2;
end
