%% EVIDENCIA RX: reconstruccion VHDL desde CSV, portable
% Este archivo y los dos CSV, y el HEX, se guardan en la MISMA carpeta.
% En MATLAB: ejecutar generar_imagenes_rx.m (sin cambiar ninguna ruta).
clear; clc; close all;
base = fileparts(mfilename('fullpath'));
if isempty(base), base = pwd; end

f = fopen(fullfile(base, 'imagen_32x32.hex'), 'r');
assert(f ~= -1, 'No se encuentra imagen_32x32.hex');
H = textscan(f, '%s'); fclose(f);
original = uint8(hex2dec(H{1}));
assert(numel(original) == 1024, 'La ROM debe contener 1024 bytes');
im_orig = reshape(original, 32, 32);  % Convencion MATLAB: por columnas
imwrite(im_orig, fullfile(base, 'RX_imagen_original.png'));

snrs = [5, 20];
reconstruidas = cell(1,2);
for k = 1:numel(snrs)
    snr = snrs(k);
    nombre = fullfile(base, sprintf('t8_bytes_cordic_ip_%02d.csv', snr));
    D = readmatrix(nombre, 'NumHeaderLines', 1);
    assert(isequal(size(D), [1024 4]), 'Formato CSV incorrecto');
    assert(isequal(D(:,1), (0:1023).'), 'Indices fuera de orden');
    assert(isequal(uint8(D(:,2)), original), 'Columna Esperado difiere de ROM');
    recibido = uint8(D(:,3));
    n_bits = 0;
    x = bitxor(recibido, original);
    for b = 1:8
        n_bits = n_bits + sum(bitget(x,b));
    end
    assert(n_bits == sum(D(:,4)), 'Bits errados no coinciden con CSV');
    n_pix = nnz(recibido ~= original);
    fprintf('SNR %d dB: %d bits errados, %d pixeles, BER %.8f\n', ...
        snr, n_bits, n_pix, n_bits/8192);
    reconstruidas{k} = reshape(recibido, 32, 32);
    imwrite(reconstruidas{k}, fullfile(base, sprintf('RX_%02ddB.png',snr)));
end

figure('Color','w','Name','Imagen 32x32 recibida en Vivado');
subplot(1,3,1); imagesc(im_orig,[0,255]); axis image off; title('Imagen original');
subplot(1,3,2); imagesc(reconstruidas{1},[0,255]); axis image off;
title('RX 5 dB: BER 20.0195 %');
subplot(1,3,3); imagesc(reconstruidas{2},[0,255]); axis image off;
title('RX 20 dB: BER 0.1831 %');
colormap(gray(256));
% Las tres imagenes PNG individuales son la evidencia exacta de 32x32.
