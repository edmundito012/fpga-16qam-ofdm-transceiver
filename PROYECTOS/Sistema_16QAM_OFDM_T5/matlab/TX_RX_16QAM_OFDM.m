%% Sistema de transmision y recepcion 16-QAM OFDM
% Modelo de referencia para la practica FPGA
clear; close all; clc;
rng(42, 'twister'); % Reproducibilidad del ruido

%% 1. Parametros
N_fft = 64;
N_cp = 16;
num_subc_datos = 48;
indices_pilotos = [13 27 39 53];
% Convencion propuesta: X_freq esta ordenado como fftshift(FFT).
% DC corresponde al indice 33 en MATLAB.
indices_nulas = [1:6 33 60:64];
indices_datos = setdiff(1:N_fft, [indices_nulas indices_pilotos]);
assert(numel(indices_datos) == num_subc_datos, 'Deben existir 48 subportadoras de datos');
assert(isempty(intersect(indices_datos, indices_pilotos)), 'Datos y pilotos solapados');
assert(numel(unique([indices_datos indices_pilotos indices_nulas])) == N_fft, ...
    'Distribucion de subportadoras incorrecta');

% Cambiar estos parametros para probar el canal
usar_ruido = true;
SNR_dB = 25;
desfase_canal = 0.35; % radianes; usar 0 para canal ideal

%% 2. Imagen 32x32 de 8 bits
if isfile('foto32x32.bmp')
    [img_leida, mapa_colores] = imread('foto32x32.bmp');
    if ~isempty(mapa_colores)
        % Si es BMP indexado, convertir los colores a luminancia.
        rgb = ind2rgb(img_leida, mapa_colores);
        img_gris = rgb2gray(rgb);
        img_original = im2uint8(img_gris);
    elseif ndims(img_leida) == 3
        img_original = rgb2gray(img_leida);
    else
        img_original = img_leida;
    end
    if ~isa(img_original, 'uint8')
        img_original = im2uint8(img_original);
    end
    if ~isequal(size(img_original), [32 32])
        img_original = imresize(img_original, [32 32], 'bicubic');
    end
else
    warning('No se encontro foto32x32.bmp: se usara un patron de prueba');
    [X_img,Y_img] = meshgrid(0:31,0:31);
    img_original = uint8(mod(8*X_img + 4*Y_img, 256));
end
assert(isequal(size(img_original), [32 32]) && isa(img_original, 'uint8'));
pixels_tx = img_original(:); % Orden MATLAB por columnas
num_pixels = numel(pixels_tx);

%% 3. Bytes a nibbles y mapeo 16-QAM
nibbles = zeros(2*num_pixels, 1);
nibbles(1:2:end) = floor(double(pixels_tx)/16);
nibbles(2:2:end) = mod(double(pixels_tx),16);
% Mantener exactamente el orden del mapeador facilitado por el profesor
mapa_16qam = [-3-3j, -3-1j, -3+3j, -3+1j, ...
               -1-3j, -1-1j, -1+3j, -1+1j, ...
                3-3j,  3-1j,  3+3j,  3+1j, ...
                1-3j,  1-1j,  1+3j,  1+1j];
constelacion_tx = reshape(mapa_16qam(nibbles+1), [], 1);

%% 4. Tramas OFDM y padding
num_simbolos = numel(constelacion_tx);
num_tramas = ceil(num_simbolos / num_subc_datos);
num_simbolos_totales = num_tramas * num_subc_datos;
num_padding = num_simbolos_totales - num_simbolos;
simbolos_completos = [constelacion_tx; zeros(num_padding,1)];
trama_rx_recuperada = complex(zeros(num_simbolos_totales,1));
constelacion_sin_corregir = complex(zeros(num_simbolos_totales,1));
fases_estimadas = zeros(num_tramas,1);

fprintf('Imagen: %d bytes, %d simbolos 16-QAM\n', num_pixels, num_simbolos);
fprintf('Tramas OFDM: %d, padding: %d simbolos\n', num_tramas, num_padding);

%% 5. Transmisor, canal y receptor
for t = 1:num_tramas
    ix = (t-1)*num_subc_datos + (1:num_subc_datos);
    X_freq = complex(zeros(N_fft,1));
    X_freq(indices_datos) = simbolos_completos(ix);
    X_freq(indices_pilotos) = 1+1j;

    % IFFT normalizada y prefijo ciclico
    x_time = ifft(ifftshift(X_freq)) * sqrt(N_fft);
    x_cp = [x_time(end-N_cp+1:end); x_time];

    % Canal con fase comun y ruido blanco gaussiano complejo
    x_canal = x_cp * exp(1j*desfase_canal);
    if usar_ruido
        potencia = mean(abs(x_canal).^2);
        potencia_ruido = potencia / 10^(SNR_dB/10);
        ruido = sqrt(potencia_ruido/2) * ...
            (randn(size(x_canal)) + 1j*randn(size(x_canal)));
        x_rx = x_canal + ruido;
    else
        x_rx = x_canal;
    end

    % Retirar CP y aplicar FFT
    x_sin_cp = x_rx(N_cp+1:end);
    Y_freq = fftshift(fft(x_sin_cp)/sqrt(N_fft));

    % Estimacion de fase comun usando los cuatro pilotos
    pilotos_rx = Y_freq(indices_pilotos);
    fase_estimada = angle(mean(pilotos_rx/(1+1j)));
    fases_estimadas(t) = fase_estimada;

    % Correccion de fase (equivalente matematico, NO IP CORDIC)
    Y_corregido = Y_freq * exp(-1j*fase_estimada);
    constelacion_sin_corregir(ix) = Y_freq(indices_datos);
    trama_rx_recuperada(ix) = Y_corregido(indices_datos);
end

%% 6. Slicer 16-QAM y reconstruccion
simbolos_rx = trama_rx_recuperada(1:num_simbolos);
nibbles_rx = zeros(num_simbolos,1);
for i = 1:num_simbolos
    [~, idx_min] = min(abs(simbolos_rx(i) - mapa_16qam));
    nibbles_rx(i) = idx_min-1;
end
pixels_rx = uint8(16*nibbles_rx(1:2:end) + nibbles_rx(2:2:end));
img_recuperada = reshape(pixels_rx, 32, 32);

%% 7. Metricas exactas
bits_tx = dec2bin(pixels_tx,8);
bits_rx = dec2bin(pixels_rx,8);
num_errores_bit = nnz(bits_tx ~= bits_rx);
BER = num_errores_bit/(num_pixels*8);
num_errores_pixel = nnz(pixels_tx ~= pixels_rx);
MSE = mean((double(pixels_tx)-double(pixels_rx)).^2);

fprintf('Fase real: %.4f rad | Fase media estimada: %.4f rad\n', ...
    desfase_canal, mean(fases_estimadas));
fprintf('Errores de bit: %d / %d | BER: %.8g\n', ...
    num_errores_bit, num_pixels*8, BER);
fprintf('Pixeles erroneos: %d / %d | MSE: %.6f\n', ...
    num_errores_pixel, num_pixels, MSE);

%% 8. Graficas y resultados
figure('Name','Imagen original y recuperada','Position',[100 100 900 430]);
subplot(1,2,1); imshow(img_original, 'InitialMagnification','fit');
title('Imagen original 32x32');
subplot(1,2,2); imshow(img_recuperada, 'InitialMagnification','fit');
title(sprintf('Recuperada | BER = %.3g', BER));

figure('Name','Constelaciones 16-QAM','Position',[100 100 1000 420]);
subplot(1,2,1);
plot(real(constelacion_sin_corregir(1:num_simbolos)), ...
     imag(constelacion_sin_corregir(1:num_simbolos)), '.');
grid on; axis equal; xlabel('I'); ylabel('Q'); title('Antes de corregir fase');
subplot(1,2,2);
plot(real(simbolos_rx), imag(simbolos_rx), '.');
grid on; axis equal; xlabel('I'); ylabel('Q'); title('Despues de corregir fase');

imwrite(img_recuperada, 'imagen_recuperada.png');
% Datos para comparar posteriormente con la ROM VHDL
fid = fopen('imagen_32x32.hex','w');
assert(fid ~= -1, 'No se pudo crear el archivo HEX');
fprintf(fid,'%02X\n', pixels_tx);
fclose(fid);

fid = fopen('imagen_32x32.coe','w');
assert(fid ~= -1, 'No se pudo crear el archivo COE');
fprintf(fid,'memory_initialization_radix=16;\n');
fprintf(fid,'memory_initialization_vector=\n');
for i = 1:num_pixels
    if i < num_pixels
        fprintf(fid,'%02X,\n',pixels_tx(i));
    else
        fprintf(fid,'%02X;\n',pixels_tx(i));
    end
end
fclose(fid);
fprintf('Generados imagen_recuperada.png, imagen_32x32.hex y imagen_32x32.coe\n');


%% 9. Generar paquete VHDL para la ROM

nombre_vhd = 'rom_image_data_pkg.vhd';

fid = fopen(nombre_vhd, 'w');
assert(fid ~= -1, 'Error al crear archivo VHDL');

fprintf(fid, 'library IEEE;\n');
fprintf(fid, 'use IEEE.STD_LOGIC_1164.ALL;\n');
fprintf(fid, 'use IEEE.NUMERIC_STD.ALL;\n\n');

fprintf(fid, 'package rom_image_data_pkg is\n\n');

fprintf(fid, ...
    '    type rom_type is array (0 to 1023) of std_logic_vector(7 downto 0);\n\n');

fprintf(fid, '    constant IMAGE_ROM : rom_type := (\n');

for i = 1:1024
    if i < 1024
        fprintf(fid, '        %d => x"%02X",\n', ...
            i-1, pixels_tx(i));
    else
        fprintf(fid, '        %d => x"%02X"\n', ...
            i-1, pixels_tx(i));
    end
end

fprintf(fid, '    );\n\n');
fprintf(fid, 'end package rom_image_data_pkg;\n');

fclose(fid);

fprintf('Archivo VHDL generado: %s\n', nombre_vhd);
