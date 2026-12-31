function varargout = MicroScopeLab(file)
%MICROSCOPELAB Start the MicroScope Lab desktop viewer, optionally with an EMD.
%   MicroScopeLab
%   MicroScopeLab('C:\Data\example.emd')
%   fig = MicroScopeLab(file)
if nargin<1, file = ''; end
fig = msl.viewer(char(file));
if nargout>0, varargout{1} = fig; end
if isdeployed, waitfor(fig); end
end
