function [d,record] = blurDescriptor(parent,sigma,id)
% One definition for a lazy series and its materialized EMD representation.
validateattributes(sigma,{'numeric'},{'real','scalar','positive','finite','<=',100});
validateattributes(id,{'numeric'},{'real','scalar','integer','>=',1,'<=',99999999});
d = parent;
d.path = sprintf('/Data/Image/msl-%08d',id);
d.operation = 'GaussianBlur';
d.type = 'single';
d.label = sprintf('Gaussian Blur  ·  σ = %.8g px',sigma);
d.priority = 4+id;
d.parentPath = parent.path;
d.sigma = double(sigma); d.dcfi = [];
record = struct('schema','MicroScopeLab/1','operation',d.operation, ...
    'parentPath',d.parentPath,'sigmaPx',d.sigma,'radiusPx',ceil(3*d.sigma), ...
    'boundary','replicate','axes','XY');
end
