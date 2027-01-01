classdef LayerSession < handle
    % Stable indices across hide, cascade delete and undo. No cached stacks.
    properties (SetAccess = private)
        Reader
        Series
        Parent
        Present
        Hidden
        SafeGraph = false
        Reason = ''
    end
    properties (Access = private)
        Previous = {}
        Saved
        NextID
    end
    methods
        function obj = LayerSession(reader)
            obj.Reader = reader;
            cat = reader.Catalog;
            n = numel(cat);
            obj.Series = cell(1,n);
            obj.Parent = zeros(1,n);
            obj.Present = true(1,n);
            obj.Hidden = false(1,n);
            obj.Saved = 1:n;
            obj.NextID = max([4 cat.priority])-3;
            try
                msl.emdPlan(reader,'inspect');
                obj.SafeGraph = true;
            catch e
                obj.Reason = e.message;
            end
            for i=1:n
                obj.Series{i} = reader.series(i);
                if ~isempty(cat(i).parentPath)
                    obj.Parent(i) = find(strcmp({cat.path},cat(i).parentPath),1);
                elseif obj.SafeGraph && i>1
                    % emdPlan proved the only supported native chain.
                    obj.Parent(i) = i-1;
                end
            end
        end
        function indices = visible(obj)
            indices = find(obj.Present & ~obj.Hidden);
        end
        function yes = changed(obj)
            yes = ~isequal(find(obj.Present),obj.Saved);
        end
        function markSaved(obj)
            obj.Saved = find(obj.Present);
        end
        function yes = hasCalibration(obj)
            yes = any(cellfun(@(s) s.edited(),obj.Series(obj.Present)));
        end
        function yes = canUndo(obj)
            yes = ~isempty(obj.Previous);
        end
        function yes = removable(obj,i)
            yes = obj.Present(i) && obj.Parent(i)>0 && ...
                (i>numel(obj.Reader.Catalog) || obj.SafeGraph);
        end
        function ids = descendants(obj,i)
            mask = false(size(obj.Present)); mask(i) = true;
            for j=i+1:numel(mask)
                p = obj.Parent(j);
                mask(j) = obj.Present(j) && p>0 && mask(p);
            end
            mask(i) = false; ids = find(mask);
        end
        function [i,first] = addBlur(obj,parent,sigma,k)
            if ~obj.Present(parent), error('msl:Layer','Missing parent.'); end
            child = obj.Series{parent}.blur(sigma,obj.NextID);
            [i,first] = obj.append(parent,child,k);
        end
        function [i,first] = addDCFI(obj,parent,mode,maxStep,progress)
            if nargin<5, progress = []; end
            if ~obj.Present(parent), error('msl:Layer','Missing parent.'); end
            child = obj.Series{parent}.integrate(mode,maxStep,obj.NextID,progress);
            [i,first] = obj.append(parent,child,1);
        end
        function hide(obj,i)
            if ~ismember(i,obj.visible()) || numel(obj.visible())<2
                error('msl:Layer','Нужен хотя бы один видимый слой.');
            end
            obj.remember(i); obj.Hidden(i) = true;
        end
        function show(obj,ids)
            if ~all(obj.Present(ids)), error('msl:Layer','Layer was deleted.'); end
            if ~any(obj.Hidden(ids)), return; end
            obj.remember(ids(1)); obj.Hidden(ids) = false;
        end
        function remove(obj,i,cascade)
            if ~obj.removable(i)
                error('msl:Protected','Исходный или неопознанный слой защищён.');
            end
            children = obj.descendants(i);
            if ~cascade && ~isempty(children)
                error('msl:Dependency','Слой имеет зависимые результаты.');
            end
            obj.remember(i);
            obj.Present([i children]) = false;
            if isempty(obj.visible()), obj.Hidden(obj.Parent(i)) = false; end
        end
        function focus = undo(obj)
            if ~obj.canUndo(), error('msl:Undo','Нет действий для отмены.'); end
            state = obj.Previous{end}; obj.Previous(end) = [];
            obj.Present(:) = false; obj.Hidden(:) = false;
            obj.Present(state.present) = true; obj.Hidden(state.hidden) = true;
            focus = state.focus;
            if ~ismember(focus,obj.visible()), focus = find(obj.Present & ~obj.Hidden,1); end
        end
        function p = plan(obj,request,r)
            % The three original modes always refer to the file on disk.
            % "session" includes live layers, even when hidden.
            if nargin<3, r = obj.Reader; end
            if ~isequaln(r.Catalog,obj.Reader.Catalog) || ~strcmp(r.File,obj.Reader.File)
                error('msl:Changed','Файл изменился. Откройте его заново.');
            end
            n = numel(r.Catalog);
            mask = obj.Present(1:n);
            extra = [];
            mode = request;
            if strcmp(request,'session')
                extra = n+find(obj.Present(n+1:end));
                if all(mask)
                    mode = 'all';
                else
                    mode = 'inspect';
                    removed = {r.Catalog(~mask).operation};
                    if ismember('IntegrationOperation',removed)
                        % Keep selected MSL children of the primary image.
                        mode = 'stem-base';
                    elseif ismember('ImageFilteringOperation',removed)
                        mode = 'no-wiener';
                    end
                end
            else
                mask(:) = true;
            end
            if strcmp(mode,'raw-only') && n==1 && obj.SafeGraph
                mode = 'all';
            end
            p = msl.emdPlan(r,mode,mask);
            if strcmp(request,'session') && ~isequal(p.keep,find(mask))
                error('msl:Dependency','The selected layers do not form a valid graph.');
            end
            p.extra = extra;
            p.included = [p.keep extra];
            if ~isempty(extra)
                if ~isempty(r.Notes)
                    error('msl:UnsafeGraph','Incomplete catalog. Export the processed layer separately.');
                end
                for i=extra
                    d = obj.Series{i}.Descriptor;
                    if ~ismember(obj.Parent(i),p.included) || d.metaBytes==0
                        error('msl:Dependency','Missing parent or frame metadata. Use export.');
                    end
                end
            end
        end
    end
    methods (Access = private)
        function [i,first] = append(obj,parent,child,k)
            first = child.frame(k); % Fail before changing membership or undo history.
            obj.remember(parent);
            obj.NextID = obj.NextID+1;
            i = numel(obj.Series)+1;
            obj.Series{i} = child;
            obj.Parent(i) = parent;
            obj.Present(i) = true;
            obj.Hidden(i) = false;
        end
        function remember(obj,focus)
            obj.Previous{end+1} = struct('present',find(obj.Present), ...
                'hidden',find(obj.Hidden),'focus',focus);
        end
    end
end
