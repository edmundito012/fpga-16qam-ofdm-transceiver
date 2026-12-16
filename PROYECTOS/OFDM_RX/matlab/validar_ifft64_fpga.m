
clear;
clc;
close all;

%% PARAMETROS
N = 64;
num_tramas = 43;
num_datos = 2048;

indices_pilotos = [13 27 39 53];
indices_nulas = [1:6 33 60:64];
indices_datos = setdiff(1:N, ...
    [indices_pilotos indices_nulas]);

%% CARGAR IMAGEN DESDE EL HEX YA GENERADO
fid = fopen('imagen_32x32.hex', 'r');

assert(fid ~= -1, ...
    'No se encuentra imagen_32x32.hex');

datos_hex = textscan(fid, '%s');
fclose(fid);

bytes = uint8(hex2dec(datos_hex{1}));

assert(numel(bytes) == 1024, ...
    'La ROM debe contener 1024 bytes');

%% CONVERTIR BYTES A NIBBLES
nibbles = zeros(2048, 1);

for k = 1:1024
    nibbles(2*k-1) = bitshift(bytes(k), -4);
    nibbles(2*k) = bitand(bytes(k), 15);
end

%% MODULACION GRAY 16-QAM
niveles = [-3 -1 3 1];

simbolos = complex(zeros(num_datos, 1));

for k = 1:num_datos
    nib = double(nibbles(k));

    idx_i = floor(nib / 4) + 1;
    idx_q = mod(nib, 4) + 1;

    simbolos(k) = complex( ...
        niveles(idx_i), niveles(idx_q));
end

%% COMPLETAR ULTIMA TRAMA CON CEROS
total_posiciones_datos = ...
    num_tramas * numel(indices_datos);

simbolos_padded = [simbolos; ...
    zeros(total_posiciones_datos - num_datos, 1)];

%% CONSTRUIR LAS 43 TRAMAS Y CALCULAR IFFT
X_shift = complex(zeros(N, num_tramas));
x_ifft = complex(zeros(N, num_tramas));

for t = 1:num_tramas

    primero = (t-1)*48 + 1;
    ultimo = t*48;

    X_shift(indices_datos, t) = ...
        simbolos_padded(primero:ultimo);

    X_shift(indices_pilotos, t) = 1 + 1j;

    % La IFFT FPGA recibe orden natural.
    X_natural = ifftshift(X_shift(:, t));

    % La IP IFFT esta configurada como Unscaled.
    % MATLAB ifft() incluye division por N.
    x_ifft(:, t) = ifft(X_natural) * N;
end

%% EXPORTAR REFERENCIA
% Orden: trama 0, muestras 0..63,
%        trama 1, muestras 0..63, etc.
%
% Redondeo a enteros para comparacion inicial.
% IMPORTANTE: la IP usa aritmetica fija, por lo
% que pueden existir diferencias de redondeo.

ref_i = round(real(x_ifft(:)));
ref_q = round(imag(x_ifft(:)));

writematrix([ref_i ref_q], ...
    'referencia_ifft64_fpga.csv');

%% INFORME
fprintf('\nREFERENCIA IFFT FPGA GENERADA\n');
fprintf('Tramas: %d\n', num_tramas);
fprintf('Muestras: %d\n', numel(ref_i));
fprintf('Datos QAM: %d\n', num_datos);
fprintf('Relleno: %d simbolos\n', ...
    total_posiciones_datos-num_datos);

fprintf('\nPrimeras 10 muestras:\n');

disp(table((0:9)', ref_i(1:10), ref_q(1:10), ...
    'VariableNames', {'n','I','Q'}));

%% GRAFICA DE LA PRIMERA TRAMA
figure;
plot(0:63, real(x_ifft(:,1)), '-o');
hold on;
plot(0:63, imag(x_ifft(:,1)), '-x');
grid on;

xlabel('Indice de muestra');
ylabel('Amplitud');
title('Referencia MATLAB - IFFT trama 1');
legend('I', 'Q');
