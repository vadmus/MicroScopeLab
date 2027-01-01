classdef ImageSeries < handle
    % A series owns session-only calibration edits, not a copy of the stack.
    properties (SetAccess = private)
        Descriptor
        Reader
        Index
    end
    properties (Access = private)
        Overrides
        Filters = []
        Integrated = []
    end
    methods
        function obj = ImageSeries(reader,index)
            obj.Reader = reader; obj.Index = index;
            obj.Descriptor = reader.Catalog(index);
            obj.Overrides = cell(1,obj.Descriptor.count);
        end
        function child = blur(obj,sigma,id)
            % Index stays on the nearest stored ancestor. Snapshot working
            % scales so future edits to either series are independent.
            child = msl.ImageSeries(obj.Reader,obj.Index);
            child.Descriptor = msl.blurDescriptor(obj.Descriptor,sigma,id);
            child.Filters = [obj.Filters double(sigma)];
            child.Overrides = obj.Overrides;
            child.Integrated = obj.Integrated;
        end
        function child = integrate(obj,mode,maxStep,id,progress)
            if nargin<5, progress = []; end
            n = obj.Descriptor.count;
            if n<2, error('msl:Series','DCFI требует серию из двух и более кадров.'); end
            % A translation cannot compensate for frame-to-frame scale changes.
            scale = []; overrides = obj.Overrides;
            [image,trace] = msl.dcfi(@readFrame,n,mode,maxStep,progress);
            child = msl.ImageSeries(obj.Reader,obj.Index);
            child.Descriptor = msl.dcfiDescriptor(obj.Descriptor,mode,maxStep,trace,id);
            child.Overrides = obj.Overrides(1);
            child.Integrated = image;
            function a = readFrame(k)
                c = overrides{k};
                if isempty(c)
                    m = obj.Reader.readMetadata(obj.Index,k);
                    c = msl.Calibration.original(m);
                end
                if k==1
                    scale = c;
                elseif ~sameScale(c,scale)
                    error('msl:Scale','Шаг пикселя в кадре %d отличается от первого. Проверьте калибровку серии.',k);
                end
                a = obj.pixels(k);
            end
        end
        function a = pixels(obj,k)
            if isempty(obj.Integrated)
                a = obj.Reader.readPixels(obj.Index,k);
            else
                validateattributes(k,{'numeric'},{'scalar','integer','positive','<=',1});
                a = obj.Integrated;
            end
            for sigma = obj.Filters
                a = msl.gaussianBlur(a,sigma);
            end
        end
        function doc = frame(obj,k)
            a = obj.pixels(k);
            [m,raw,issue] = obj.Reader.readMetadata(obj.Index,k);
            doc = msl.ImageDocument(a,k,m,raw,issue,obj.Overrides{k});
        end
        function setCalibration(obj,indices,c)
            validateattributes(indices,{'numeric'},{'vector','nonempty','integer','>=',1,'<=',obj.Descriptor.count});
            if ~isempty(c)
                clean = msl.Calibration.make(c.x,c.y,c.unit);
                if isfield(c,'reference') && ~isempty(c.reference)
                    clean.source = 'two-point'; clean.reference = c.reference;
                end
                c = clean;
            end
            obj.Overrides(indices) = repmat({c},size(indices));
        end
        function reset(obj,indices)
            obj.setCalibration(indices,[]);
        end
        function yes = edited(obj)
            yes = any(~cellfun(@isempty,obj.Overrides));
        end
    end
end

function yes = sameScale(c,ref)
if strcmp(c.unit,'px') || strcmp(ref.unit,'px')
    yes = strcmp(c.unit,ref.unit);
    return
end
c = msl.Calibration.convert(c,ref.unit);
yes = all(abs([c.x c.y]./[ref.x ref.y]-1)<1e-6);
end
