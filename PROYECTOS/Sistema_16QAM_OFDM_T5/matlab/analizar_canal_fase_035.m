% ANALIZAR_CANAL_FASE_035
% Revisa que el canal FPGA haya rotado +0.35 rad y los pilotos lo detecten.
% Este script NO afirma BER=0: todavia no se ha implementado el CORDIC RX.
clear; clc; close all;
base = fileparts(fileparts(mfilename('fullpath')));
f_ch = fullfile(base,'canal_phase_035_vivado.csv');
f_ex = fullfile(base,'subportadoras_phase_035_vivado.csv');
assert(isfile(f_ch), 'No existe CSV de canal: %s', f_ch);
assert(isfile(f_ex), 'No existe CSV de subportadoras: %s', f_ex);
C=readtable(f_ch);
E=readtable(f_ex);
assert(height(C)==3440, 'Esperadas 3440 muestras de canal');
assert(height(E)==2236, 'Esperadas 2236 subportadoras extraidas');
assert(sum(E.EsPiloto==1)==172, 'Esperados 172 pilotos');
assert(sum(E.EsPiloto==0)==2064, 'Esperados 2064 datos');
assert(all(ismember(unique(E.Trama),(0:42)')),'Numeracion de tramas incorrecta');

% Calculo de fase a partir de 4 pilotos (referencia: 64*(1+j)).
phi = zeros(43,1);
for t=0:42
    ind=(E.Trama==t & E.EsPiloto==1);
    assert(nnz(ind)==4,'Faltan pilotos en trama %d',t);
    Z=complex(double(E.I(ind)),double(E.Q(ind)));
    phi(t+1)=angle(sum(Z.*conj(64+64j)));
end
phi_global=angle(sum(exp(1j*phi)));
fprintf('=== CANAL FPGA CON ROTACION +0.35 RAD ===\n');
fprintf('Tramas: 43 | Canal: %d muestras | FFT+extractor: %d salidas\n',height(C),height(E));
fprintf('Pilotos: %d | Datos: %d\n',sum(E.EsPiloto==1),sum(E.EsPiloto==0));
fprintf('Fase estimada por pilotos: %.6f rad (%.3f grados)\n',phi_global,rad2deg(phi_global));
fprintf('Diferencia respecto a +0.35 rad: %.6f rad\n',atan2(sin(phi_global-0.35),cos(phi_global-0.35)));
fprintf('Rango por trama [%.6f, %.6f] rad\n',min(phi),max(phi));
assert(abs(atan2(sin(phi_global-0.35),cos(phi_global-0.35)))<0.10, ...
    'Fase medida demasiado lejos de +0.35. Revisar orden/signo de I/Q.');

% Comparacion opcional EXACTA en punto fijo con las 3440 muestras ideales.
f_ideal=fullfile(base,'muestras_ofdm_cp_vivado.csv');
if isfile(f_ideal)
    V=readmatrix(f_ideal);
    V=V(all(isfinite(V),2),:);
    if size(V,1)==3440 && size(V,2)>=2
        VI=double(V(:,end-1)); VQ=double(V(:,end));
        expI=floor((VI*30781 - VQ*11236 + 16384)/32768);
        expQ=floor((VQ*30781 + VI*11236 + 16384)/32768);
        expI=max(-8388608,min(8388607,expI));
        expQ=max(-8388608,min(8388607,expQ));
        difI=double(C.I)-expI; difQ=double(C.Q)-expQ;
        fprintf('Validacion Q15 contra TX ideal: max diferencia I=%g, Q=%g\n',max(abs(difI)),max(abs(difQ)));
        assert(all(difI==0) && all(difQ==0),'La rotacion Q15 no coincide exactamente');
    else
        fprintf('CSV TX ideal encontrado, pero formato no compatible; omitiendo comparacion Q15.\n');
    end
else
    fprintf('Sin CSV TX ideal: se omite la comparacion opcional muestra a muestra.\n');
end

% Constelacion rotada (solo los primeros 2048 simbolos de datos).
D=E(E.EsPiloto==0,:);
z=complex(double(D.I(1:2048)),double(D.Q(1:2048)))/64;
figure('Color','w');
plot(real(z),imag(z),'.','MarkerSize',7); grid on; axis equal;
xlabel('I = FFT/64'); ylabel('Q = FFT/64');
title('Constelacion 16-QAM con canal +0.35 rad, ANTES del CORDIC');
exportgraphics(gcf,fullfile(base,'constelacion_con_canal_035.png'));
figure('Color','w');
plot(0:42,phi,'-o'); grid on; hold on;
yline(0.35,'--','Fase aplicada +0.35');
xlabel('Trama OFDM (base 0)'); ylabel('Fase estimada (rad)');
title('Estimacion de fase usando 4 pilotos por trama');
exportgraphics(gcf,fullfile(base,'fase_pilotos_con_canal_035.png'));

% BER SIN CORDIC (opcional): muestra el efecto de la rotacion.
hex_candidates={fullfile(base,'matlab','imagen_32x32.hex'), fullfile(base,'imagen_32x32.hex')};
f_hex='';
for k=1:numel(hex_candidates)
    if isfile(hex_candidates{k}), f_hex=hex_candidates{k}; break; end
end
if ~isempty(f_hex)
    fid=fopen(f_hex,'r'); hx=textscan(fid,'%s'); fclose(fid);
    original=uint8(hex2dec(hx{1}));
    assert(numel(original)==1024,'La referencia HEX no tiene 1024 bytes');
    % Gray: (-3,-1,+1,+3) -> (00,01,11,10) -> (0,1,3,2).
    gi=gray_axis(double(D.I(1:2048)));
    gq=gray_axis(double(D.Q(1:2048)));
    nibbles=uint8(4*gi+gq);
    bytes=uint8(16*double(nibbles(1:2:end))+double(nibbles(2:2:end)));
    dif=bitxor(bytes(:),original(:));
    bit_errors=0;
    for b=1:8, bit_errors=bit_errors+sum(bitget(dif,b)); end
    fprintf('SIN CORRECCION DE FASE: bits errados = %d/8192, BER = %.8g\n', ...
        bit_errors,bit_errors/8192);
else
    fprintf('ROM HEX no encontrada; se omite BER sin compensacion.\n');
end
fprintf('Analisis del canal +0.35 rad SUPERADO. CORDIC RX aun pendiente.\n');

function g = gray_axis(x)
    g=zeros(size(x));
    g(x < -128)=0;
    g(x>=-128 & x<0)=1;
    g(x>=0 & x<128)=3;
    g(x>=128)=2;
end
