
%% VERIFICACION MATLAB - ROM VHDL
clear; clc;

carpeta = fileparts(fileparts(mfilename('fullpath')));

% Archivo generado por MATLAB
archivo_hex = fullfile(carpeta, 'matlab', ...
    'imagen_32x32.hex');

% Archivo VHDL importado en Vivado
archivo_vhd = fullfile(carpeta, ...
    'Sistema_16QAM_OFDM.srcs', ...
    'sources_1', 'imports', 'matlab', ...
    'rom_image_data_pkg.vhd');

%% Comprobar archivos
assert(isfile(archivo_hex), ...
    'ERROR: No se encuentra el archivo HEX');

assert(isfile(archivo_vhd), ...
    'ERROR: No se encuentra el paquete VHDL');

%% Leer HEX
texto_hex = fileread(archivo_hex);

lineas = regexp(strtrim(texto_hex), ...
    '\r\n|\n|\r', 'split');

assert(numel(lineas) == 1024, ...
    'ERROR: El HEX no tiene 1024 bytes');

datos_hex = zeros(1024,1);

for i = 1:1024
    valor = strtrim(lineas{i});

    assert(~isempty(regexp(valor, ...
        '^[0-9A-Fa-f]{2}$', 'once')), ...
        'ERROR: Formato HEX incorrecto');

    datos_hex(i) = hex2dec(valor);
end

%% Leer paquete VHDL
texto_vhd = fileread(archivo_vhd);

patron = '(\d+)\s*=>\s*[xX]"([0-9A-Fa-f]{2})"';

tokens = regexp(texto_vhd, patron, 'tokens');

assert(numel(tokens) == 1024, ...
    'ERROR: El VHDL no tiene 1024 entradas');

datos_vhd = nan(1024,1);

for i = 1:numel(tokens)

    direccion = str2double(tokens{i}{1});
    valor = hex2dec(tokens{i}{2});

    assert(direccion >= 0 && direccion < 1024, ...
        'ERROR: Direccion fuera de rango');

    assert(isnan(datos_vhd(direccion+1)), ...
        'ERROR: Direccion duplicada');

    datos_vhd(direccion+1) = valor;
end

assert(all(~isnan(datos_vhd)), ...
    'ERROR: Faltan direcciones VHDL');

%% Comparacion
errores = find(datos_hex ~= datos_vhd);

fprintf('\n=============================\n');
fprintf(' VERIFICACION ROM MATLAB/VHDL\n');
fprintf('=============================\n');

fprintf('Bytes HEX:  %d\n', numel(datos_hex));
fprintf('Bytes VHDL: %d\n', numel(datos_vhd));
fprintf('Errores:    %d\n', numel(errores));

if isempty(errores)

    fprintf('\nROM VERIFICADA CORRECTAMENTE\n');
    fprintf('1024 BYTES IDENTICOS\n');

else

    fprintf('\nERROR: LOS DATOS NO COINCIDEN\n');

    for k = 1:min(10,numel(errores))
        i = errores(k);
        fprintf('Direccion %d: HEX=%02X VHDL=%02X\n', ...
            i-1, datos_hex(i), datos_vhd(i));
    end

    error('Verificacion fallida');
end
