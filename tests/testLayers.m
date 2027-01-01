function tests = testLayers
tests = functiontests(localfunctions);
end

function setup(t)
root = fileparts(fileparts(mfilename('fullpath')));
t.TestData.src = fullfile(root,'examples','layers.emd');
t.TestData.folder = tempname; mkdir(t.TestData.folder);
t.TestData.out = fullfile(t.TestData.folder,'layers-out.emd');
t.TestData.layers = msl.LayerSession(msl.VeloxReader(t.TestData.src));
end
function teardown(t)
rmdir(t.TestData.folder,'s');
end

function testGaussian(t)
a = zeros(11,17,'single'); a(6,9) = 1;
b = msl.gaussianBlur(a,1);
verifySize(t,b,size(a)); verifyClass(t,b,'single');
verifyEqual(t,sum(double(b(:))),1,'AbsTol',1e-6);
verifyEqual(t,b,fliplr(b),'AbsTol',single(1e-7));
verifyEqual(t,b(6,10)/b(6,9),single(exp(-.5)),'AbsTol',single(1e-6));
verifyEqual(t,msl.gaussianBlur(single([-2 -2]),4),single([-2 -2]));
verifyEqual(t,msl.gaussianBlur(uint16(60000),2),single(60000));
for sigma = {0,-1,NaN,Inf,1i,101,[1 2]}
    failed = false;
    try
        msl.gaussianBlur(a,sigma{1});
    catch
        failed = true;
    end
    verifyTrue(t,failed);
end
end

function testFramesAndCalibration(t)
s = t.TestData.layers;
parent = s.Series{1}; c = msl.Calibration.make(.1,.2,'nm');
parent.setCalibration(2,c);
[i,second] = s.addBlur(1,1.25,2);
parent.reset(2);
verifyEqual(t,second.Calibration,c);
verifyEqual(t,second.Index,2);
for k=1:3
    frame = s.Series{i}.frame(k); original = parent.frame(k);
    verifyEqual(t,frame.Pixels,msl.gaussianBlur(original.Pixels,1.25));
    verifyEqual(t,frame.MetadataText,original.MetadataText);
    verifyEqual(t,frame.Original,original.Original);
end
writer = msl.FileExporter();
manifest = writer.write(s.Series{i},2,fullfile(t.TestData.folder,'export'),struct('format','raw'));
verifyEqual(t,manifest.processing.parentPath,parent.Descriptor.path);
verifyEqual(t,manifest.processing.sigmaPx,1.25);
verifyEqual(t,manifest.outputType,'single');
end

function testLayerCommands(t)
s = t.TestData.layers;
verifyTrue(t,s.SafeGraph,s.Reason);
verifyEqual(t,s.Parent,[0 1 2]);
verifyError(t,@() s.remove(1,true),'msl:Protected');
verifyError(t,@() s.remove(2,false),'msl:Dependency');
s.hide(1); s.hide(2);
verifyEqual(t,s.visible(),3);
verifyError(t,@() s.hide(3),'msl:Layer');
verifyFalse(t,s.changed());
s.show([1 2]); s.undo(); s.undo(); s.undo();
verifyEqual(t,s.visible(),1:3);
a = s.addBlur(1,.8,1); b = s.addBlur(2,2,3); c = s.addBlur(b,1,1);
verifyEqual(t,s.descendants(2),[3 b c]);
s.hide(c); s.remove(2,true);
p = s.plan('session'); verifyEqual(t,p.included,[1 a]);
s.undo(); verifyEqual(t,s.visible(),[1 2 3 a b]);
p = s.plan('session'); verifyEqual(t,p.included,1:c);
s.markSaved(); verifyFalse(t,s.changed());
s.undo(); s.undo(); verifyTrue(t,s.changed());
verifyEqual(t,s.visible(),1:b);
end

function testSaveReopenAndReselect(t)
s = t.TestData.layers;
src = t.TestData.src; out = t.TestData.out;
before = readBytes(src);
a = s.addBlur(1,.8,2); b = s.addBlur(3,1,1); c = s.addBlur(a,1.5,1);
s.hide(a);
result = msl.saveEMD(s,out,'session');
verifyEqual(t,result.framesVerified,14);
verifyEqual(t,readBytes(src),before);
r = msl.VeloxReader(out);
reopened = msl.LayerSession(r);
verifyTrue(t,reopened.SafeGraph,reopened.Reason);
verifyEqual(t,reopened.Parent,[0 1 2 1 3 a]);
for j=[a b c]
    verifyEqual(t,r.Catalog(j),s.Series{j}.Descriptor);
    for k=1:r.Catalog(j).count
        verifyEqual(t,r.readPixels(j,k),s.Series{j}.pixels(k));
    end
end
reopened.remove(2,true);
subset = fullfile(t.TestData.folder,'subset.emd');
msl.saveEMD(reopened,subset,'session');
check = msl.VeloxReader(subset);
verifyEqual(t,check.Catalog,r.Catalog([1 a c]));
raw = fullfile(t.TestData.folder,'raw.emd');
msl.saveEMD(subset,raw,'raw-only');
check = msl.VeloxReader(raw);
verifyEqual(t,check.Catalog,r.Catalog(1));
verifyEqual(t,readBytes(src),before);
end

function testPartialWriteAndConflict(t)
s = t.TestData.layers; s.addBlur(1,1,1);
out = t.TestData.out;
verifyError(t,@() msl.saveEMD(s,out,'session',@cancel),'msl:Cancel');
verifyFalse(t,isfile(out));
copyfile(t.TestData.src,out);
verifyError(t,@() msl.saveEMD(s,out,'session'),'msl:Exists');
verifyEqual(t,readBytes(out),readBytes(t.TestData.src));
end
function cancel(fraction,~)
if fraction>.65, error('msl:Cancel','Test interruption.'); end
end
function b = readBytes(path)
fid = fopen(path,'rb');
guard = onCleanup(@() fclose(fid)); %#ok<NASGU>
b = fread(fid,Inf,'*uint8');
end
