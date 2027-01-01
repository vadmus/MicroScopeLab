function tests = testEMDCopy
tests = functiontests(localfunctions);
end

function setup(t)
t.TestData.root = tempname;
mkdir(t.TestData.root);
examples = fullfile(fileparts(fileparts(mfilename('fullpath'))),'examples');
t.TestData.src = fullfile(examples,'layers.emd');
t.TestData.basic = fullfile(examples,'synthetic.emd');
t.TestData.out = fullfile(t.TestData.root,'копия.emd');
end
function teardown(t)
rmdir(t.TestData.root,'s');
end

function testPlan(t)
r = msl.VeloxReader(t.TestData.src);
p = msl.emdPlan(r,'raw-only');
verifyEqual(t,p.keep,1);
verifyEqual(t,p.remove,[2 3]);
verifyEqual(t,p.annotations,1);
verifyTrue(t,ismember('/Data/Shape/shared',p.copy));
verifyFalse(t,ismember('/Data/Shape/local',p.copy));
verifyTrue(t,ismember('/Data/WienerFilterSettings/spare',p.copy));
verifyFalse(t,ismember('/Data/WienerFilterSettings/demo',p.copy));
end

function testSelections(t)
src = t.TestData.src; before = bytes(src);
reader = msl.VeloxReader(src);
s = reader.series(1);
s.setCalibration(1,msl.Calibration.make(2,3,'nm'));
modes = {'raw-only','no-wiener'};
for n=1:2
    out = fullfile(t.TestData.root,[modes{n} '.emd']);
    a = msl.saveEMD(reader,out,modes{n});
    verifyEqual(t,a.framesVerified,n*3);
    verifyEqual(t,a.annotationsRemoved,1);
    check = msl.VeloxReader(out);
    verifyEqual(t,check.Catalog,reader.Catalog(1:n));
    for j=1:n
        for field={'Data','Metadata','FrameLookupTable'}
            key = [reader.Catalog(j).path '/' field{1}];
            verifyEqual(t,h5read(src,key),h5read(out,key));
        end
    end
    verifyEqual(t,bytes(src),before);
end
verifyTrue(t,s.edited());
end

function testChainedAndExact(t)
out = t.TestData.out;
msl.saveEMD(t.TestData.src,out,'no-wiener');
raw = fullfile(t.TestData.root,'raw.emd');
msl.saveEMD(out,raw,'raw-only');
verifyError(t,@() msl.emdPlan(raw,'raw-only'),'msl:UnsafeGraph');
exact = fullfile(t.TestData.root,'all.emd');
msl.saveEMD(raw,exact,'all');
verifyEqual(t,bytes(raw),bytes(exact));
end

function testNoOverwrite(t)
src = t.TestData.src; out = t.TestData.out;
copyfile(src,out);
before = bytes(src);
verifyError(t,@() msl.saveEMD(src,src,'raw-only'),'msl:Exists');
verifyError(t,@() msl.saveEMD(src,out,'raw-only'),'msl:Exists');
verifyEqual(t,bytes(src),before);
verifyEqual(t,bytes(out),before);
end

function testUnknown(t)
src = t.TestData.basic; out = t.TestData.out;
verifyError(t,@() msl.saveEMD(src,out,'raw-only'),'msl:UnsafeGraph');
verifyFalse(t,isfile(out));
msl.saveEMD(src,out,'all');
verifyEqual(t,bytes(src),bytes(out));
end

function testCancellation(t)
src = t.TestData.src; out = t.TestData.out; before = bytes(src);
verifyError(t,@() msl.saveEMD(src,out,'raw-only',@cancelAfterWrite),'msl:Cancel');
verifyEqual(t,bytes(src),before);
verifyFalse(t,isfile(out));
entries = dir(t.TestData.root);
verifyEmpty(t,setdiff({entries.name},{'.','..'}));
end

function cancelAfterWrite(progress,~)
if progress>.5, error('msl:Cancel','Test interruption.'); end
end

function value = bytes(path)
fid = fopen(path,'rb');
closeFile = onCleanup(@() fclose(fid)); %#ok<NASGU>
value = fread(fid,Inf,'*uint8');
end
