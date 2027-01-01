function tests = testDCFI
tests = functiontests(localfunctions);
end

function s = session()
root = fileparts(fileparts(mfilename('fullpath')));
s = msl.LayerSession(msl.VeloxReader(fullfile(root,'examples','layers.emd')));
end

function testKnownTranslations(t)
% Evaluate a continuous field at displaced positions, without using the
% registration or resampling code to generate the expected input.
[x,y] = meshgrid(1:82,1:65);
moves = [0 0;2.237 -1.726;-2.638 3.481;-4.313 2.975;.438 -.177];
a = zeros(65,82,5);
for i=1:5
    a(:,:,i) = .015*sin(.72*x+.31*y+i)+.01*sin(.27*x-.68*y+i*4);
    for j=1:31
        dx = x-12-mod(j*17,55)-moves(i,1);
        dy = y-9-mod(21*j,46)-moves(i,2);
        a(:,:,i) = a(:,:,i)+exp(-(dx.^2+dy.^2)/4);
    end
end
[avg,trace] = msl.dcfi(@(k) a(:,:,k),5,'mean',8);
total = msl.dcfi(@(k) a(:,:,k),5,'sum',8);
verifyEqual(t,trace(:,1:2),-moves,'AbsTol',.1);
verifyEqual(t,trace(1,:),[0 0 1 0]);
verifySize(t,avg,[59 74]); verifyClass(t,avg,'single');
verifyEqual(t,total,avg*5,'AbsTol',single(1e-6));
% Independent bilinear interpolation on the intersection in frame 1.
[xx,yy] = meshgrid(6:79,3:61);
expected = zeros(size(xx));
for k=1:5
    expected = expected+interp2(a(:,:,k),xx-trace(k,1),yy-trace(k,2));
end
verifyEqual(t,avg,single(expected/5),'AbsTol',single(1e-6));
end

function testInvalidInputAndCancellation(t)
s = session();
verifyError(t,@() s.addDCFI(3,'mean',8),'msl:Series');
verifyError(t,@() msl.dcfi(@(~) ones(32),2,'sum',8),'msl:Flat');
verifyError(t,@() msl.dcfi(@(~) nan(32),2,'mean',8),'msl:Frame');
verifyError(t,@() msl.dcfi(@(~) ones(16),2,'mean',8),'msl:Range');
verifyError(t,@() s.addDCFI(1,'mean',8,@cancel),'msl:Cancel');
s.Series{1}.setCalibration(2,msl.Calibration.make(.5,.5,'nm'));
verifyError(t,@() s.addDCFI(1,'mean',8),'msl:Scale');
verifyEqual(t,s.visible(),1:3); verifyFalse(t,s.canUndo());
end

function cancel(done,n)
if done>n/2, error('msl:Cancel','Cancelled.'); end
end

function testSessionRoundTrip(t)
s = session();
[i,doc] = s.addDCFI(1,'mean',8);
verifyEqual(t,i,4); verifySize(t,doc.Pixels,[32 48]);
d = s.Series{i}.Descriptor;
verifyEqual(t,d.dcfi.trace(:,1:2),[0 0;-6 0;-12 0]);
verifyEqual(t,d.count,1);
[j,next] = s.addBlur(i,1,1);
verifyEqual(t,next.Pixels,msl.gaussianBlur(doc.Pixels,1));
s.remove(i,true); verifyEqual(t,s.visible(),1:3);
s.undo(); verifyEqual(t,s.visible(),1:5);
folder = tempname; mkdir(folder);
guard = onCleanup(@() rmdir(folder,'s')); %#ok<NASGU>
out = fullfile(folder,'dcfi.emd');
msl.saveEMD(s,out,'session');
r = msl.VeloxReader(out);
back = msl.LayerSession(r);
verifyTrue(t,back.SafeGraph,back.Reason);
verifyEqual(t,back.Parent,[0 1 2 1 i]);
verifyEqual(t,r.Catalog(i),d);
verifyEqual(t,r.readPixels(i,1),doc.Pixels);
verifyEqual(t,r.readPixels(j,1),next.Pixels);
verifyEqual(t,r.readMetadata(i,1),r.readMetadata(1,1));
writer = msl.FileExporter();
manifest = writer.write(back.Series{i},1,fullfile(folder,'raw'),struct('format','raw'));
verifyEqual(t,manifest.processing.registration,d.dcfi.trace);
raw = fullfile(folder,'original.emd');
msl.saveEMD(back,raw,'raw-only');
r = msl.VeloxReader(raw);
verifyEqual(t,numel(r.Catalog),1);
verifyEqual(t,r.readPixels(1,3),s.Series{1}.pixels(3));
end
