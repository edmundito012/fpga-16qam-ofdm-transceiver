%% Validacion del RX VHDL con canal de fase +0.35 y CORDIC hardware
clear; clc; close all;
base = fileparts(fileparts(mfilename('fullpath')));
f_bytes = fullfile(base,'bytes_rx_cordic_vivado.csv');
f_fase  = fullfile(base,'fases_cordic_035_vivado.csv');
f_qam   = fullfile(base,'subportadoras_cordic_035_vivado.csv');
assert(isfile(f_bytes) && isfile(f_fase) && isfile(f_qam), ...
    'Faltan CSV de la prueba integrada del CORDIC.');
B = readmatrix(f_bytes);
P = readmatrix(f_fase);
Q = readmatrix(f_qam);
assert(isequal(size(B),[1024 2]), 'CSV bytes: se esperaban 1024 filas y 2 columnas.');
assert(isequal(size(P),[43 2]), 'CSV fases: se esperaban 43 filas y 2 columnas.');
assert(isequal(size(Q),[2236 5]), 'CSV subportadoras: se esperaban 2236 filas y 5 columnas.');
assert(isequal(B(:,1),(0:1023).'), 'Indices de bytes invalidos.');
assert(isequal(P(:,1),(0:42).'), 'Indices de tramas invalidos.');
assert(all(B(:,2)>=0 & B(:,2)<=255), 'Bytes fuera de 0..255.');
rx = uint8(B(:,2));
phi = P(:,2)/65536;
fprintf('=== RX CORDIC EN VIVADO, CANAL +0.35 RAD ===\n');
fprintf('Tramas: %d; fases: %d; muestras corregidas: %d\n',43,length(phi),size(Q,1));
fprintf('Fase estimada media: %.6f rad (%.3f grados)\n',mean(phi),rad2deg(mean(phi)));
fprintf('Rango de fase: [%.6f, %.6f] rad\n',min(phi),max(phi));
fprintf('Error medio respecto a 0.35: %+0.6f rad\n',mean(phi)-0.35);

% Extrae los 2048 datos utiles (las 16 ultimas posiciones son padding).
D = Q(Q(:,3)==0,:);
assert(size(D,1)==2064, 'Se esperaban 2064 simbolos de datos, incluidos 16 padding.');
D = D(1:2048,:);
sym = complex(D(:,4),D(:,5))/64;
pil = Q(Q(:,3)==1,:);
assert(size(pil,1)==172,'Se esperaban 172 pilotos.');
pilc = complex(pil(:,4),pil(:,5))/64;
residual = angle(mean(pilc/(1+1j)));
fprintf('Fase residual estimada tras correccion: %.6f rad\n',residual);

figure('Name','CORDIC RX +0.35: fase estimada');
plot(0:42,phi,'o-','LineWidth',1.1); hold on;
yline(0.35,'--','Fase aplicada +0.35'); grid on;
xlabel('Trama OFDM (base 0)'); ylabel('Fase CORDIC estimada [rad]');
title('Estimacion CORDIC mediante 4 pilotos');
saveas(gcf,fullfile(base,'fase_estimada_cordic_035.png'));
figure('Name','CORDIC RX +0.35: constelacion corregida');
plot(real(sym),imag(sym),'.'); axis equal; grid on;
xlim([-4.5,4.5]); ylim([-4.5,4.5]);
xlabel('I = FFT/64'); ylabel('Q = FFT/64');
title('16-QAM recuperada: canal +0.35 compensado por CORDIC VHDL');
saveas(gcf,fullfile(base,'constelacion_cordic_035.png'));

% Imagen original de referencia: el mismo fichero utilizado por la ROM VHDL.
candidatos = {fullfile(base,'matlab','imagen_32x32.hex'), ...
              fullfile(base,'imagen_32x32.hex')};
fhex = '';
for k=1:numel(candidatos)
    if isfile(candidatos{k}), fhex=candidatos{k}; break; end
end
if isempty(fhex)
    [n,p] = uigetfile('*.hex','Selecciona el HEX utilizado en la ROM de Vivado');
    if ~isequal(n,0), fhex=fullfile(p,n); end
end
if isempty(fhex)
    fprintf('No hay HEX de referencia: no se puede calcular BER.\n');
else
    fid=fopen(fhex,'r'); assert(fid~=-1);
    H=textscan(fid,'%s'); fclose(fid);
    orig=uint8(hex2dec(H{1})); orig=orig(:);
    assert(numel(orig)==1024,'El HEX debe contener exactamente 1024 bytes.');
    dif=bitxor(orig,rx);
    bit_errors=0;
    for b=1:8, bit_errors=bit_errors+sum(bitget(dif,b)); end
    pixel_errors=nnz(orig~=rx);
    mse=mean((double(orig)-double(rx)).^2);
    fprintf('Pixeles erroneos: %d/1024\n',pixel_errors);
    fprintf('Bits erroneos: %d/8192\n',bit_errors);
    fprintf('BER: %.12g, MSE: %.8f\n',bit_errors/8192,mse);
    a=reshape(orig,[32 32]).'; b=reshape(rx,[32 32]).';
    figure('Name','Imagen recuperada por CORDIC VHDL');
    subplot(1,3,1); imagesc(a); axis image off; colormap gray; caxis([0 255]); title('ROM original');
    subplot(1,3,2); imagesc(b); axis image off; caxis([0 255]); title('RX VHDL + CORDIC');
    subplot(1,3,3); imagesc(double(a)-double(b)); axis image off; colorbar; title('Diferencia');
    saveas(gcf,fullfile(base,'imagen_rx_cordic_035.png'));
    if bit_errors==0
        fprintf('VALIDACION SUPERADA: BER=0 CON CANAL +0.35 Y CORDIC HARDWARE.\n');
    else
        warning('Hay %d errores: revisar CORDIC, escala y sincronizacion.',bit_errors);
    end
end
