%% ANALISIS RX FFT + EXTRACTOR - version robusta para Vivado 2026.1
% No depende del archivo HEX para analizar pilotos, datos y constelacion.
% Solo calcula BER y MSE de imagen si encuentra la ROM de referencia exacta.
clear; clc; close all;

base = fileparts(fileparts(mfilename('fullpath')));
f_csv = fullfile(base, 'muestras_rx_subportadoras_vivado.csv');
assert(isfile(f_csv), 'Falta CSV: %s', f_csv);

%% 1. Validar exhaustivamente las 43 tramas y las posiciones (base cero)
D = readmatrix(f_csv);
assert(isequal(size(D), [2236 5]), ...
    'CSV inesperado: debe tener 2236 filas y columnas Trama,EsPiloto,Bin,I,Q.');
pilotos_bines = [12 26 38 52];
nulos_bines = [0:5 32 59:63];
datos_bines = setdiff(0:63, [pilotos_bines nulos_bines]);
assert(numel(datos_bines) == 48, 'Mapa de subportadoras incorrecto.');
for trama = 0:42
    filas = D(trama*52 + (1:52), :);
    assert(all(filas(:,1)==trama), 'Trama fuera de orden: %d', trama);
    assert(isequal(filas(:,2).', [ones(1,4), zeros(1,48)]), ...
        'Marcas de piloto incorrectas: trama %d', trama);
    assert(isequal(filas(:,3).', [pilotos_bines, datos_bines]), ...
        'Orden de bins incorrecto: trama %d', trama);
end

p = D(D(:,2)==1,4) + 1i*D(D(:,2)==1,5);
d = D(D(:,2)==0,4) + 1i*D(D(:,2)==0,5);
assert(numel(p)==172 && numel(d)==2064, 'Conteos de pilotos/datos incorrectos.');
fprintf('=== RX VIVADO: EXTRACTOR SUBPORTADORAS ===\n');
fprintf('43 tramas, 2752 bins de FFT originales\n');
fprintf('%d pilotos, %d datos, %d bins nulos descartados\n', ...
    numel(p), numel(d), 43*12);

%% 2. Fase estimada a partir de 4 pilotos por trama
% Se transmitio el piloto P=1+j. Con FFT/IFFT sin escalar, P_rec ~= 64*(1+j).
% Al multiplicar por conj(P_rec ideal), se elimina la fase propia del piloto.
fase_rad = zeros(43,1);
for t = 1:43
    p_t = p((t-1)*4+(1:4));
    fase_rad(t) = angle(sum(p_t .* conj(64*(1+1i))));
end
fprintf('Fase media estimada: %.6f rad (%.3f grados)\n', ...
    mean(fase_rad), mean(fase_rad)*180/pi);
fprintf('Rango de fase por trama: [%.6f, %.6f] rad\n', ...
    min(fase_rad), max(fase_rad));
fprintf('NOTA: Todavia NO se ha inyectado el canal de +0.35 rad en Vivado.\n');

%% 3. Decisor MATLAB 16-QAM, SIN compensacion de fase
% Gray: 00->-3; 01->-1; 10->+3; 11->+1.
% Quitar el factor 64 y DESCARTAR 16 simbolos de padding finales.
niveles = [-3 -1 3 1];
s = d(1:2048)/64;
[~, idx_i] = min(abs(real(s)-niveles), [], 2);
[~, idx_q] = min(abs(imag(s)-niveles), [], 2);
nibbles = uint8(4*(idx_i-1) + (idx_q-1));
bytes_rx = bitor(bitshift(nibbles(1:2:end),4), nibbles(2:2:end));
assert(numel(bytes_rx)==1024, 'No se recuperaron 1024 bytes.');
f_img_rx = fullfile(base, 'imagen_rx_demapeo_matlab.png');
imwrite(reshape(bytes_rx,[32 32]), f_img_rx);
writematrix(double(bytes_rx), fullfile(base,'bytes_rx_matlab.csv'));
fprintf('Demapeo MATLAB: 2048 simbolos -> 1024 bytes.\n');
fprintf('Imagen RX guardada en: %s\n', f_img_rx);

%% 4. Buscar la referencia HEX sin detener los calculos anteriores
posibles = {
    fullfile(base,'imagen_32x32.hex'), ...
    fullfile(base,'matlab','imagen_32x32.hex'), ...
    fullfile(pwd,'imagen_32x32.hex') ...
};
f_img = '';
for k=1:numel(posibles)
    if isfile(posibles{k})
        f_img=posibles{k};
        break;
    end
end
if isempty(f_img)
    coincidencias = dir(fullfile(base,'**','imagen_32x32.hex'));
    if ~isempty(coincidencias)
        f_img=fullfile(coincidencias(1).folder, coincidencias(1).name);
    end
end
if isempty(f_img)
    fprintf('\nNo encuentro imagen_32x32.hex; puedes seleccionarla manualmente.\n');
    [nombre,ruta] = uigetfile('*.hex', 'Localiza imagen_32x32.hex de la ROM TX',base);
    if ~isequal(nombre,0)
        f_img=fullfile(ruta,nombre);
    end
end

if ~isempty(f_img)
    fid=fopen(f_img,'r');
    assert(fid~=-1, 'No puedo abrir la ROM: %s', f_img);
    H=textscan(fid,'%s');
    fclose(fid);
    bytes_tx=uint8(hex2dec(H{1}));
    assert(numel(bytes_tx)==1024, ...
        'La referencia HEX debe tener 1024 bytes, uno por linea.');
    err_pix=nnz(bytes_rx~=bytes_tx);
    diferencias=bitxor(bytes_rx,bytes_tx);
    err_bits=0;
    for bit=1:8
        err_bits=err_bits+sum(bitget(diferencias,bit));
    end
    ber=double(err_bits)/8192;
    mse=mean((double(bytes_rx)-double(bytes_tx)).^2);
    fprintf('\n=== COMPARACION CON LA ROM ORIGINAL ===\n');
    fprintf('HEX original: %s\n',f_img);
    fprintf('Pixeles incorrectos: %d / 1024\n', err_pix);
    fprintf('BER: %.10g (%d/8192 bits)\n',ber,err_bits);
    fprintf('MSE imagen: %.8f\n',mse);
    fprintf('ATENCION: BER obtenido con decisor MATLAB, no con demapper VHDL.\n');
else
    fprintf('\nSIN REFERENCIA HEX: BER y MSE imagen NO evaluados.\n');
    fprintf('Los pilotos, datos, indices y la imagen RX si se han analizado.\n');
end

%% 5. Graficas
figure('Name','Constelacion RX 16-QAM (Vivado, decisor MATLAB)');
plot(real(s),imag(s),'.','MarkerSize',7);
axis equal; grid on;
xlabel('I = FFT/64');ylabel('Q = FFT/64');
title('Constelacion RX sin canal de fase: 2048 simbolos utiles');
figure('Name','Fase estimada de los pilotos');
plot(0:42,fase_rad,'o-');grid on;
xlabel('Trama OFDM');ylabel('Fase estimada [rad]');
title('Fase residual estimada con 4 pilotos por trama');
