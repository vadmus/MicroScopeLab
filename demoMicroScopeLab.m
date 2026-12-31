function fig = demoMicroScopeLab
% Open the synthetic, non-square, four-frame series without experimental data.
fig = MicroScopeLab(fullfile(fileparts(mfilename('fullpath')),'examples','synthetic.emd'));
end
