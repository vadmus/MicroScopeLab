function [d,record] = dcfiDescriptor(parent,mode,maxStep,trace,id)
% Validate the transformation on creation and on reopening an MSL group.
validateattributes(id,{'numeric'},{'scalar','integer','>=',1,'<=',99999999});
validateattributes(maxStep,{'numeric'},{'scalar','integer','positive','<',min(parent.width,parent.height)/2});
validateattributes(trace,{'double'},{'real','finite','size',[parent.count 4]});
moves = trace(:,1:2);
if parent.count<2 || ~any(strcmp(mode,{'sum','mean'})) || ~isequal(trace(1,:),[0 0 1 0]) || ...
        any(any(abs(diff(moves,1,1))>maxStep+1e-8)) || ...
        any(abs(moves(:)*20-round(moves(:)*20))>1e-7) || ...
        any(trace(:,3)<.1 | trace(:,3)>1+1e-6 | trace(:,4)<0 | trace(:,4)>1+1e-6)
    error('msl:Registration','Invalid DCFI record or corrections.');
end
first = 1+ceil(max(moves,[],1));
last = [parent.width parent.height]+floor(min(moves,[],1));
if any(last<first), error('msl:Overlap','Empty common area.'); end
d = parent;
d.path = sprintf('/Data/Image/msl-%08d',id);
d.label = sprintf('DCFI  ·  %s  ·  %d → 1',mode,parent.count);
d.priority = 4+id; d.operation = 'DCFI'; d.type = 'single';
d.count = 1; d.metaFrames = min(1,parent.metaFrames);
d.width = last(1)-first(1)+1; d.height = last(2)-first(2)+1;
d.parentPath = parent.path; d.sigma = 0;
record = struct('schema','MicroScopeLab/1','operation','DCFI','parentPath',parent.path, ...
    'method','running-correlation-dft-v1','mode',mode,'frames',parent.count, ...
    'maxStepPx',double(maxStep),'gridPx',.05,'referenceFrame',1,'interpolation','linear', ...
    'cropX',first(1),'cropY',first(2),'columns','appliedDxPx,appliedDyPx,score,secondPeakRatio');
d.dcfi = struct('record',record,'trace',trace);
end
