function smokeViewer
% Run on MATLAB Desktop to exercise UI creation, frame navigation and dataset switching.
f = demoMicroScopeLab();
cleanup = onCleanup(@() delete(f)); %#ok<NASGU>
drawnow
% The top level must use MATLAB menus attached directly to the figure.
file = nativeMenu(f,'fileMenu','File');
nativeMenu(f,'layersMenu','Layers');
processing = nativeMenu(f,'processingMenu','Processing');
about = nativeMenu(f,'aboutMenu','About');
for tag = {'openFile','saveAs','saveOriginal','export','closeFile'}
    command = findall(file,'Type','uimenu','Tag',tag{1});
    assert(isscalar(command) && isequal(command.Parent,file) && ...
        isa(command.MenuSelectedFcn,'function_handle'));
end
openItem = findall(file,'Tag','openFile');
assert(strcmp(file.Enable,'on') && strcmp(openItem.Enable,'on'));
assert(isscalar(findall(about,'Type','uimenu','Tag','aboutMSL')));
dcfi = findall(processing,'Type','uimenu','Tag','dcfi');
assert(isscalar(dcfi) && strcmp(dcfi.Enable,'on'));
im = findall(f,'Tag','frameImage');
assert(isscalar(im) && isequal(size(im.CData),[96 160]) && im.CData(1,2)==1001);
k = findall(f,'Tag','frameNumber'); k.Value = 3;
feval(k.ValueChangedFcn,k,[]); drawnow
assert(im.CData(2,1)==3003);
menu = findall(f,'Tag','datasets'); menu.Value = menu.Items{2};
feval(menu.ValueChangedFcn,menu,[]); drawnow
assert(isa(im.CData,'single') && im.CData(1,1)==single(-25.25));
assert(strcmp(dcfi.Enable,'off'));
inspector = findall(f,'Tag','inspector');
inspector.Value = inspector.Items{2}; feval(inspector.ValueChangedFcn,inspector,[]);
panel = findall(f,'Tag','metadataPanel');
assert(strcmp(panel.Visible,'on'));
inspector.Value = inspector.Items{1}; feval(inspector.ValueChangedFcn,inspector,[]);
assert(strcmp(panel.Visible,'off'));
assert(isscalar(findall(f,'Tag','gaussianBlur')));
invoke(f,'hideLayer'); assert(numel(menu.Items)==1);
invoke(f,'undoLayer'); assert(numel(menu.Items)==2);
invoke(f,'closeFile'); assert(isvalid(f) && strcmp(menu.Enable,'off'));
assert(strcmp(dcfi.Enable,'off'));
assert(strcmp(file.Enable,'on') && strcmp(openItem.Enable,'on'));
assert(strcmp(processing.Enable,'off') && strcmp(about.Enable,'on'));
invoke(f,'aboutMSL');
win = findall(groot,'Tag','aboutDialog');
assert(isscalar(win));
guard = onCleanup(@() delete(win)); %#ok<NASGU>
v = findall(win,'Tag','aboutVersion');
assert(strcmp(v.Text,'0.2.2'));
disp('PASS   Desktop viewer');
end

function item = nativeMenu(f,tag,label)
item = findall(f,'Type','uimenu','Tag',tag);
assert(isscalar(item) && isequal(item.Parent,f) && strcmp(item.Text,label));
end

function invoke(f,tag)
item = findall(f,'Tag',tag);
assert(isscalar(item) && strcmp(item.Enable,'on'));
feval(item.MenuSelectedFcn,item,[]); drawnow
end
