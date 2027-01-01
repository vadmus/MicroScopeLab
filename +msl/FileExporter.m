classdef FileExporter < msl.Exporter
    % Export a fresh directory. No pre-existing target is ever opened for writing.
    methods
        function manifest = write(~,series,indices,destination,options)
            if nargin<5, options = struct(); end
            d = series.Descriptor;
            validateattributes(indices,{'numeric'},{'vector','integer','nonempty','>=',1,'<=',d.count});
            indices = double(indices(:).');
            if numel(unique(indices))~=numel(indices), error('msl:Repeat','Duplicate frame indices.'); end
            opt = defaults(options);
            if strcmp(opt.format,'png') && strcmp(d.type,'single')
                error('msl:PngFloat','For single use TIFF, RAW or PNG preview.');
            end
            destination = char(destination);
            [parent,leaf,ext] = fileparts(destination);
            if isempty(parent), parent = pwd; end
            if isempty([leaf ext]) || ~isfolder(parent)
                error('msl:Path','Select a new subdirectory in an existing folder.');
            end
            if isfile(destination) || isfolder(destination)
                error('msl:Exists','Destination already exists. Select a new folder name.');
            end
            % Reserve the new folder. A manifest is written only on success.
            [ok,msg,id] = mkdir(destination);
            if ~ok || ~isempty(id), error('msl:Path','Cannot create output folder. %s',msg); end
            try
                manifest = writeFiles(series,indices,destination,opt);
                writeText(fullfile(destination,'manifest.json'),jsonencode(manifest,'PrettyPrint',true));
            catch e
                % Remove only our known generated files, never recurse into other content.
                cleanPartial(destination,indices);
                rethrow(e)
            end
        end
    end
end

function opt = defaults(input)
opt = struct('format','tiff','limits',[],'includeMetadata',false,'progress',[]);
for f = fieldnames(input).'
    key = f{1};
    if ~isfield(opt,key), error('msl:Option','Unknown option %s.',key); end
    opt.(key) = input.(key);
end
opt.format = validatestring(opt.format,{'tiff','bigtiff','raw','png','png-view','jpeg'});
if ~isempty(opt.limits)
    validateattributes(opt.limits,{'numeric'},{'vector','real','finite','numel',2,'increasing'});
    opt.limits = double(opt.limits(:).');
end
validateattributes(opt.includeMetadata,{'logical'},{'scalar'});
if ~isempty(opt.progress) && ~isa(opt.progress,'function_handle')
    error('msl:Option','progress must be a function handle.');
end
end

function out = writeFiles(series,indices,dest,opt)
d = series.Descriptor; n = numel(indices);
bytes = struct('uint8',1,'uint16',2,'single',4);
bpp = bytes.(d.type);
out = struct('software','MicroScope Lab 0.2.1','dataset',d.path, ...
    'label',d.label,'operation',d.operation,'format',opt.format, ...
    'width',d.width,'height',d.height,'count',n,'type',d.type,'outputType',d.type, ...
    'sourceIndices',indices,'pixelOrigin','top left, x right, y down; 1-based', ...
    'byteOrder','','storage','','displayWindow',[],'metadataIncluded',opt.includeMetadata);
if strcmp(d.operation,'DCFI')
    out.processing = d.dcfi.record;
    out.processing.registration = d.dcfi.trace;
elseif strcmp(d.operation,'GaussianBlur')
    out.processing = struct('parentPath',d.parentPath,'sigmaPx',d.sigma, ...
        'radiusPx',ceil(3*d.sigma),'boundary','replicate','axes','XY');
end
isView = ismember(opt.format,{'jpeg','png-view'});
if isView
    if isempty(opt.limits)
        first = series.frame(indices(1)); opt.limits = msl.contrast(first.Pixels);
        clear first
    end
    out.displayWindow = opt.limits; out.outputType = 'uint8';
end
switch opt.format
    case {'tiff','bigtiff'}
        % Conservative allowance for IFDs, descriptions and strip offsets.
        estimate = n*(d.width*d.height*bpp + 65536 + 16*ceil(d.height/128));
        mode = 'w';
        if strcmp(opt.format,'bigtiff') || estimate>=3.8e9
            mode = 'w8'; out.format = 'bigtiff';
        end
        out.storage = 'frames.tif'; t = Tiff(fullfile(dest,out.storage),mode);
        guard = onCleanup(@() close(t)); %#ok<NASGU>
    case 'raw'
        out.storage = 'frames.raw'; out.byteOrder = 'little-endian';
        out.layout = '[frame,row,column] C contiguous; no header; x fastest';
        [fid,msg] = fopen(fullfile(dest,out.storage),'wb','ieee-le');
        if fid<0, error('msl:Raw','%s',msg); end
        guard = onCleanup(@() fclose(fid)); %#ok<NASGU>
    case {'png','png-view'}
        out.storage = 'frame_%06d.png';
    case 'jpeg'
        out.storage = 'frame_%06d.jpg'; out.quality = 95;
end
out.frames = cell(1,n);
for j=1:n
    if ~isempty(opt.progress), opt.progress(j-1,n); end
    k = indices(j);
    doc = series.frame(k); a = doc.Pixels;
    entry = struct('index',k,'position',j,'original',doc.Original, ...
        'working',doc.Calibration,'metadataIssue',doc.MetadataIssue);
    if opt.includeMetadata && ~isempty(doc.MetadataText)
        if isempty(doc.MetadataIssue)
            entry.metadata = sprintf('metadata_%06d.json',k);
        else
            entry.metadata = sprintf('metadata_%06d.txt',k);
        end
        writeText(fullfile(dest,entry.metadata),doc.MetadataText);
    end
    switch opt.format
        case {'tiff','bigtiff'}
            if j>1, writeDirectory(t); end
            tags = pageTags(doc,bpp);
            setTag(t,tags);
            write(t,a);
        case 'raw'
            % Transpose once for fwrite's column-major traversal.
            if fwrite(fid,a.',class(a))~=numel(a)
                error('msl:Raw','Incomplete RAW write at frame %d.',k);
            end
        case 'png'
            imwrite(a,fullfile(dest,sprintf(out.storage,k)),'png');
        case {'png-view','jpeg'}
            z = (double(a)-opt.limits(1))/diff(opt.limits);
            z(~isfinite(z)) = 0; display8 = uint8(255*max(0,min(1,z)));
            file = fullfile(dest,sprintf(out.storage,k));
            if strcmp(opt.format,'jpeg')
                imwrite(display8,file,'jpg','Quality',out.quality);
            else
                imwrite(display8,file,'png');
            end
    end
    out.frames{j} = entry;
end
clear guard
if strcmp(opt.format,'raw')
    stat = dir(fullfile(dest,out.storage));
    if stat.bytes~=d.height*d.width*bpp*n, error('msl:Raw','RAW length mismatch.'); end
end
if ~isempty(opt.progress), opt.progress(n,n); end
end

function tag = pageTags(doc,bpp)
a = doc.Pixels; c = doc.Calibration;
tag.ImageLength = size(a,1); tag.ImageWidth = size(a,2);
tag.Photometric = Tiff.Photometric.MinIsBlack;
tag.SamplesPerPixel = 1; tag.BitsPerSample = 8*bpp;
tag.RowsPerStrip = min(size(a,1),128);
tag.PlanarConfiguration = Tiff.PlanarConfiguration.Chunky;
tag.Compression = Tiff.Compression.None;
tag.SampleFormat = Tiff.SampleFormat.UInt;
if isa(a,'single'), tag.SampleFormat = Tiff.SampleFormat.IEEEFP; end
tag.Software = 'MicroScope Lab 0.2.1';
tag.ImageDescription = jsonencode(struct('frame',doc.Index,'working',c,'original',doc.Original));
if ~strcmp(c.unit,'px')
    [f,kind] = msl.Calibration.scale(c.unit);
    density = 0.01./(f*[c.x c.y]);
    if kind==1 && all(density>=1e-6 & density<4.29e9)
        tag.ResolutionUnit = Tiff.ResolutionUnit.Centimeter;
        tag.XResolution = density(1); tag.YResolution = density(2);
    end
end
end

function writeText(file,body)
[fid,msg] = fopen(file,'wb');
if fid<0, error('msl:Text','%s',msg); end
cleanup = onCleanup(@() fclose(fid)); %#ok<NASGU>
b = unicode2native(body,'UTF-8');
if fwrite(fid,b,'uint8')~=numel(b), error('msl:Text','Incomplete JSON write.'); end
end

function cleanPartial(dest,indices)
names = {'manifest.json','frames.raw','frames.tif'};
for k=indices
    names = [names {sprintf('frame_%06d.png',k),sprintf('frame_%06d.jpg',k), ...
        sprintf('metadata_%06d.json',k),sprintf('metadata_%06d.txt',k)}]; %#ok<AGROW>
end
for j=1:numel(names)
    name = fullfile(dest,names{j});
    if isfile(name), delete(name); end
end
[~,~] = rmdir(dest);
end
