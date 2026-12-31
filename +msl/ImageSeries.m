classdef ImageSeries < handle
    % A series owns session-only calibration edits, not a copy of the stack.
    properties (SetAccess = private)
        Descriptor
        Reader
        Index
    end
    properties (Access = private)
        Overrides
    end
    methods
        function obj = ImageSeries(reader,index)
            obj.Reader = reader; obj.Index = index;
            obj.Descriptor = reader.Catalog(index);
            obj.Overrides = cell(1,obj.Descriptor.count);
        end
        function doc = frame(obj,k)
            a = obj.Reader.readPixels(obj.Index,k);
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
