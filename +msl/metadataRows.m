function rows = metadataRows(value)
% Flatten a decoded tree for path/value search. Export uses the original text.
rows = descend(value,'');
if isempty(rows), rows = {'—'}; end
end

function rows = descend(v,path)
rows = {};
if isstruct(v) && isscalar(v)
    names = fieldnames(v);
    for j=1:numel(names)
        k = names{j};
        if isempty(path), next = k; else, next = [path '.' k]; end
        rows = [rows; descend(v.(k),next)]; %#ok<AGROW>
    end
elseif isstruct(v) || iscell(v)
    for j=1:numel(v)
        if iscell(v), sub = v{j}; else, sub = v(j); end
        rows = [rows; descend(sub,sprintf('%s[%d]',path,j))]; %#ok<AGROW>
    end
else
    if ~ischar(v), v = jsonencode(v); end
    rows = {[path '  =  ' strrep(strrep(v,newline,' '),char(13),' ')]};
end
end
