function count = checkReference(file,reference,roundTrip)
%CHECKREFERENCE Compare the MATLAB reader to an independent h5py reference.
% With roundTrip=true also compare every exported TIFF/RAW pixel in a tempdir.
if nargin<3, roundTrip = false; end
r = msl.VeloxReader(file);
ref = jsondecode(fileread(reference));
assert(ref.schema==1,'Unsupported reference schema.');
assert(numel(r.Catalog)==numel(ref.datasets),'Different image count.');
count = 0;
if roundTrip
    work = tempname; mkdir(work);
    guard = onCleanup(@() rmdir(work,'s')); %#ok<NASGU>
end
for i=1:numel(r.Catalog)
    d = r.Catalog(i); q = ref.datasets(i);
    assert(strcmp(d.path,q.path) && strcmp(d.operation,q.operation) && strcmp(d.label,q.label), ...
        'Descriptor or order mismatch at dataset %d.',i);
    assert(isequal([d.width d.height d.count],[q.width q.height q.count]) && strcmp(d.type,q.type), ...
        'Dimensions or type mismatch.');
    s = r.series(i);
    for k=1:d.count
        doc = s.frame(k); a = doc.Pixels; f = q.frames(k);
        assert(isempty(doc.MetadataIssue),'Cannot decode metadata for frame %d.',k);
        assert(doc.Index==f.index && isa(a,q.type) && isequal(size(a),[q.height q.width]));
        assert(min(a(:))==cast(f.minimum,'like',a) && max(a(:))==cast(f.maximum,'like',a),'Range mismatch.');
        assert(abs(sum(double(a(:)))-f.total)<=max(1e-7,abs(f.total)*1e-12),'Sum mismatch.');
        p = f.probes;
        assert(isequal(a(sub2ind(size(a),p(:,1),p(:,2))),cast(p(:,3),'like',a)), ...
            'Pixel mismatch at frame %d. Check X/Y orientation.',k);
        c = doc.Original; v = f.calibration;
        assert(strcmp(v.unit,c.unit),'Calibration unit mismatch.');
        if ~strcmp(v.unit,'px')
            assert(all(abs([v.x-c.x v.y-c.y])<=1e-12*[v.x v.y]),'Scale mismatch.');
        end
        if ~isempty(f.dwellSeconds)
            assert(abs(str2double(string(doc.Metadata.Scan.DwellTime))-f.dwellSeconds)<1e-12);
        end
        if ~isempty(f.frameSeconds)
            assert(abs(str2double(string(doc.Metadata.Scan.FrameTime))-f.frameSeconds)<1e-10);
        end
        count = count + 1;
    end
    if roundTrip, verifyCopies(s,work,i); end
    fprintf('PASS   %s   %d x %d   %s   %d frames\n',d.label,d.width,d.height,d.type,d.count);
end
end

function verifyCopies(s,work,i)
d = s.Descriptor; writer = msl.FileExporter();
tDir = fullfile(work,sprintf('t%d',i)); rDir = fullfile(work,sprintf('r%d',i));
writer.write(s,1:d.count,tDir,struct('format','tiff'));
writer.write(s,1:d.count,rDir,struct('format','raw'));
t = Tiff(fullfile(tDir,'frames.tif'),'r');
tc = onCleanup(@() close(t)); %#ok<NASGU>
fid = fopen(fullfile(rDir,'frames.raw'),'rb','ieee-le'); assert(fid>=0);
fc = onCleanup(@() fclose(fid)); %#ok<NASGU>
for k=1:d.count
    if k>1, nextDirectory(t); end
    a = s.Reader.readPixels(s.Index,k);
    b = fread(fid,[d.width d.height],['*' d.type]).';
    assert(isequaln(a,b),'RAW data or order mismatch at frame %d.',k);
    assert(isequaln(a,read(t)),'TIFF data or order mismatch at frame %d.',k);
    meta = jsondecode(getTag(t,'ImageDescription'));
    assert(meta.frame==k,'Mismatch in TIFF page description.');
end
assert(lastDirectory(t) && isempty(fread(fid,1)),'Unexpected trailing frames.');
end
