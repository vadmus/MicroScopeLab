classdef VeloxReader < msl.DataReader
    % Read-only, on-demand access to Velox v9 scalar images.
    properties (SetAccess = private)
        Tree
        Version
        Notes = {}
    end
    methods
        function obj = VeloxReader(file)
            [ok,info] = fileattrib(char(file));
            if ~ok || ~isscalar(info) || info.directory
                error('msl:File','Select one existing EMD file.');
            end
            obj.File = info.Name;
            obj.Tree = h5info(obj.File);
            try
                v = readJSON(obj.File,'/Version');
                if ~strcmpi(v.format,'Velox'), error('msl:Format','Expected Velox.'); end
                obj.Version = char(string(v.version));
            catch
                error('msl:Format','Expected a Velox EMD with a JSON /Version record.');
            end
            if ~strcmp(obj.Version,'9')
                error('msl:Version','Velox version %s. This version supports v9.',obj.Version);
            end
            images = findGroup(obj.Tree,'/Data/Image');
            if isempty(images), error('msl:NoImages','Missing /Data/Image.'); end
            % Link by the actual HDF5 path. UUID order is unrelated to acquisition order.
            labels = collectRecords(obj,'/Presentation/Displays/ImageDisplay');
            ops = {'StemInputOperation','IntegrationOperation','ImageFilteringOperation'};
            records = cell(size(ops));
            for j=1:numel(ops)
                records{j} = collectRecords(obj,['/Operations/' ops{j}]);
            end
            cat = struct([]);
            for i=1:numel(images.Groups)
                g = images.Groups(i);
                try
                    item = describe(obj,g,ops,records,labels);
                    if isempty(cat), cat = item; else, cat(end+1) = item; end %#ok<AGROW>
                catch e
                    obj.Notes{end+1} = sprintf('%s: %s',g.Name,e.message);
                end
            end
            if isempty(cat)
                error('msl:NoImages','No supported image datasets. %s',strjoin(obj.Notes,' '));
            end
            % HDF5 iteration order is not guaranteed. Numbered processing
            % groups need their parents decoded before their children.
            [~,order] = sort({cat.path});
            cat = cat(order);
            [~,order] = sort([cat.priority]);
            cat = cat(order);
            % Interpret only our reserved image groups, in creation order.
            % A malformed extension must never relabel a vendor acquisition.
            for j=1:numel(cat)
                path = cat(j).path;
                if isempty(regexp(path,'^/Data/Image/msl-[0-9]{8}$','once')), continue; end
                g = findGroup(obj.Tree,path);
                if isempty(g.Attributes) || ~any(strcmp({g.Attributes.Name},'MicroScopeLab')), continue; end
                try
                    value = h5readatt(obj.File,path,'MicroScopeLab');
                    if iscell(value) && isscalar(value), value = value{1}; end
                    record = jsondecode(char(value));
                    parent = find(strcmp({cat.path},record.parentPath),1);
                    if isempty(parent), error('msl:Layer','Missing parent image.'); end
                    id = str2double(path(end-7:end));
                    switch record.operation
                        case 'GaussianBlur'
                            [d,expected] = msl.blurDescriptor(cat(parent),record.sigmaPx,id);
                        case 'DCFI'
                            trace = h5read(obj.File,[path '/Registration']).';
                            [d,expected] = msl.dcfiDescriptor(cat(parent),record.mode,record.maxStepPx,trace,id);
                        otherwise
                            error('msl:Layer','Unknown processing record.');
                    end
                    if ~strcmp(cat(j).operation,'Unknown') || ~strcmp(cat(j).type,'single') || ...
                            ~isequaln(record,expected) || ~strcmp(path,d.path) || ...
                            ~isequal([d.width d.height d.count d.metaBytes d.metaFrames], ...
                            [cat(j).width cat(j).height cat(j).count cat(j).metaBytes cat(j).metaFrames])
                        error('msl:Layer','Invalid processing record or image shape.');
                    end
                    cat(j) = d;
                catch e
                    obj.Notes{end+1} = [path ' : ' e.message];
                end
            end
            [~,order] = sort([cat.priority]);
            obj.Catalog = cat(order);
            for j=find(~cellfun(@isempty,{obj.Catalog.parentPath}))
                if ~any(strcmp({obj.Catalog(1:j-1).path},obj.Catalog(j).parentPath))
                    error('msl:Layer','Invalid processing order at %s.',obj.Catalog(j).path);
                end
            end
        end

        function a = readPixels(obj,index,k)
            d = obj.Catalog(index);
            checkFrame(k,d.count);
            % HDF5 [Y,X,T] -> MATLAB high-level [T,X,Y].
            % Explicit reshape also handles singleton dimensions.
            v = h5read(obj.File,[d.path '/Data'],[k 1 1],[1 d.width d.height]);
            a = reshape(v,[d.width d.height]).';
            if ~isa(a,d.type), error('msl:Type','Unexpected image type.'); end
        end

        function [m,raw,issue] = readMetadata(obj,index,k)
            d = obj.Catalog(index);
            checkFrame(k,d.count);
            raw = ''; m = struct(); issue = '';
            try
                if d.metaBytes==0
                    error('msl:Metadata','Missing or incompatible metadata dimensions.');
                end
                j = min(k,d.metaFrames); % A single shared header is allowed.
                v = h5read(obj.File,[d.path '/Metadata'],[j 1],[1 d.metaBytes]);
                raw = bytesText(v);
                m = jsondecode(raw);
                if ~isstruct(m) || ~isscalar(m)
                    m = struct();
                    error('msl:Metadata','Metadata must be one JSON object.');
                end
            catch e
                issue = e.message; % Keep the image usable without inventing a scale.
            end
        end
    end
    methods (Access = private)
        function list = collectRecords(obj,path)
            g = findGroup(obj.Tree,path); list = {};
            if isempty(g), return; end
            for i=1:numel(g.Datasets)
                full = [path '/' g.Datasets(i).Name];
                try
                    list{end+1} = readJSON(obj.File,full); %#ok<AGROW>
                catch e
                    obj.Notes{end+1} = [full ' : ' e.message];
                end
            end
        end

        function d = describe(obj,g,ops,records,labels)
            ds = g.Datasets(strcmp({g.Datasets.Name},'Data'));
            if isempty(ds), error('msl:Shape','Missing Data.'); end
            dims = double(ds.Dataspace.Size(:).');
            if numel(dims)~=3 || any(dims<1)
                error('msl:Shape','Expected [T X Y] in MATLAB.');
            end
            d.path = g.Name;
            d.count = dims(1); d.width = dims(2); d.height = dims(3);
            probe = h5read(obj.File,[d.path '/Data'],[1 1 1],[1 1 1]);
            d.type = class(probe);
            if ~ismember(d.type,{'uint8','uint16','single'}) || ~isreal(probe)
                error('msl:Type','Unsupported type %s.',d.type);
            end
            if any(strcmp({g.Datasets.Name},'FrameLookupTable'))
                lut = h5read(obj.File,[d.path '/FrameLookupTable']);
                if ~isequal(double(lut(:).'),0:d.count-1)
                    error('msl:Order','Non-sequential FrameLookupTable is not supported.');
                end
            end
            d.metaBytes = 0; d.metaFrames = 0;
            h = g.Datasets(strcmp({g.Datasets.Name},'Metadata'));
            if ~isempty(h)
                md = double(h.Dataspace.Size);
                if numel(md)==2 && any(md(1)==[1 d.count]) && md(2)>0
                    d.metaFrames = md(1); d.metaBytes = md(2);
                end
            end
            d.priority = 4; d.operation = 'Unknown'; d.label = '';
            d.parentPath = ''; d.sigma = 0; d.dcfi = [];
            for j=1:numel(records)
                for q=1:numel(records{j})
                    op = records{j}{q};
                    if (isfield(op,'dataPath') && strcmp(op.dataPath,d.path)) || ...
                       (isfield(op,'imageOutputPath') && strcmp(op.imageOutputPath,d.path))
                        d.priority = j; d.operation = ops{j};
                        if j==1 && isfield(op,'detector'), d.label = char(op.detector); end
                        if j==2, d.label = 'Integration'; end
                        if j==3 && isfield(op,'filterType'), d.label = char(op.filterType); end
                    end
                end
            end
            for j=1:numel(labels)
                r = labels{j};
                if isfield(r,'dataPath') && strcmp(r.dataPath,d.path) && ...
                        isfield(r,'display') && isfield(r.display,'label') && ~isempty(r.display.label)
                    d.label = decodeLabel(char(r.display.label));
                    break
                end
            end
            if isempty(d.label), d.label = ['Image ' g.Name(max(1,end-7):end)]; end
        end
    end
end

function checkFrame(k,n)
validateattributes(k,{'numeric'},{'scalar','real','integer','>=',1,'<=',n});
end

function g = findGroup(root,path)
g = root;
parts = strsplit(path,'/'); name = '';
for i=1:numel(parts)
    if isempty(parts{i}), continue; end
    name = [name '/' parts{i}]; %#ok<AGROW>
    if isempty(g.Groups), g = []; return; end
    ix = find(strcmp({g.Groups.Name},name),1);
    if isempty(ix), g = []; return; end
    g = g.Groups(ix);
end
end

function v = readJSON(file,path)
a = h5read(file,path);
if iscell(a), a = a{1}; end
if isnumeric(a)
    s = bytesText(a);
else
    s = char(a); s = s(:).'; s(s==0) = [];
end
v = jsondecode(s);
end

function s = bytesText(x)
b = uint8(x(:).'); stop = find(b==0,1);
if ~isempty(stop), b = b(1:stop-1); end
s = native2unicode(b,'UTF-8');
end

function s = decodeLabel(s)
% Decode percent-escaped UTF-8 without the Java desktop or a URL toolbox.
b = unicode2native(s,'UTF-8');
p = regexp(char(b),'%[a-fA-F0-9]{2}');
for ii=numel(p):-1:1
    i = p(ii); b(i) = hex2dec(char(b(i+1:i+2))); b(i+1:i+2) = [];
end
s = native2unicode(b,'UTF-8');
end
