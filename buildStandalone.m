function result = buildStandalone
% Optional MATLAB Compiler step. Only source code and the license are packaged.
root = fileparts(mfilename('fullpath'));
out = fullfile(root,'build',computer('arch'));
if ~isfolder(out), mkdir(out); end
result = compiler.build.standaloneApplication(fullfile(root,'MicroScopeLab.m'), ...
    'ExecutableName','MicroScopeLab','OutputDir',out, ...
    'AutoDetectDataFiles','off','AdditionalFiles',{fullfile(root,'LICENSE')});
copyfile(fullfile(root,'LICENSE'),fullfile(out,'LICENSE'));
end
