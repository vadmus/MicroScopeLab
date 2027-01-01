function result = saveEMD(source,destination,mode,progress)
%SAVEEMD Verified Velox copy. The input is never opened for writing.
%   msl.saveEMD('in.emd','out.emd','raw-only')
%   Modes: all (byte-identical), no-wiener, raw-only.
%   Use msl.saveEMD(layerSession,destination,'session') for live layers.
%   The optional progress(fraction,message) callback may throw to cancel.
if nargin<3, mode = 'all'; end
if nargin<4, progress = []; end
if ~isempty(progress) && ~isa(progress,'function_handle')
    error('msl:Options','Progress must be a function handle.');
end
mode = char(mode);
session = [];
if isa(source,'msl.LayerSession')
    session = source; source = session.Reader;
end
if ~any(strcmp(mode,{'all','no-wiener','raw-only'})) && ...
        ~(strcmp(mode,'session') && ~isempty(session))
    error('msl:Mode','Choose all, no-wiener or raw-only.');
end
if ~usejava('jvm'), error('msl:JVM','Saving safely requires the MATLAB JVM.'); end
if isa(source,'msl.VeloxReader'), source = source.File; end
destFile = java.io.File(char(destination));
if ~destFile.isAbsolute(), destFile = java.io.File(fullfile(pwd,char(destination))); end
dest = char(destFile.getAbsolutePath());
[parent,base,suffix] = fileparts(dest);
if ~strcmpi(suffix,'.emd') || isempty(base) || ~isfolder(parent)
    error('msl:Path','Choose a new .emd file inside an existing directory.');
end
if isfile(dest) || isfolder(dest) || destFile.exists()
    error('msl:Exists','Файл уже существует. Укажите новое имя для копии.');
end
staging = false;
notify(0,'Проверка структуры EMD');
reader = msl.VeloxReader(source); src = reader.File;
sourceFile = java.io.File(src);
if strcmpi(char(destFile.getCanonicalPath()),char(sourceFile.getCanonicalPath()))
    error('msl:Exists','The output must differ from the source.');
end
stamp = [sourceFile.length() sourceFile.lastModified()];
if isempty(session)
    plan = msl.emdPlan(reader,mode);
    plan.extra = [];
else
    plan = session.plan(mode,reader);
end
staging = ~isempty(plan.extra);
folder = tempname(parent);
[ok,msg,id] = mkdir(folder);
if ~ok || ~isempty(id), error('msl:Temp','Cannot reserve a temporary directory. %s',msg); end
guard = onCleanup(@() tidy(folder)); %#ok<NASGU>
tmp = fullfile(folder,'verified.emd');
if strcmp(plan.mode,'all')
    byteStream(src,tmp,false,@notify);
    byteStream(src,tmp,true,@notify);
    check = msl.VeloxReader(tmp);
    if ~isequaln(check.Catalog,reader.Catalog), error('msl:Verify','Catalog mismatch.'); end
else
    writeSelection(reader,tmp,plan,@notify);
    if plan.thumbnail, makeThumbnail(reader,tmp,folder); end
    notify(.47,'Повторное открытие копии');
    check = msl.VeloxReader(tmp);
    msl.emdPlan(check,'inspect');
    if ~isequaln(reader.Catalog(plan.keep),check.Catalog)
        error('msl:Verify','The image catalog does not match the plan.');
    end
    for j=1:numel(plan.rewrite)
        text = h5read(tmp,plan.rewrite{j});
        if iscell(text), text = text{1}; end
        if ~strcmp(char(text),plan.json{j})
            error('msl:Verify','JSON failed verification at %s.',plan.rewrite{j});
        end
    end
    verifyArrays(reader,check,@notify);
end
if staging
    staging = false;
    base = check.Catalog;
    for j=1:numel(plan.extra)
        layer = session.Series{plan.extra(j)};
        writeLayer(tmp,layer,j,numel(plan.extra),@notify);
        base(end+1) = layer.Descriptor; %#ok<AGROW>
    end
    check = msl.VeloxReader(tmp);
    if ~isempty(check.Notes) || ~isequaln(check.Catalog,base)
        error('msl:Verify','Processing history, order or image shape changed.');
    end
    if session.SafeGraph, msl.emdPlan(check,'inspect'); end
end
notify(1,'Завершение проверки');
if ~isequal(stamp,[sourceFile.length() sourceFile.lastModified()])
    error('msl:Changed','The source changed while it was being copied. No file saved.');
end
tmpFile = java.io.File(tmp);
result.file = dest; result.mode = mode;
result.kept = {check.Catalog.label}; result.removed = {reader.Catalog(plan.remove).label};
result.annotationsRemoved = plan.annotations;
result.framesVerified = sum([check.Catalog.count]); result.bytes = double(tmpFile.length());
% No REPLACE_EXISTING and no MATLAB movefile(...,'f'). The destination
% was never opened for writing. A late file conflict must not overwrite it.
try
    if ispc
        java.nio.file.Files.move(tmpFile.toPath(),destFile.toPath(),javaArray('java.nio.file.CopyOption',0));
    else
        % Exclusive creation even on POSIX systems where a rename may replace a file.
        java.nio.file.Files.createLink(destFile.toPath(),tmpFile.toPath());
    end
catch e
    if isfile(dest) || isfolder(dest), error('msl:Exists','Destination already exists.'); end
    rethrow(e)
end
    function notify(fraction,message)
        if ~isempty(progress)
            if staging, fraction = .55*fraction; end
            progress(fraction,message);
        end
    end
end

function writeLayer(tmp,layer,j,n,notify)
% Only touch the private staging copy.
d = layer.Descriptor;
integrated = strcmp(d.operation,'DCFI');
if integrated
    record = d.dcfi.record;
else
    parent = d; parent.path = d.parentPath;
    [~,record] = msl.blurDescriptor(parent,d.sigma,d.priority-4);
end
data = [d.path '/Data'];
h5create(tmp,data,[d.count d.width d.height],'Datatype','single', ...
    'ChunkSize',[1 min(512,d.width) min(512,d.height)]);
h5writeatt(tmp,d.path,'MicroScopeLab',jsonencode(record));
if integrated
    % Only the reference header belongs to this single-plane result.
    header = h5read(tmp,[d.parentPath '/Metadata'],[1 1],[1 d.metaBytes]);
    h5create(tmp,[d.path '/Metadata'],[1 d.metaBytes],'Datatype',class(header));
    h5write(tmp,[d.path '/Metadata'],reshape(header,1,[]));
    h5create(tmp,[d.path '/FrameLookupTable'],1,'Datatype','uint32');
    h5write(tmp,[d.path '/FrameLookupTable'],uint32(0));
    h5create(tmp,[d.path '/Registration'],[4 record.frames],'Datatype','double');
    h5write(tmp,[d.path '/Registration'],d.dcfi.trace.');
    checkBits(d.dcfi.trace.',h5read(tmp,[d.path '/Registration']),d.path);
else
    copyHeaders(tmp,d);
end
for k=1:d.count
    notify(.55+.44*((j-1)+(k-1)/d.count)/n, ...
        sprintf('%s    %d / %d    ·    кадр %d / %d',d.operation,j,n,k,d.count));
    a = layer.pixels(k);
    offset = [k 1 1]; slab = [1 d.width d.height];
    values = reshape(a.',slab);
    h5write(tmp,data,values,offset,slab);
    checkBits(values,reshape(h5read(tmp,data,offset,slab),slab),data);
end
for field = {'Metadata','FrameLookupTable'}
    src = [d.parentPath '/' field{1}]; dst = [d.path '/' field{1}];
    if strcmp(field{1},'Metadata')
        for k=1:d.metaFrames
            start = [k 1]; count = [1 d.metaBytes];
            checkBits(h5read(tmp,src,start,count),h5read(tmp,dst,start,count),dst);
        end
    elseif integrated
        checkBits(uint32(0),h5read(tmp,dst),dst);
    else
        checkBits(h5read(tmp,src),h5read(tmp,dst),dst);
    end
end
end

function copyHeaders(tmp,d)
fid = H5F.open(tmp,'H5F_ACC_RDWR','H5P_DEFAULT');
closeFile = onCleanup(@() H5F.close(fid)); %#ok<NASGU>
for field = {'Metadata','FrameLookupTable'}
    src = [d.parentPath '/' field{1}]; dst = [d.path '/' field{1}];
    localStorage(fid,src);
    H5O.copy(fid,src,fid,dst,'H5P_DEFAULT','H5P_DEFAULT');
end
end

function byteStream(src,tmp,compare,notify)
a = fopen(src,'rb');
if a<0, error('msl:IO','Cannot read the original.'); end
ga = onCleanup(@() fclose(a)); %#ok<NASGU>
if compare, access = 'rb'; else, access = 'wb'; end
b = fopen(tmp,access);
if b<0, error('msl:IO','Cannot open the staged copy.'); end
gb = onCleanup(@() fclose(b)); %#ok<NASGU>
file = java.io.File(src); bytes = double(file.length()); done = 0;
while done<bytes
    n = min(4*1024^2,bytes-done);
    data = fread(a,n,'*uint8');
    if numel(data)~=n, error('msl:IO','Incomplete source read.'); end
    if compare
        if ~isequal(data,fread(b,n,'*uint8')), error('msl:Verify','Copy differs from source.'); end
    elseif fwrite(b,data,'uint8')~=n
        error('msl:IO','Incomplete write.');
    end
    done = done+n;
    notify(.49*(double(compare)+done/bytes),'Точное копирование и побайтовая проверка');
end
if compare && ~isempty(fread(b,1)), error('msl:Verify','Extra bytes at EOF.'); end
end

function writeSelection(reader,tmp,plan,notify)
src = H5F.open(reader.File,'H5F_ACC_RDONLY','H5P_DEFAULT');
gs = onCleanup(@() H5F.close(src)); %#ok<NASGU>
dst = H5F.create(tmp,'H5F_ACC_EXCL','H5P_DEFAULT','H5P_DEFAULT');
gd = onCleanup(@() H5F.close(dst)); %#ok<NASGU>
lc = H5P.create('H5P_LINK_CREATE');
gl = onCleanup(@() H5P.close(lc)); %#ok<NASGU>
H5P.set_create_intermediate_group(lc,true);
for j=1:numel(plan.copy)
    path = plan.copy{j};
    notify(.02+.42*(j-1)/numel(plan.copy),'Копирование выбранных объектов HDF5');
    % Reject datasets referencing storage outside this file before copying.
    if startsWith(path,'/Data/Image/')
        names = {'Data','Metadata','FrameLookupTable'};
        item = reader.Catalog(strcmp({reader.Catalog.path},path));
        if strcmp(item.operation,'DCFI'), names{end+1} = 'Registration'; end
        for name = names
            localStorage(src,[path '/' name{1}]);
        end
    else
        localStorage(src,path);
    end
    % Copy a complete image group including chunking, metadata and LUT.
    H5O.copy(src,path,dst,path,'H5P_DEFAULT',lc);
    idx = find(strcmp(plan.rewrite,path),1);
    if ~isempty(idx), writeJSON(dst,path,plan.json{idx}); end
end
H5F.flush(dst,'H5F_SCOPE_GLOBAL');
end

function localStorage(fid,path)
d = H5D.open(fid,path); gd = onCleanup(@() H5D.close(d)); %#ok<NASGU>
p = H5D.get_create_plist(d); gp = onCleanup(@() H5P.close(p)); %#ok<NASGU>
if H5P.get_external_count(p)~=0 || H5P.get_layout(p)>2
    error('msl:UnsafeGraph','External and virtual datasets require an exact copy.');
end
end

function writeJSON(fid,path,value)
d = H5D.open(fid,path); gd = onCleanup(@() H5D.close(d)); %#ok<NASGU>
t = H5D.get_type(d); gt = onCleanup(@() H5T.close(t)); %#ok<NASGU>
s = H5D.get_space(d); gs = onCleanup(@() H5S.close(s)); %#ok<NASGU>
[ndims,dims] = H5S.get_simple_extent_dims(s);
if ~H5T.is_variable_str(t) || ndims~=1 || prod(dims)~=1
    error('msl:UnsafeGraph','Expected one variable-length JSON string at %s.',path);
end
H5D.write(d,t,'H5S_ALL','H5S_ALL','H5P_DEFAULT',{value});
end

function makeThumbnail(reader,tmp,folder)
% A stale preview can depict the removed layer. Only the preview is 8-bit.
a = reader.readPixels(1,1);
step = max(1,ceil(max(size(a))/1024));
a = a(1:step:end,1:step:end); lim = msl.contrast(a);
v = uint8(255*max(0,min(1,(double(a)-lim(1))/diff(lim))));
jpeg = fullfile(folder,'preview.jpg');
imwrite(v,jpeg,'jpg','Quality',90);
f = fopen(jpeg,'rb');
if f<0, error('msl:IO','Cannot read thumbnail.'); end
c = onCleanup(@() fclose(f)); %#ok<NASGU>
bytes = fread(f,Inf,'*uint8');
h5create(tmp,'/Thumbnail.jpg',numel(bytes),'Datatype','uint8','ChunkSize',numel(bytes));
h5write(tmp,'/Thumbnail.jpg',bytes);
b = h5read(tmp,'/Thumbnail.jpg');
if ~isequal(bytes,b(:)), error('msl:Verify','Thumbnail verification failed.'); end
end

function verifyArrays(reader,check,notify)
frames = sum([check.Catalog.count]); done = 0;
for d = check.Catalog
    names = {'Data','Metadata','FrameLookupTable'};
    if strcmp(d.operation,'DCFI'), names{end+1} = 'Registration'; end
    for name = names
        path = [d.path '/' name{1}];
        a = h5info(reader.File,path); b = h5info(check.File,path);
        if ~isequaln(a.Dataspace,b.Dataspace) || ~isequaln(a.Datatype,b.Datatype) || ...
                ~isequaln(a.ChunkSize,b.ChunkSize)
            error('msl:Verify','Array definition changed at %s.',path);
        end
        if strcmp(name{1},'FrameLookupTable')
            checkBits(h5read(reader.File,path),h5read(check.File,path),path);
            continue
        end
        n = double(a.Dataspace.Size(:).'); block = n; block(1) = 1;
        for k=1:n(1)
            offset = ones(size(n)); offset(1) = k;
            checkBits(h5read(reader.File,path,offset,block),h5read(check.File,path,offset,block),path);
            if strcmp(name{1},'Data'), done = done+1; end
            notify(.49+.5*done/frames,sprintf('Проверка %s  %d / %d',name{1},k,n(1)));
        end
    end
end
end
function checkBits(a,b,path)
if ~strcmp(class(a),class(b)) || ~isequal(size(a),size(b)) || ...
        ~isequal(typecast(a(:),'uint8'),typecast(b(:),'uint8'))
    error('msl:Verify','Array verification failed at %s.',path);
end
end
function tidy(folder)
for file = {'verified.emd','preview.jpg'}
    f = fullfile(folder,file{1}); if isfile(f), delete(f); end
end
[~,~] = rmdir(folder);
end
