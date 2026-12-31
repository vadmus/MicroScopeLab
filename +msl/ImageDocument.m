classdef ImageDocument
    % Immutable frame snapshot. Coordinates are 1-based [x y], pixels(y,x).
    properties (SetAccess = private)
        Pixels
        Index
        Metadata
        MetadataText
        MetadataIssue
        Original
        Calibration
    end
    methods
        function obj = ImageDocument(a,k,m,raw,issue,override)
            obj.Pixels = a; obj.Index = k; obj.Metadata = m;
            obj.MetadataText = raw; obj.MetadataIssue = issue;
            obj.Original = msl.Calibration.original(m);
            obj.Calibration = obj.Original;
            if ~isempty(override), obj.Calibration = override; end
        end
    end
end
