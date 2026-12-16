% Validacion numerica FFT del RX contra la FFT matematicamente exacta
% de las MISMAS muestras I/Q enteras recuperadas tras quitar el CP.
% La FFT de Xilinx se configura SIN ESCALAR, por tanto no dividir antes
% de comparar. Solo para obtener simbolos QAM, usar FFT / 64.
clear; clc; close all;
raiz = fileparts(fileparts(mfilename('fullpath')));
archivo_t = fullfile(raiz, 'muestras_rx_sin_cp_vivado.csv');
archivo_f = fullfile(raiz, 'muestras_fft_rx_vivado.csv');
assert(isfile(archivo_t), 'Falta %s', archivo_t);
assert(isfile(archivo_f), 'Falta %s', archivo_f);
T = readmatrix(archivo_t);
F = readmatrix(archivo_f);
assert(isequal(size(T), [2752,2]), 'CSV temporal debe tener 2752x2');
assert(isequal(size(F), [2752,2]), 'CSV FFT debe tener 2752x2');
N = 64; num_tramas = 43;
x = reshape(complex(T(:,1),T(:,2)), N, num_tramas);
ref_fftshift = fftshift(fft(x, [], 1), 1);
viv_fftshift = reshape(complex(F(:,1),F(:,2)), N, num_tramas);
diferencia = viv_fftshift - ref_fftshift;
e_i = real(diferencia(:)); e_q = imag(diferencia(:));
max_i = max(abs(e_i)); max_q = max(abs(e_q));
mse = mean(abs(diferencia(:)).^2);
fprintf('\n=== FFT RX: XILINX vs MATLAB ===\n');
fprintf('Muestras: %d (%d tramas)\n', numel(viv_fftshift), num_tramas);
fprintf('Error max abs I: %.4f, Q: %.4f\n', max_i, max_q);
fprintf('MSE complejo FFT: %.6f\n', mse);
fprintf('Primeros 6 bins fftshift (I,Q) Vivado y Matlab:\n');
for k = 1:6
    fprintf('%2d: (%8.3f,%8.3f) | (%8.3f,%8.3f)\n', k-1, ...
        real(viv_fftshift(k,1)),imag(viv_fftshift(k,1)), ...
        real(ref_fftshift(k,1)),imag(ref_fftshift(k,1)));
end
figure('Name','FFT RX 64 - Primera trama');
plot(0:N-1,real(ref_fftshift(:,1)),'o-', 'DisplayName','MATLAB I'); hold on;
plot(0:N-1,real(viv_fftshift(:,1)),'.--', 'DisplayName','Vivado I');
grid on; xlabel('Subportadora fftshift, base 0'); ylabel('Amplitud FFT sin escalar');
legend('Location','best'); title('Comparacion FFT RX: trama 1');
% Para observar la constelacion se divide entre N=64.
% Falta estimar y compensar fase; esta vista presupone canal ideal.
indices_nulos  = [1:6 33 60:64]; % MATLAB, base 1
indices_pilotos = [13 27 39 53];
indices_datos = setdiff(1:64,[indices_nulos indices_pilotos]);
rx_qam = viv_fftshift(indices_datos,:) / N;
figure('Name','Constelacion recuperada SIN fase');
plot(real(rx_qam(:)),imag(rx_qam(:)),'.'); grid on; axis equal;
xlabel('I'); ylabel('Q'); title('QAM estimada (FFT/64), antes del slicer');
% No afirmar BER=0 sin reconstruir nibbles/bytes.
