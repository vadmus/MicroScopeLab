function plan = emdPlan(reader,mode,selection)
%EMDPLAN Build a read-only plan for the supported Velox v9 STEM graph.
% No caller-supplied HDF5 removal paths are accepted by the writer.
if nargin<2, mode = 'inspect'; end
if ~isa(reader,'msl.VeloxReader'), reader = msl.VeloxReader(reader); end
mode = char(mode);
require(any(strcmp(mode,{'inspect','all','no-wiener','raw-only','stem-base'})),'Unknown copy mode.');
cat = reader.Catalog;
if nargin<3, selection = true(1,numel(cat)); end
derived = ~cellfun(@isempty,{cat.parentPath});
native = ~derived;
plan = struct('mode',mode,'source',reader.File,'keep',1:numel(cat),'remove',[], ...
    'annotations',0,'copy',{{}},'rewrite',{{}},'json',{{}},'thumbnail',false);
if strcmp(mode,'all'), return; end
require(isempty(reader.Notes),'Not all datasets or operation records could be read.');
[paths,groups] = inventory(reader.Tree);
images = {cat.path};
require(isequal(sort(images),sort(groups(startsWith(groups,'/Data/Image/')))), ...
    'An image group is unknown or incomplete.');
plan.thumbnail = any(strcmp(paths,'/Thumbnail.jpg'));
isImage = startsWith(paths,'/Data/Image/');
records = paths(~isImage & ~strcmp(paths,'/Thumbnail.jpg'));
objects = cell(size(records));
for j=1:numel(records)
    raw = h5read(reader.File,records{j});
    if iscell(raw) && isscalar(raw), raw = raw{1}; end
    require(ischar(raw) || (isstring(raw) && isscalar(raw)),'Expected string-valued Velox records.');
    objects{j} = jsondecode(char(raw));
    require(isstruct(objects{j}) && isscalar(objects{j}),'Invalid JSON object.');
end
required = {'/Version','/Info','/Experiment','/Features/Features', ...
    '/Operations/Operations','/Presentation/DisplayIndex','/Application/Velox/DisplayLayout'};
require(all(ismember(required,records)),'Missing Velox index or layout.');
stem = family('/Operations/StemInputOperation/');
dc = family('/Operations/IntegrationOperation/');
shift = family('/Operations/ShiftMeasurementOperation/');
flt = family('/Operations/ImageFilteringOperation/');
levels = family('/Operations/DisplayLevelsOperation/');
sf = family('/Features/STEMFeature/');
df = family('/Features/DcfiFeature/');
ff = family('/Features/ImageFilteringFeature/');
ds = family('/Presentation/Displays/ImageDisplay/');
html = family('/Presentation/Displays/HtmlDisplay/');
annotations = family('/Presentation/Overlays/Annotation/');
shapes = family('/Data/Shape/');
settings = family('/Data/WienerFilterSettings/');
texts = family('/Data/Text/');
known = [required stem dc shift flt levels sf df ff ds html annotations shapes settings texts];
require(isequal(sort(known),sort(records)),'Unrecognized records. Use an exact copy.');
require(numel(stem)==1 && numel(sf)==1 && numel(dc)<=1 && numel(flt)<=1 && ...
    numel(dc)==numel(df) && numel(dc)==numel(shift) && numel(ff)==numel(flt) && ...
    numel(levels)==1+numel(dc) && nnz(native)==1+numel(dc)+numel(flt) && ...
    numel(ds)==nnz(native),'Only a single unambiguous STEM acquisition is supported.');
for j=1:numel(images)
    base = images{j};
    arrays = {[base '/Data'],[base '/Metadata'],[base '/FrameLookupTable']};
    if strcmp(cat(j).operation,'DCFI'), arrays{end+1} = [base '/Registration']; end
    require(cat(j).metaBytes>0 && sum(startsWith(paths,[base '/']))==numel(arrays) && ...
        all(ismember(arrays,paths)),'Unexpected or missing image array.');
end
rawOp = record(stem{1}); src = rawOp.dataPath;
sourceFeature = record(sf{1});
require(isequal(asList(sourceFeature.stemInputOperations),stem),'Ambiguous STEM input.');
srcLevel = only(sourceFeature.displayLevelsOperations);
srcView = only(sourceFeature.imageDisplays);
require(ismember(srcLevel,levels) && ismember(srcView,ds),'Missing source display.');
checkDisplay(srcView,src); checkEdges(srcLevel,{srcView});
mapped = {src}; views = {srcView}; edges = {srcLevel};
require(strcmp(src,cat(1).path) && strcmp(cat(1).operation,'StemInputOperation'), ...
    'The primary acquisition could not be identified.');
drop = {}; removedImages = {};
if ~isempty(dc)
    dd = record(df{1}); int = record(dc{1}); sh = record(shift{1});
    require(strcmp(dd.shiftMeasurementOperation,shift{1}) && strcmp(dd.integrationOperation,dc{1}) && ...
        ismember(dd.displayLevelsOperation,levels) && ~strcmp(dd.displayLevelsOperation,srcLevel) && ...
        ismember(dd.imageDisplay,ds) && isempty(sh.dataPath),'Unrecognized DCFI links.');
    checkEdges(shift{1},dc); checkEdges(dd.displayLevelsOperation,{dd.imageDisplay});
    checkDisplay(dd.imageDisplay,int.dataPath);
    edges = [edges shift]; mapped{end+1} = int.dataPath; views{end+1} = dd.imageDisplay;
    intEdges = {dd.displayLevelsOperation};
    if ismember(mode,{'raw-only','stem-base'})
        removedImages{end+1} = int.dataPath;
        drop = [drop dc df shift {dd.displayLevelsOperation,dd.imageDisplay}];
    end
end
if ~isempty(flt)
    filterOp = record(flt{1}); filterFeature = record(ff{1});
    require(strcmpi(filterOp.filterType,'RadialWiener') && ...
        strcmp(filterFeature.imageFilteringOperationRecord,flt{1}) && ...
        ismember(filterFeature.imageDisplay,ds) && ismember(filterOp.settingsPath,settings), ...
        'Unrecognized filter or missing Wiener settings.');
    checkEdges(flt{1},{});
    checkDisplay(filterFeature.imageDisplay,filterOp.imageOutputPath);
    mapped{end+1} = filterOp.imageOutputPath; views{end+1} = filterFeature.imageDisplay;
    if isempty(dc), edges = [edges flt]; else, intEdges = [intEdges flt]; end
    if ~strcmp(mode,'inspect')
        removedImages{end+1} = filterOp.imageOutputPath;
        drop = [drop flt ff {filterFeature.imageDisplay,filterOp.settingsPath}];
    end
end
checkEdges(stem{1},edges);
if ~isempty(dc), checkEdges(dc{1},intEdges); end
require(isequal(sort(mapped),sort(images(native))) && isequal(sort(views),sort(ds)), ...
    'Shared or unidentified image source.');
if strcmp(mode,'no-wiener'), require(~isempty(flt),'No Radial Wiener layer.'); end
% MSL groups have no vendor display or operation. Their parent must
% precede them, so one pass also excludes descendants of discarded images.
for j=find(derived)
    if ~selection(j) || strcmp(mode,'raw-only') || ismember(cat(j).parentPath,removedImages)
        removedImages{end+1} = images{j}; %#ok<AGROW>
    end
end
if strcmp(mode,'raw-only'), require(~isempty(removedImages),'Only primary data is present.'); end
plan.keep = find(~ismember(images,removedImages)); plan.remove = find(ismember(images,removedImages));
require(ismember(1,plan.keep) && ~ismember(src,removedImages),'Cannot exclude primary data.');

% Keep shared annotations and shapes if at least one surviving view needs them.
lost = {}; kept = {}; displayIds = {}; originalIDs = {};
for j=1:numel(views)
    v = record(views{j}); id = char(v.display.id);
    require(~isempty(regexp(id,'^[a-zA-Z0-9_-]+$','once')),'Invalid display identifier.');
    originalIDs{end+1} = id; %#ok<AGROW>
    targets = references(v.display.overlays);
    require(all(ismember(targets,annotations)),'Unknown overlay type.');
    if ismember(views{j},drop)
        lost = [lost targets]; %#ok<AGROW>
    else
        kept = [kept targets]; displayIds{end+1} = id; %#ok<AGROW>
    end
end
layout = record('/Application/Velox/DisplayLayout');
require(numel(unique(originalIDs))==numel(originalIDs) && ...
    isequal(sort(layoutIDs(layout.rootNode)),sort(originalIDs)),'Inconsistent input layout.');
for j=1:numel(annotations)
    ann = record(annotations{j});
    require(ismember(ann.dataPath,shapes),'Unknown annotation target.');
end
lost = setdiff(lost,kept); plan.annotations = numel(lost);
if ~isempty(lost)
    used = {}; obsolete = {};
    for j=1:numel(annotations)
        ann = record(annotations{j});
        if ismember(annotations{j},lost), obsolete{end+1} = ann.dataPath; %#ok<AGROW>
        else, used{end+1} = ann.dataPath; end %#ok<AGROW>
    end
    drop = [drop reshape(lost,1,[]) reshape(setdiff(obsolete,used),1,[])];
end
for j=1:numel(objects)
    require(all(ismember(references(objects{j}),[paths groups])), ...
        ['Broken input reference in ' records{j}]);
end
% Mixed-key arrays and single-entry arrays must stay JSON arrays.
updateIndex('/Features/Features','features',[sf df ff]);
updateIndex('/Operations/Operations','operations',[stem levels shift dc flt]);
updateIndex('/Presentation/DisplayIndex','displays',[ds html]);
if ~isempty(drop)
    for key = [stem dc]
        k = key{1};
        if ismember(k,drop), continue; end
        v = record(k); edgesIn = asList(v.outputs);
        active = cellfun(@(e) ~ismember(e.operation,drop),edgesIn);
        if ~all(active)
            v.outputs = edgesIn(active);
            patch(k,jsonencode(v));
        end
    end
    % Numeric JSON keys ("0") cannot be round-tripped through MATLAB field names.
    tabs = cell(1,numel(displayIds));
    for j=1:numel(displayIds)
        tabs{j} = sprintf(['{"stretchFactor":"1","index":"%d","selectedTab":"0",' ...
            '"displayIds":[{"0":"%s"}]}'],j-1,displayIds{j});
    end
    patch('/Application/Velox/DisplayLayout',['{"rootNode":{"stretchFactor":"0",' ...
        '"index":"-1","orientation":"1","splitters":"","tabs":[' strjoin(tabs,',') ']}}']);
end
layout = record('/Application/Velox/DisplayLayout');
ids = layoutIDs(layout.rootNode);
require(isequal(sort(ids),sort(displayIds)),'Display layout does not match the retained views.');
plan.copy = [images(plan.keep) records(~ismember(records,drop))];
for j=1:numel(records)
    if ismember(records{j},drop), continue; end
    refs = references(objects{j});
    require(~any(ismember(refs,[drop removedImages])),'A retained record references a discarded object.');
end

    function keys = family(prefix)
        keys = records(startsWith(records,prefix));
    end
    function v = record(k)
        at = find(strcmp(records,k),1);
        require(~isempty(at),['Missing record ' k]);
        v = objects{at};
    end
    function checkDisplay(k,path)
        v = record(k);
        require(strcmp(v.dataPath,path),'Display and operation refer to different images.');
    end
    function checkEdges(k,expected)
        op = record(k); entries = asList(op.outputs);
        links = cellfun(@(s) s.operation,entries,'UniformOutput',false);
        require(isequal(sort(links(:)),sort(expected(:))),['Unexpected operation graph at ' k]);
    end
    function patch(k,encoded)
        require(all(double(encoded)<128),'Non-ASCII edited record. Use exact copy.');
        objects{strcmp(records,k)} = jsondecode(encoded);
        plan.rewrite{end+1} = k; plan.json{end+1} = encoded;
    end
    function updateIndex(k,name,expected)
        idx = record(k); entries = asList(idx.(name));
        links = cellfun(@(v) only(references(v)),entries,'UniformOutput',false);
        require(isequal(sort(links(:)),sort(expected(:))) && numel(fieldnames(idx))==1, ...
            ['Index mismatch at ' k]);
        active = ~ismember(links,drop);
        if ~all(active)
            idx.(name) = entries(active);
            patch(k,jsonencode(idx));
        end
    end
end

function [paths,groups] = inventory(g)
require(isempty(g.Links) && isempty(g.Datatypes),'Linked or named-type containers require exact copy.');
if ~startsWith(g.Name,'/Data/Image/')
    require(isempty(g.Attributes),'Unrecognized group attributes. Use exact copy.');
end
paths = {}; groups = {g.Name};
for j=1:numel(g.Datasets)
    ds = g.Datasets(j);
    path = strrep([g.Name '/' ds.Name],'//','/');
    % Inspecting a file on open must not load binary streams into memory.
    if ~startsWith(path,'/Data/Image/') && ~strcmp(path,'/Thumbnail.jpg')
        require(strcmp(ds.Datatype.Class,'H5T_STRING') && prod(ds.Dataspace.Size)==1, ...
            'Expected string-valued Velox records.');
    end
    paths{end+1} = path; %#ok<AGROW>
end
for j=1:numel(g.Groups)
    [p,h] = inventory(g.Groups(j)); paths = [paths p]; groups = [groups h]; %#ok<AGROW>
end
end
function list = asList(x)
if isempty(x), list = {};
elseif iscell(x), list = reshape(x,1,[]);
elseif isstruct(x)
    list = cell(1,numel(x));
    for j=1:numel(x), list{j} = x(j); end
elseif isstring(x), list = reshape(cellstr(x),1,[]);
else, list = {x};
end
end
function item = only(x)
a = asList(x); require(numel(a)==1,'Expected one unambiguous reference.'); item = a{1};
end
function refs = references(x)
refs = {};
if ischar(x)
    if startsWith(x,'/'), refs = {x}; end
elseif isstruct(x) || iscell(x)
    if isstruct(x), x = struct2cell(x); end
    for j=1:numel(x), refs = [refs references(x{j})]; end %#ok<AGROW>
end
end
function ids = layoutIDs(node)
ids = {};
for part=asList(node.tabs)
    tab = part{1};
    for val=asList(tab.displayIds)
        entries = struct2cell(val{1});
        ids = [ids reshape(entries,1,[])]; %#ok<AGROW>
    end
end
for split=asList(node.splitters), ids = [ids layoutIDs(split{1})]; end %#ok<AGROW>
end
function require(ok,message)
if ~ok, error('msl:UnsafeGraph','%s',message); end
end
