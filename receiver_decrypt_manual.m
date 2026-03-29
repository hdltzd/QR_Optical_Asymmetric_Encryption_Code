%% receiver_decrypt_manual.m
% 接收方：通过“公钥二维码图片 + 密文 MAT 文件”恢复原始图像
% 新增：
% 1) 手动加载公钥二维码图片（uigetfile）
% 2) 手动加载密文 MAT 文件（uigetfile）
% 3) 手动选择恢复图像保存路径（uiputfile）

clear; clc; close all;

%% ===== 参数 =====
MODULE_SIZE = 4;
QUIET_ZONE  = 4;

%% ===== 手动加载公钥二维码 =====
[qrName, qrPath] = uigetfile( ...
    {'*.png;*.jpg;*.jpeg;*.bmp;*.tif;*.tiff', 'Image Files (*.png,*.jpg,*.bmp,*.tif)'; ...
     '*.*', 'All Files (*.*)'}, ...
    '请选择公钥二维码图片');

if isequal(qrName, 0)
    error('未选择公钥二维码图片，程序终止。');
end
publicQrImage = fullfile(qrPath, qrName);

%% ===== 手动加载密文数据 =====
[cipherName, cipherPath] = uigetfile({'*.mat', 'MAT File (*.mat)'}, ...
    '请选择密文 MAT 文件');

if isequal(cipherName, 0)
    error('未选择密文 MAT 文件，程序终止。');
end
cipherMatFile = fullfile(cipherPath, cipherName);

fprintf('已加载公钥二维码：%s\n', publicQrImage);
fprintf('已加载密文文件  ：%s\n', cipherMatFile);

%% ===== 读取密文 =====
S = load(cipherMatFile);
cipherSpatial = S.cipherSpatial;
M = S.M; N = S.N; C = S.C;

%% ===== 读取并解码公钥二维码 =====
payloadBytes = read_public_qr(publicQrImage, MODULE_SIZE, QUIET_ZONE);
pub = unpack_public_payload(payloadBytes);

if pub.M ~= M || pub.N ~= N || pub.C ~= C
    error('公钥二维码中的尺寸信息与密文文件不匹配。');
end

x = pub.x; y = pub.y; w = pub.w; h = pub.h;
A = pub.A;

%% ===== 密文转回频域 =====
F_rest = zeros(M, N, C);
for k = 1:C
    F_rest(:,:,k) = fftshift(fft2(cipherSpatial(:,:,k)));
end

%% ===== 频谱补全 =====
F_full = F_rest;
F_full(y:y+h-1, x:x+w-1, :) = A;

%% ===== 恢复图像 =====
Irec = zeros(M, N, C);
for k = 1:C
    Irec(:,:,k) = real(ifft2(ifftshift(F_full(:,:,k))));
end

Irec = min(max(Irec, 0), 1);

%% ===== 手动选择恢复图像保存路径 =====
[saveName, savePath] = uiputfile({'*.png', 'PNG Image (*.png)'}, ...
    '保存恢复图像', 'recovered.png');
if isequal(saveName, 0)
    error('未保存恢复图像，程序终止。');
end
outRecovered = fullfile(savePath, saveName);

if C == 1
    imwrite(Irec(:,:,1), outRecovered);
else
    imwrite(Irec, outRecovered);
end

%% ===== 显示结果 =====
figure('Name', 'Receiver Decryption Demo', 'Color', 'w');

subplot(1,3,1);
imshow(imread(publicQrImage), []);
title('Public QR image', 'Interpreter', 'none');

subplot(1,3,2);
show_cipher_preview(cipherSpatial);
title('Cipher visualization', 'Interpreter', 'none');

subplot(1,3,3);
show_image(Irec);
title('Recovered image', 'Interpreter', 'none');

fprintf('\n[Decrypt] Done.\n');
fprintf('Public QR image : %s\n', publicQrImage);
fprintf('Cipher MAT file : %s\n', cipherMatFile);
fprintf('Recovered image : %s\n', outRecovered);

%% ===================== 本脚本用到的局部函数 =====================

function payloadBytes = read_public_qr(filename, moduleSize, quietZone)
    img = imread(filename);
    if ndims(img) == 3
        img = rgb2gray(img);
    end
    bw = img < 128;

    H = size(bw,1);
    W = size(bw,2);
    if mod(H, moduleSize) ~= 0 || mod(W, moduleSize) ~= 0
        error('二维码图片尺寸与 MODULE_SIZE 不匹配，请不要缩放公钥二维码图片。');
    end

    mh = H / moduleSize;
    mw = W / moduleSize;
    if mh ~= mw
        error('二维码图片不是正方形模块网格。');
    end

    moduleGrid = false(mh, mw);
    rc = ceil(moduleSize / 2);
    for r = 1:mh
        rr = (r-1) * moduleSize + rc;
        for c = 1:mw
            cc = (c-1) * moduleSize + rc;
            moduleGrid(r,c) = bw(rr,cc);
        end
    end

    if mh <= 2*quietZone
        error('二维码留白区参数不正确。');
    end

    grid = moduleGrid(quietZone+1:end-quietZone, quietZone+1:end-quietZone);
    N = size(grid,1);

    mask = reserved_mask(N);
    bits = uint8(grid(~mask));

    if numel(bits) < 32
        error('二维码数据长度不足。');
    end

    lenBytes = bytes_to_u32(bits_to_bytes(bits(1:32)));
    needBits = 32 + double(lenBytes) * 8;

    if numel(bits) < needBits
        error('二维码中有效数据不足，可能图片被改动或损坏。');
    end

    payloadBits = bits(33:needBits);
    payloadBytes = bits_to_bytes(payloadBits);
end

function pub = unpack_public_payload(bytes)
    idx = 1;

    [magic, idx] = read_u32(bytes, idx);
    [~, idx] = read_u32(bytes, idx);
    [M, idx] = read_u32(bytes, idx);
    [N, idx] = read_u32(bytes, idx);
    [C, idx] = read_u32(bytes, idx);
    [x, idx] = read_u32(bytes, idx);
    [y, idx] = read_u32(bytes, idx);
    [w, idx] = read_u32(bytes, idx);
    [h, idx] = read_u32(bytes, idx);

    if magic ~= uint32(hex2dec('4F414551'))
        error('公钥二维码 magic 校验失败。');
    end

    A = zeros(double(h), double(w), double(C));

    for k = 1:double(C)
        [rmin, idx] = read_single(bytes, idx);
        [rmax, idx] = read_single(bytes, idx);
        [imin, idx] = read_single(bytes, idx);
        [imax, idx] = read_single(bytes, idx);

        numelBlk = double(h) * double(w);

        [Qr, idx] = read_u16_array(bytes, idx, numelBlk);
        [Qi, idx] = read_u16_array(bytes, idx, numelBlk);

        Ar = dequantize_from_u16(Qr, rmin, rmax, [double(h), double(w)]);
        Ai = dequantize_from_u16(Qi, imin, imax, [double(h), double(w)]);
        A(:,:,k) = complex(Ar, Ai);
    end

    pub = struct( ...
        'M', double(M), ...
        'N', double(N), ...
        'C', double(C), ...
        'x', double(x), ...
        'y', double(y), ...
        'w', double(w), ...
        'h', double(h), ...
        'A', A);
end

function X = dequantize_from_u16(Q, vmin, vmax, outSize)
    Q = double(Q);
    if abs(double(vmax) - double(vmin)) < eps
        X = ones(outSize) * double(vmin);
    else
        X = Q / 65535;
        X = X * (double(vmax) - double(vmin)) + double(vmin);
        X = reshape(X, outSize);
    end
end

function mask = reserved_mask(N)
    mask = false(N, N);
    b = 9;
    mask(1:b, 1:b) = true;
    mask(1:b, N-b+1:N) = true;
    mask(N-b+1:N, 1:b) = true;
end

function bytes = bits_to_bytes(bits)
    bits = uint8(bits(:));
    if mod(numel(bits), 8) ~= 0
        error('比特数不是 8 的整数倍。');
    end

    n = numel(bits) / 8;
    bytes = zeros(1, n, 'uint8');
    p = 1;
    for i = 1:n
        v = uint8(0);
        for k = 8:-1:1
            v = bitor(v, bitshift(bits(p), k-1));
            p = p + 1;
        end
        bytes(i) = v;
    end
end

function v = bytes_to_u32(bytes4)
    if numel(bytes4) ~= 4
        error('u32 解析失败：字节数不为 4。');
    end
    v = typecast(uint8(bytes4), 'uint32');
end

function [v, idx] = read_u32(bytes, idx)
    v = typecast(uint8(bytes(idx:idx+3)), 'uint32');
    idx = idx + 4;
end

function [v, idx] = read_single(bytes, idx)
    v = typecast(uint8(bytes(idx:idx+3)), 'single');
    idx = idx + 4;
end

function [arr, idx] = read_u16_array(bytes, idx, n)
    raw = uint8(bytes(idx:idx + 2*n - 1));
    arr = typecast(raw, 'uint16');
    idx = idx + 2*n;
end

function show_image(I)
    if size(I,3) == 1
        imshow(I(:,:,1), []);
    else
        imshow(I);
    end
end

function show_cipher_preview(C)
    P = abs(C);
    m = max(P(:));
    if m < eps
        m = 1;
    end
    P = P / m;
    show_image(P);
end
