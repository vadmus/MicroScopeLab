function tests = testMicroScopeLab
tests = functiontests(localfunctions);
end

function setupOnce(t)
root = fileparts(fileparts(mfilename('fullpath')));
t.TestData.file = fullfile(root,'examples','synthetic.emd');
t.TestData.ref = fullfile(root,'examples','synthetic.json');
t.TestData.root = tempname; mkdir(t.TestData.root);
end
function teardownOnce(t)
rmdir(t.TestData.root,'s');
end
function setup(t)
t.TestData.reader = msl.VeloxReader(t.TestData.file);
end

function testReferenceRoundTrip(t)
verifyEqual(t,checkReference(t.TestData.file,t.TestData.ref,true),5);
end
function testOrientationAndRole(t)
r = t.TestData.reader;
verifyEqual(t,{r.Catalog.label},{'Demo HAADF','Preview(Demo)'});
s = r.series(1); doc = s.frame(3);
verifySize(t,doc.Pixels,[96 160]);
verifyEqual(t,doc.Pixels(1:2,1:3),uint16([3000 3001 3002; 3003 3004 3005]));
verifyTrue(t,contains(doc.MetadataText,'Test.key'));
verifyTrue(t,contains(doc.MetadataText,'Модель Å'));
verifyTrue(t,any(contains(msl.metadataRows(doc.Metadata),'Scan.FrameTime')));
verifyTrue(t,didThrow(@() s.frame(0)));
verifyTrue(t,didThrow(@() s.frame(5)));
end
function testCalibrationIsSessionLocal(t)
s = t.TestData.reader.series(1);
one = s.frame(1); two = s.frame(2);
verifyEqual(t,one.Original.x,.1,'AbsTol',1e-12);
verifyEqual(t,two.Original.x,.2,'AbsTol',1e-12);
new = msl.Calibration.make(.35,.42,'nm');
s.setCalibration(1:4,new); s.reset(2);
doc = s.frame(1); restored = s.frame(2);
verifyEqual(t,doc.Calibration,new); verifyEqual(t,doc.Original,one.Original);
verifyEqual(t,restored.Calibration,two.Original);
verifyEqual(t,doc.Pixels,one.Pixels);
s.reset(1:4); verifyFalse(t,s.edited());
end
function testReferenceDistanceAndUnits(t)
p = [10 20;13 24];
c = msl.Calibration.twoPoint(p,10,'Å');
verifyEqual(t,c.x,2); verifyEqual(t,c.y,2);
nm = msl.Calibration.convert(c,'nm');
verifyEqual(t,nm.x,.2,'AbsTol',1e-14);
r = msl.Calibration.twoPoint(p,sqrt(73),'1/nm',2);
verifyEqual(t,r.y,2,'AbsTol',1e-14);
verifyEqual(t,msl.Calibration.distance(r,p),sqrt(73),'AbsTol',1e-14);
verifyError(t,@() msl.Calibration.convert(r,'nm'),'msl:Dimension');
verifyError(t,@() msl.Calibration.twoPoint(ones(2),1,'nm'),'msl:Points');
verifyTrue(t,didThrow(@() msl.Calibration.make(-1,2,'nm')));
verifyTrue(t,didThrow(@() msl.Calibration.make(NaN,2,'nm')));
empty = msl.Calibration.original(struct());
verifyEqual(t,empty.unit,'px'); verifyEqual(t,msl.Calibration.distance(empty,p),5);
end
function testMetadataIsolationAndOrder(t)
s = t.TestData.reader.series(1); writer = msl.FileExporter();
s.setCalibration(2,msl.Calibration.make(1,3,'1/nm'));
dest = fullfile(t.TestData.root,'order');
writer.write(s,[3 2],dest,struct('includeMetadata',true));
m = jsondecode(fileread(fullfile(dest,'manifest.json')));
verifyEqual(t,m.frames(1).index,3);
verifyEqual(t,m.frames(2).working.unit,'1/nm');
verifyEqual(t,m.frames(2).original.unit,'nm');
verifyTrue(t,isfile(fullfile(dest,'metadata_000002.json')));
verifyError(t,@() writer.write(s,1,dest),'msl:Exists');
a = s.frame(2);
verifyEqual(t,imread(fullfile(dest,'frames.tif'),2),a.Pixels);
end
function testBigTiffFloatAndNoRescaling(t)
s = t.TestData.reader.series(2); a = s.frame(1); writer = msl.FileExporter();
dest = fullfile(t.TestData.root,'big');
writer.write(s,1,dest,struct('format','bigtiff','limits',[0 1]));
f = fullfile(dest,'frames.tif');
fid = fopen(f,'rb'); hdr = fread(fid,4,'*uint8'); fclose(fid);
verifyTrue(t,isequal(hdr.',uint8([73 73 43 0])) || isequal(hdr.',uint8([77 77 0 43])));
tf = Tiff(f,'r'); clean = onCleanup(@() close(tf)); %#ok<NASGU>
verifyEqual(t,read(tf),a.Pixels);
verifyEqual(t,getTag(tf,'SampleFormat'),Tiff.SampleFormat.IEEEFP);
verifyLessThan(t,min(a.Pixels(:)),single(0));
verifyFalse(t,isfile(fullfile(dest,'metadata_000001.json')));
verifyError(t,@() writer.write(s,1,[dest 'other'],struct('format','png')),'msl:PngFloat');
end
function testPNGandJPEG(t)
s = t.TestData.reader.series(1); a = s.frame(2); writer = msl.FileExporter();
for fmt = {'png','png-view','jpeg'}
    dest = fullfile(t.TestData.root,fmt{1});
    m = writer.write(s,2,dest,struct('format',fmt{1},'limits',[2000 2255]));
    out = imread(fullfile(dest,sprintf(m.storage,2)));
    verifySize(t,out,size(a.Pixels));
    if strcmp(fmt{1},'png')
        verifyEqual(t,out,a.Pixels);
    else
        verifyClass(t,out,'uint8');
        if strcmp(fmt{1},'png-view'), verifyEqual(t,out(1,1:3),uint8([0 1 2])); end
    end
end
end
function testCancelCleansPartial(t)
s = t.TestData.reader.series(1); writer = msl.FileExporter();
dest = fullfile(t.TestData.root,'cancel');
verifyError(t,@() writer.write(s,[1 2],dest,struct('progress',@abortAfterOne)),'msl:Cancel');
verifyFalse(t,isfolder(dest));
end
function testContrast(t)
v = msl.contrast([1 1 1 NaN]);
verifyTrue(t,all(isfinite(v)) && v(1)<v(2));
verifyEqual(t,msl.contrast([NaN Inf]),[0 1]);
end
function abortAfterOne(j,~)
if j==1, error('msl:Cancel','Cancelled from test.'); end
end
function tf = didThrow(fn)
tf = false;
try
    fn();
catch
    tf = true;
end
end
