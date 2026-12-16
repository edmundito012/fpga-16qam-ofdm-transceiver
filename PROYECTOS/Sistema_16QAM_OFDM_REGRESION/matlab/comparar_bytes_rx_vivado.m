%% COMPARAR 1024 BYTES RECUPERADOS POR VHDL FRENTE A ROM ORIGINAL
% Ejecutar despues de superar el testbench integrado de Vivado.
clear; clc; close all;
base = fileparts(fileparts(mfilename('fullpath')));
f_csv = fullfile(base, 'bytes_rx_vivado.csv');
f_hex = fullfile(base, 'matlab', 'imagen_32x32.hex');
if ~isfile(f_hex)
    f_hex = fullfile(base, 'imagen_32x32.hex');
end
assert(isfile(f_csv), 'No existe bytes_rx_vivado.csv');
assert(isfile(f_hex), 'No existe imagen_32x32.hex (carpeta matlab o raiz)');
D = readmatrix(f_csv);
assert(isequal(size(D), [1024,2]), 'CSV debe tener 1024 filas y 2 columnas');
assert(isequal(D(:,1), (0:1023).'), 'Indices de byte ausentes o repetidos');
assert(all(D(:,2)>=0 & D(:,2)<=255 & D(:,2)==floor(D(:,2))), ...
       'Bytes fuera de rango 0..255');
bytes_rx = uint8(D(:,2));
fid = fopen(f_hex, 'r');
assert(fid~=-1, 'No puedo abrir el HEX');
H = textscan(fid, '%s');
fclose(fid);
bytes_tx = uint8(hex2dec(H{1}));
assert(numel(bytes_tx)==1024, 'La ROM debe contener 1024 bytes');
diff = bitxor(bytes_rx,bytes_tx);
err_bits = 0;
for bit = 1:8
    err_bits = err_bits + sum(bitget(diff,bit));
end
err_pix = nnz(bytes_rx~=bytes_tx);
ber = double(err_bits)/8192;
mse = mean((double(bytes_rx)-double(bytes_tx)).^2);
fprintf('=== RX VHDL COMPLETO, SIN CANAL DE FASE ===\n');
fprintf('Bytes recibidos: %d / 1024\n',numel(bytes_rx));
fprintf('Pixeles errados: %d / 1024\n',err_pix);
fprintf('Bits errados: %d / 8192\n',err_bits);
fprintf('BER = %.10g\n',ber);
fprintf('MSE imagen = %.8f\n',mse);
imwrite(reshape(bytes_rx,32,32), fullfile(base,'imagen_rx_vhdl.png'));
figure('Name','Imagen FPGA: origen y receptor VHDL');
subplot(1,3,1); imagesc(reshape(bytes_tx,32,32)); axis image off;
colormap gray; title('ROM original');
subplot(1,3,2); imagesc(reshape(bytes_rx,32,32)); axis image off;
title('RX VHDL');
subplot(1,3,3); imagesc(reshape(double(bytes_rx)-double(bytes_tx),32,32));
axis image off; colorbar; title('Diferencia RX-TX');
if err_bits==0
    fprintf('VALIDACION RX VHDL SUPERADA: BER=0, 1024 BYTES EXACTOS.\n');
else
    fprintf('VALIDACION RX VHDL NO SUPERADA: hay bits errados.\n');
end
