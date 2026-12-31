classdef (Abstract) Exporter
    methods (Abstract)
        manifest = write(obj,series,indices,destination,options)
    end
end
