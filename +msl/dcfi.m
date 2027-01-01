function [out,trace] = dcfi(read,n,mode,maxStep,progress)
%DCFI Estimate translations and integrate the common area of an XY series.
% read(k) returns one plane. Trace columns are applied dx, dy, normalized
% peak and competing-peak ratio. Positive X points right and Y down.
if nargin<5, progress = []; end
validateattributes(n,{'numeric'},{'scalar','real','finite','integer','>=',2});
validateattributes(maxStep,{'numeric'},{'scalar','real','finite','integer','positive'});
if ~ismember(mode,{'mean','sum'}), error('msl:Mode','Choose mean or sum.'); end
trace = zeros(n,4); trace(1,:) = [0 0 1 0];
for k=1:n
    if ~isempty(progress), progress(k-1,2*n); end
    a = double(read(k));
    if k==1
        [h,w] = size(a);
        if min(h,w)<8 || maxStep>=min(h,w)/2
            error('msl:Range','Предел сдвига должен быть меньше половины короткой стороны кадра.');
        end
        fy = ifftshift(-floor(h/2):ceil(h/2)-1).'/h;
        fx = ifftshift(-floor(w/2):ceil(w/2)-1)/w;
        r2 = fy.^2+fx.^2;
        weight = (1-exp(-r2/.011^2)).*exp(-r2/.24^2);
        taper = edgeWindow(h).'*edgeWindow(w);
        windowSum = sum(taper(:));
    end
    if ~isequal(size(a),[h w]) || ~isreal(a) || any(~isfinite(a(:)))
        error('msl:Frame','Кадр %d имеет другой размер или некорректные значения.',k);
    end
    a = a-a(1);
    a = (a-sum(a(:).*taper(:))/windowSum).*taper;
    spectrum = fft2(a);
    energy = sqrt(sum(abs(spectrum(:)).^2.*weight(:)));
    if ~isfinite(energy) || energy<=0
        error('msl:Flat','В кадре %d нет контраста для определения сдвига.',k);
    end
    spectrum = spectrum/energy;
    if k==1
        reference = spectrum;
        continue
    end
    % Locate a correlation peak close to the preceding correction. The
    % aligned average suppresses noise and stays in frame 1 coordinates.
    crossPower = reference.*conj(spectrum).*weight;
    correlation = real(ifft2(crossPower))*(h*w);
    previous = trace(k-1,1:2);
    offsets = -maxStep:maxStep;
    xs = round(previous(1))+offsets; ys = round(previous(2))+offsets;
    local = correlation(mod(ys,h)+1,mod(xs,w)+1);
    [~,index] = max(local(:));
    [iy,ix] = ind2sub(size(local),index);
    % Evaluate the inverse DFT only around the integer peak, at 1/20 px.
    fine = (-15:15)/20;
    x = xs(ix)+fine; y = ys(iy)+fine;
    values = real((exp(2i*pi*(y.'*fy.'))*crossPower)*exp(2i*pi*(fx.'*x)));
    [peak,index] = max(values(:));
    [iy,ix] = ind2sub(size(values),index);
    shift = round(20*[x(ix) y(iy)])/20;
    score = peak/sqrt(sum(abs(reference(:)).^2.*weight(:)));
    if ~isfinite(score) || score<.1 || any(abs(shift-previous)>maxStep+1e-8) || ...
            any([ix iy]==1) || any([ix iy]==numel(fine))
        error('msl:Registration',['Не удалось надёжно совместить кадр %d. ' ...
            'Проверьте контраст, предел сдвига и однородность серии.'],k);
    end
    local((xs-shift(1)).^2+(ys.'-shift(2)).^2 < 16) = 0;
    trace(k,:) = [shift score max(0,max(local(:)))/peak];
    phase = exp(-2i*pi*fy*shift(2))*exp(-2i*pi*fx*shift(1));
    reference = ((k-1)*reference+spectrum.*phase)/k;
end
% The Fourier domain is only used to measure drift. Interpolate originals
% on their common support so every output pixel has exactly n contributions.
first = 1+ceil(max(trace(:,1:2),[],1));
last = [w h]+floor(min(trace(:,1:2),[],1));
if any(last<first), error('msl:Overlap','Кадры не имеют общей области.'); end
cols = first(1):last(1); rows = first(2):last(2);
acc = zeros(numel(rows),numel(cols));
for k=1:n
    if ~isempty(progress), progress(n+k-1,2*n); end
    a = double(read(k));
    if ~isequal(size(a),[h w]) || any(~isfinite(a(:))) || ~isreal(a)
        error('msl:Frame','Изменение кадра %d во время интегрирования.',k);
    end
    delta = -trace(k,1:2); delta0 = floor(delta); frac = delta-delta0;
    xx = cols+delta0(1); yy = rows+delta0(2);
    q = a(:,xx)*(1-frac(1))+a(:,min(w,xx+1))*frac(1);
    acc = acc + (q(yy,:)*(1-frac(2))+q(min(h,yy+1),:)*frac(2));
end
if strcmp(mode,'mean'), acc = acc/n; end
out = single(acc);
if any(~isfinite(out(:))), error('msl:Range','Результат выходит за диапазон single.'); end
if ~isempty(progress), progress(2*n,2*n); end
end

function v = edgeWindow(n)
i = 0:n-1;
v = sin((pi/2)*min(1,min(i,n-1-i)/(.11*(n-1)))).^2;
end
