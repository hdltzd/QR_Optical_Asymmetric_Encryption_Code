%% sender_encrypt_manual.m
% 发送方：将原始图像分解为“公钥二维码图片 + 密文 MAT 文件”
% 新增：
% 1) 手动加载原始图像（uigetfile）
% 2) 手动选择输出保存路径（uiputfile）
% 3) 手动随机框选频域公钥区域
%
% 输出两个核心文件：
%   1. 公钥二维码图片：public_qr.png
%   2. 密文数据文件  ：ciphertext.mat

clear; clc; close all;

%% ===== 参数 =====
MODULE_SIZE = 4;   % 二维码单模块像素大小
QUIET_ZONE  = 4;   % 外围留白模块数

%% ===== 手动加载原始图像 =====
[fileName, filePath] = uigetfile( ...
    {'*.png;*.jpg;*.jpeg;*.bmp;*.tif;*.tiff', 'Image Files (*.png,*.jpg,*.bmp,*.tif)'; ...
     '*.*', 'All Files (*.*)'}, ...
    '请选择要加密的原始图像');

if isequal(fileName, 0)
    error('未选择原始图像，程序终止。');
end

inputImage = fullfile(filePath, fileName);
I = im2double(imread(inputImage));
if ndims(I) == 2
    I = reshape(I, size(I,1), size(I,2), 1);
end
[M, N, C] = size(I);

fprintf('已加载原始图像：%s\n', inputImage);
fprintf('图像尺寸：%d x %d x %d\n', M, N, C);

%% ===== 频域变换 =====
F = zeros(M, N, C);
for k = 1:C
    F(:,:,k) = fftshift(fft2(I(:,:,k)));
end

%% ===== 手动随机框选频域公钥区域 =====
disp('请在频谱图上用鼠标拖拽一个矩形区域作为“公钥区域”。');
disp('建议不要选太大，否则公钥二维码会很大。');
rect = manual_pick_rect(log(1 + abs(F(:,:,1))));  % [x y w h], 1-based
x = rect(1); y = rect(2); w = rect(3); h = rect(4);

fprintf('已选择区域：x=%d, y=%d, w=%d, h=%d\n', x, y, w, h);

%% ===== 切分频谱 =====
A = F(y:y+h-1, x:x+w-1, :);   % 公钥频域块
F_rest = F;
F_rest(y:y+h-1, x:x+w-1, :) = 0;  % 剩余频谱

%% ===== 生成密文（空间域复数矩阵） =====
cipherSpatial = zeros(M, N, C);
for k = 1:C
    cipherSpatial(:,:,k) = ifft2(ifftshift(F_rest(:,:,k)));
end

%% ===== 公钥打包并生成二维码图片 =====
payloadBytes = pack_public_payload(A, [M, N, C], [x, y, w, h]);
qrImage = make_public_qr(payloadBytes, MODULE_SIZE, QUIET_ZONE);

%% ===== 手动选择保存路径 =====
[qrName, qrPath] = uiputfile({'*.png', 'PNG Image (*.png)'}, ...
    '保存公钥二维码图片', 'public_qr.png');
if isequal(qrName, 0)
    error('未保存公钥二维码图片，程序终止。');
end
outQrImage = fullfile(qrPath, qrName);

[cipherName, cipherPath] = uiputfile({'*.mat', 'MAT File (*.mat)'}, ...
    '保存密文数据文件', 'ciphertext.mat');
if isequal(cipherName, 0)
    error('未保存密文数据文件，程序终止。');
end
outCipherMat = fullfile(cipherPath, cipherName);

[previewName, previewPath] = uiputfile({'*.png', 'PNG Image (*.png)'}, ...
    '保存密文预览图（可选，建议保存）', 'cipher_preview.png');
if isequal(previewName, 0)
    outCipherPreview = '';
else
    outCipherPreview = fullfile(previewPath, previewName);
end

%% ===== 保存输出 =====
save(outCipherMat, 'cipherSpatial', 'M', 'N', 'C', '-v7.3');
imwrite(qrImage, outQrImage);

cipherPreview = normalize_complex_preview(cipherSpatial);
if ~isempty(outCipherPreview)
    imwrite(cipherPreview, outCipherPreview);
end

%% ===== 显示结果 =====
figure('Name', 'Sender Encryption Demo', 'Color', 'w');

subplot(2,2,1);
show_image(I);
title('Original image', 'Interpreter', 'none');

subplot(2,2,2);
imagesc(log(1 + abs(F(:,:,1)))); axis image off; colormap gray;
hold on;
rectangle('Position', [x, y, w, h], 'EdgeColor', 'r', 'LineWidth', 1.5);
title('Centered spectrum + selected public block', 'Interpreter', 'none');

subplot(2,2,3);
imshow(qrImage, []);
title('Public QR image', 'Interpreter', 'none');

subplot(2,2,4);
show_image(cipherPreview);
title('Cipher preview (not used for decryption)', 'Interpreter', 'none');

fprintf('\n[Encrypt] Done.\n');
fprintf('Input image      : %s\n', inputImage);
fprintf('Public QR image  : %s\n', outQrImage);
fprintf('Cipher MAT file  : %s\n', outCipherMat);
if ~isempty(outCipherPreview)
    fprintf('Cipher preview   : %s\n', outCipherPreview);
end

%% ===================== 本脚本用到的局部函数 =====================

% function rect = manual_pick_rect(specImg)
%     fig = figure('Name', 'Manual pick public region', 'Color', 'w');
%     ax = axes('Parent', fig);
%     imagesc(ax, specImg);
%     axis(ax, 'image');
%     axis(ax, 'on');
%     colormap(ax, gray);
% 
%     title(ax, { ...
%         '拖拽一个矩形作为公钥频域区域'; ...
%         '拖完后请双击矩形内部，或按 Enter 确认'; ...
%         '最小尺寸限制为 16×16'}, ...
%         'Interpreter', 'none');
% 
%     try
%         roi = drawrectangle(ax, 'Color', 'r', 'LineWidth', 1.5);
%         wait(roi);                  % 等待确认
%         pos = round(roi.Position);  % 不用 wait 的返回值，直接读 Position
%     catch
%         pos = round(getrect(ax));   % 老版本兼容
%     end
% 
%     if isempty(pos) || numel(pos) ~= 4
%         error('没有获取到有效框选区域。');
%     end
% 
%     x = max(1, pos(1));
%     y = max(1, pos(2));
%     w = max(16, pos(3));   % 最小宽度 16
%     h = max(16, pos(4));   % 最小高度 16
% 
%     [H, W] = size(specImg);
% 
%     if x + w - 1 > W
%         w = W - x + 1;
%     end
%     if y + h - 1 > H
%         h = H - y + 1;
%     end
% 
%     rect = [x, y, w, h];
%     fprintf('最终框选区域: x=%d, y=%d, w=%d, h=%d\n', x, y, w, h);
% 
%     if isvalid(fig)
%         close(fig);
%     end
% end

function rect = manual_pick_rect(specImg)
    [H, W] = size(specImg);

    % 先手动输入想要的框大小
    answer = inputdlg( ...
        {'请输入框选宽度 w（建议 32/48/64）:', ...
         '请输入框选高度 h（建议 32/48/64）:'}, ...
        '设置频域公钥区域大小', ...
        [1 40], ...
        {'32', '32'});

    if isempty(answer)
        error('未输入框选尺寸，程序终止。');
    end

    w = round(str2double(answer{1}));
    h = round(str2double(answer{2}));

    if isnan(w) || isnan(h) || w < 1 || h < 1
        error('输入的宽高无效。');
    end

    % 显示频谱图，让用户点击“中心点”
    fig = figure('Name', 'Select Public Region Center', 'Color', 'w');
    imagesc(specImg);
    axis image;
    colormap gray;
    colorbar;
    title({'请先用放大镜缩放到想看的区域'; ...
           '然后单击一次，作为公钥区域的中心点'}, ...
           'Interpreter', 'none');

    % 保留坐标轴，便于精确选点
    xlabel('X');
    ylabel('Y');

    [xc, yc] = ginput(1);

    if isempty(xc) || isempty(yc)
        error('未选择中心点。');
    end

    xc = round(xc);
    yc = round(yc);

    % 根据中心点和给定宽高，生成矩形
    x = round(xc - w/2);
    y = round(yc - h/2);

    % 边界修正
    x = max(1, x);
    y = max(1, y);

    if x + w - 1 > W
        x = W - w + 1;
    end
    if y + h - 1 > H
        y = H - h + 1;
    end

    x = max(1, x);
    y = max(1, y);

    % 预览最终框选区域
    hold on;
    rectangle('Position', [x, y, w, h], 'EdgeColor', 'r', 'LineWidth', 1.5);
    plot(xc, yc, 'r+', 'LineWidth', 1.5, 'MarkerSize', 10);

    disp(['最终框选区域: x=', num2str(x), ...
          ', y=', num2str(y), ...
          ', w=', num2str(w), ...
          ', h=', num2str(h)]);

    choice = questdlg('是否确认该区域？', '确认框选', ...
        '确认', '重新选', '确认');

    if strcmp(choice, '重新选')
        close(fig);
        rect = manual_pick_rect(specImg);
        return;
    end

    rect = [x, y, w, h];
    close(fig);
end



function bytes = pack_public_payload(A, imgSize, rect)
    M = imgSize(1); N = imgSize(2); C = imgSize(3);
    x = rect(1); y = rect(2); w = rect(3); h = rect(4);

    bytes = zeros(1, 0, 'uint8');

    bytes = [bytes, pack_u32(uint32(hex2dec('4F414551')))];
    bytes = [bytes, pack_u32(uint32(1))];
    bytes = [bytes, pack_u32(uint32(M))];
    bytes = [bytes, pack_u32(uint32(N))];
    bytes = [bytes, pack_u32(uint32(C))];
    bytes = [bytes, pack_u32(uint32(x))];
    bytes = [bytes, pack_u32(uint32(y))];
    bytes = [bytes, pack_u32(uint32(w))];
    bytes = [bytes, pack_u32(uint32(h))];

    for k = 1:C
        Ar = real(A(:,:,k));
        Ai = imag(A(:,:,k));

        [Qr, rmin, rmax] = quantize_to_u16(Ar);
        [Qi, imin, imax] = quantize_to_u16(Ai);

        bytes = [bytes, pack_single(single(rmin))];
        bytes = [bytes, pack_single(single(rmax))];
        bytes = [bytes, pack_single(single(imin))];
        bytes = [bytes, pack_single(single(imax))];

        bytes = [bytes, reshape(typecast(Qr(:).', 'uint8'), 1, [])];
        bytes = [bytes, reshape(typecast(Qi(:).', 'uint8'), 1, [])];
    end
end

function [Q, vmin, vmax] = quantize_to_u16(X)
    vmin = min(X(:));
    vmax = max(X(:));

    if abs(vmax - vmin) < eps
        Q = zeros(size(X), 'uint16');
    else
        Y = (X - vmin) ./ (vmax - vmin);
        Y = min(max(Y, 0), 1);
        Q = uint16(round(Y * 65535));
    end
end

function img = make_public_qr(payloadBytes, moduleSize, quietZone)
    lenBytes = uint32(numel(payloadBytes));
    bits = [bytes_to_bits(typecast(lenBytes, 'uint8')); bytes_to_bits(payloadBytes)];

    N = 29;
    while true
        mask = reserved_mask(N);
        cap = nnz(~mask);
        if cap >= numel(bits)
            break;
        end
        N = N + 4;
    end

    grid = false(N, N);
    grid = draw_finders(grid);

    dataMask = ~reserved_mask(N);
    idx = find(dataMask);
    grid(idx(1:numel(bits))) = logical(bits(:));

    canvas = false(N + 2*quietZone, N + 2*quietZone);
    canvas(quietZone+1:quietZone+N, quietZone+1:quietZone+N) = grid;

    big = kron(canvas, ones(moduleSize, moduleSize));
    img = uint8(~big) * 255;
end

function mask = reserved_mask(N)
    mask = false(N, N);
    b = 9;
    mask(1:b, 1:b) = true;
    mask(1:b, N-b+1:N) = true;
    mask(N-b+1:N, 1:b) = true;
end

function grid = draw_finders(grid)
    N = size(grid,1);
    finder = logical([ ...
        1 1 1 1 1 1 1; ...
        1 0 0 0 0 0 1; ...
        1 0 1 1 1 0 1; ...
        1 0 1 1 1 0 1; ...
        1 0 1 1 1 0 1; ...
        1 0 0 0 0 0 1; ...
        1 1 1 1 1 1 1]);

    grid(2:8, 2:8) = finder;
    grid(2:8, N-7:N-1) = finder;
    grid(N-7:N-1, 2:8) = finder;
end

function bits = bytes_to_bits(bytes)
    bytes = uint8(bytes(:));
    bits = zeros(numel(bytes) * 8, 1, 'uint8');
    p = 1;
    for i = 1:numel(bytes)
        b = bytes(i);
        for k = 8:-1:1
            bits(p) = bitget(b, k);
            p = p + 1;
        end
    end
end

function out = pack_u32(v)
    out = reshape(typecast(uint32(v), 'uint8'), 1, []);
end

function out = pack_single(v)
    out = reshape(typecast(single(v), 'uint8'), 1, []);
end

function show_image(I)
    if size(I,3) == 1
        imshow(I(:,:,1), []);
    else
        imshow(I);
    end
end

function P = normalize_complex_preview(C)
    P = abs(C);
    m = max(P(:));
    if m < eps
        m = 1;
    end
    P = P ./ m;
end
