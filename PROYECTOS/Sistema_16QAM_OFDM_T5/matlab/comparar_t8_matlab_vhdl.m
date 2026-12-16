%% T8: juntar resultados del receptor MATLAB y receptor VHDL.
% Ejecutar DESPUES de completar los 6 escenarios en Vivado.
clear; clc; close all;
base = fileparts(fileparts(mfilename('fullpath')));
fmat = fullfile(base,'t8_resumen_matlab.csv');
assert(isfile(fmat),'Primero ejecuta generar_t8_awgn_desde_vivado.m');
M = readtable(fmat);
snrs = [5 10 15 20 25 30];
assert(isequal(M.SNR_objetivo_dB(:),snrs(:)),'Orden SNR diferente');
BER_VHDL = nan(numel(snrs),1);
BITS_VHDL = nan(numel(snrs),1);
for k=1:numel(snrs)
    f = fullfile(base,sprintf('t8_resultado_vhdl_%02d.csv',snrs(k)));
    if isfile(f)
        V=readtable(f);
        assert(height(V)==1,'CSV de Vivado debe tener una fila');
        assert(V.SNR_dB(1)==snrs(k),'SNR del CSV VHDL no coincide');
        BER_VHDL(k)=V.BER(1);
        BITS_VHDL(k)=V.Bits_errados(1);
    else
        fprintf('Pendiente VHDL para SNR %d dB\n',snrs(k));
    end
end
T=table(M.SNR_objetivo_dB,M.SNR_medido_dB,M.Bits_errados_MATLAB,...
    M.BER_MATLAB,BITS_VHDL,BER_VHDL,'VariableNames',...
    {'SNR_dB','SNR_medido_dB','Bits_MATLAB','BER_MATLAB','Bits_VHDL','BER_VHDL'});
disp(T);
writetable(T,fullfile(base,'t8_comparacion_matlab_vhdl.csv'));

f=figure('Color','w');
semilogy(snrs,max(M.BER_MATLAB,1/8192),'-o','LineWidth',1.4);hold on;
i=isfinite(BER_VHDL);
if any(i)
    semilogy(snrs(i),max(BER_VHDL(i),1/8192),'-s','LineWidth',1.4);
    legend('RX referencia MATLAB','RX VHDL + CORDIC','Location','southwest');
else
    legend('RX referencia MATLAB','Location','southwest');
end
grid on; xlabel('SNR (dB)');ylabel('BER (1 imagen = 8192 bits)');
title('T8 - Comparacion MATLAB frente a receptor FPGA VHDL');
saveas(f,fullfile(base,'t8_comparacion_ber.png'));
