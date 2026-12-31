function lim = contrast(a)
% Robust preview limits from a bounded sample, without a statistics toolbox.
v = double(a(1:max(1,ceil(numel(a)/200000)):end));
v = sort(v(isfinite(v)));
if isempty(v), lim = [0 1]; return; end
n = numel(v); tail = floor(n*0.005);
lim = [v(1+tail) v(n-tail)];
if lim(1)>=lim(2), lim = [v(1) v(n)]; end
if lim(1)>=lim(2), lim = v(1)+[-1 1]*max(1,eps(v(1))); end
end
