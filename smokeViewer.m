function smokeViewer
% Run on MATLAB Desktop to exercise UI creation, frame navigation and dataset switching.
f = demoMicroScopeLab();
cleanup = onCleanup(@() delete(f)); %#ok<NASGU>
drawnow
im = findall(f,'Tag','frameImage');
assert(isscalar(im) && isequal(size(im.CData),[96 160]) && im.CData(1,2)==1001);
k = findall(f,'Tag','frameNumber'); k.Value = 3;
feval(k.ValueChangedFcn,k,[]); drawnow
assert(im.CData(2,1)==3003);
menu = findall(f,'Tag','datasets'); menu.Value = menu.Items{2};
feval(menu.ValueChangedFcn,menu,[]); drawnow
assert(isa(im.CData,'single') && im.CData(1,1)==single(-25.25));
disp('PASS   Desktop viewer');
end
