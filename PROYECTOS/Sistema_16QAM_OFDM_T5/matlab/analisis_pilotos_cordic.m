
clear; clc; close all;

base = fileparts(fileparts(mfilename('fullpath')));

% Elegir el CSV de muestras corregidas por los IP CORDIC.
[archivo, carpeta] = uigetfile( ...
    fullfile(base, '*.csv'), ...
    'Selecciona el CSV de subportadoras corregidas');

assert(~isequal(archivo, 0), 'No se selecciono CSV');

M = readmatrix(fullfile(carpeta, archivo));

% Columnas: trama, posicion, es_piloto, I, Q
assert(size(M,2) >= 5, 'El CSV debe contener 5 columnas');

M = M(all(isfinite(M(:,1:5)), 2), 1:5);

% Extraer solo las filas correspondientes a pilotos
P = M(M(:,3) == 1, :);

assert(size(P,1) == 172, ...
    'Se esperaban exactamente 172 pilotos');

I = P(:,4);
Q = P(:,5);

I_ideal = 64;
Q_ideal = 64;

error_I = I - I_ideal;
error_Q = Q - Q_ideal;

delta = max(abs(error_I), abs(error_Q));

[delta_max, idx_max] = max(delta);

% Error angular residual respecto al piloto ideal (64+j64)
fase_residual = angle( ...
    (I + 1j*Q) ./ (I_ideal + 1j*Q_ideal));

% Error relativo de magnitud
mag_ideal = abs(I_ideal + 1j*Q_ideal);
mag_rel = abs(I + 1j*Q) / mag_ideal - 1;

fprintf('\n=== ANALISIS PILOTOS CORDIC IP ===\n');
fprintf('Pilotos analizados: %d\n', numel(I));
fprintf('Fuera de +/-24: %d\n', sum(delta > 24));
fprintf('Desviacion maxima: %.0f\n', delta_max);
fprintf('Error medio absoluto I: %.3f\n', mean(abs(error_I)));
fprintf('Error medio absoluto Q: %.3f\n', mean(abs(error_Q)));
fprintf('Fase residual media: %.5f rad\n', ...
    mean(fase_residual));
fprintf('Fase residual maxima absoluta: %.5f rad\n', ...
    max(abs(fase_residual)));

fprintf('\n=== PEOR PILOTO ===\n');
fprintf('Trama: %d\n', P(idx_max,1));
fprintf('Posicion: %d\n', P(idx_max,2));
fprintf('I=%d, Q=%d\n', I(idx_max), Q(idx_max));
fprintf('Desviacion=%d\n', delta_max);
fprintf('Error angular=%.5f rad\n', fase_residual(idx_max));
fprintf('Error relativo magnitud=%.2f %%\n', ...
    100 * mag_rel(idx_max));

% Mostrar los 10 pilotos con mayores desviaciones
[~, orden] = sort(delta, 'descend');
top = orden(1:min(10, numel(orden)));

T = table( ...
    P(top,1), P(top,2), I(top), Q(top), ...
    delta(top), fase_residual(top), ...
    'VariableNames', ...
    {'Trama','Posicion','I','Q','Delta','FaseResidual'});

disp(T);

figure('Name','Diagnostico pilotos CORDIC');
plot(1:numel(delta), delta, 'o-');
hold on;
yline(24, '--r', 'Limite diagnostico');
grid on;
xlabel('Piloto recibido');
ylabel('Desviacion maxima |I,Q|');
title('Errores de los 172 pilotos corregidos');
