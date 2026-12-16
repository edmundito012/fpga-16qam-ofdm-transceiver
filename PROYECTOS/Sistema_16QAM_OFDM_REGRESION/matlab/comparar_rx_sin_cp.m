% Compara exactamente las 2752 muestras I/Q de la IFFT (TX) con las
% recuperadas despues de insertar y eliminar CP en Vivado.
% Ejecutar en la carpeta que contiene los dos CSV (o editar rutas).
clear; clc;
base = fileparts(fileparts(mfilename('fullpath')));
archivo_tx = fullfile(base, 'muestras_ifft_vivado.csv');
archivo_rx = fullfile(base, 'muestras_rx_sin_cp_vivado.csv');
assert(isfile(archivo_tx), 'No existe el CSV de la IFFT TX: %s', archivo_tx);
assert(isfile(archivo_rx), 'No existe el CSV del RX sin CP: %s', archivo_rx);
TX = readmatrix(archivo_tx);
RX = readmatrix(archivo_rx);
assert(isequal(size(TX), [2752 2]), 'TX debe tener 2752 filas y 2 columnas');
assert(isequal(size(RX), [2752 2]), 'RX debe tener 2752 filas y 2 columnas');
diferencias = RX - TX;
num_err_i = nnz(diferencias(:,1));
num_err_q = nnz(diferencias(:,2));
err_max = max(abs(diferencias(:)));
mse = mean(sum(diferencias.^2,2));
fprintf('TX: %d muestras, RX: %d muestras\n',size(TX,1),size(RX,1));
fprintf('Diferencias I=%d, Q=%d\n',num_err_i,num_err_q);
fprintf('Error maximo=%g; MSE complejo=%g\n',err_max,mse);
assert(all(diferencias(:) == 0), 'ERROR: RX CP NO es identico a TX IFFT');
fprintf('PASS: CP insertado y eliminado: 2752 I/Q IDENTICAS.\n');
