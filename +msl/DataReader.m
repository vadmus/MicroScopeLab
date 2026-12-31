classdef (Abstract) DataReader < handle
    % A catalog contains descriptors, never image stacks.
    properties (SetAccess = protected)
        File
        Catalog
    end
    methods (Abstract)
        pixels = readPixels(obj, index, k)
        [meta, raw, issue] = readMetadata(obj, index, k)
    end
    methods
        function s = series(obj,index)
            validateattributes(index,{'numeric'},{'scalar','integer','>=',1,'<=',numel(obj.Catalog)});
            s = msl.ImageSeries(obj,index);
        end
    end
end
