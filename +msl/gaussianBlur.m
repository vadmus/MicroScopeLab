function out = gaussianBlur(pixels,sigma)
%GAUSSIANBLUR Spatial Gaussian on one native image. No display mapping.
validateattributes(pixels,{'uint8','uint16','single','double'},{'real','nonempty','2d','finite'});
validateattributes(sigma,{'numeric'},{'real','finite','scalar','positive','<=',100});
sigma = double(sigma);
r = ceil(3*sigma);
x = (-r:r)/sigma;
g = exp(-0.5*x.^2);
g = g/sum(g);
% Replicate boundary pixels, including on images smaller than the kernel.
[ny,nx] = size(pixels);
a = double(pixels(:,max(1,min(nx,(1-r):(nx+r)))));
a = conv2(a,g,'valid');
out = single(conv2(a(max(1,min(ny,(1-r):(ny+r))),:),g.','valid'));
end
