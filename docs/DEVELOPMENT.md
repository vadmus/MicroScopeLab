# Developer notes

## Project structure

| File or class | Responsibility |
|---|---|
| `MicroScopeLab.m`, `+msl/viewer.m` | Desktop entry point and callbacks |
| `msl.DataReader`, `msl.VeloxReader` | Catalog, one image plane and frame JSON per request |
| `msl.ImageSeries` | Mutable, session-local calibration overrides by one-based index |
| `msl.ImageDocument` | Value snapshot of one plane, metadata and both scales |
| `msl.Calibration` | Unit conversion, two-point scaling and distance calculations |
| `msl.Exporter`, `msl.FileExporter` | Streaming export to a new folder |
| `tests`, `examples`, `tools` | MATLAB tests, synthetic fixture and independent Python verifier |

Allocate one series object for each dataset whose edits should persist. Reopening `reader.series(i)` creates a new session. Re-read a frame after changing calibration. A document already returned by `frame` remains a snapshot.

### Supported EMD layout

The reader accepts `/Version` with format Velox and version 9. Only `/Data/Image/<id>/Data` with an unsigned 8-bit, unsigned 16-bit or real float32 scalar at each point is supported. A non-sequential `FrameLookupTable` causes that dataset to be skipped with a diagnostic. The original HDF5 tree remains visible when any supported image is available.

HDF5 storage is [Y, X, frame]. MATLAB high-level indexing sees [frame, X, Y]. The reader requests [1, width, height] starting at [k, 1, 1], reshapes to [width, height] and transposes once without conjugation. Metadata is [bytes, frame] on disk, [frame, bytes] in MATLAB. UTF-8 is decoded up to the first zero byte. One common metadata record can be shared between frames. If a record cannot be decoded, pixel values remain accessible and the scale is unknown.

The catalog joins `/Operations/StemInputOperation`, `IntegrationOperation` and `ImageFilteringOperation` to data groups by path. `/Presentation/Displays/ImageDisplay` provides percent-encoded labels. Presentation transforms, overlays, display indices and vendor LUTs are not applied. Frame 1 is the initial view. There is no vendor runtime, registration or filtering code.

For a reference of length L and a known ratio r = sy/sx, the two-point calculation is sx = L / hypot(Δx, r Δy) and sy = r sx. Measurements use pixel centres. The displayed field width is Nx times sx. No interpolation is applied to exported pixel arrays.

### Extending the application

Implement the abstract reader contract and populate descriptors with fields matching `VeloxReader.Catalog`. The viewer currently constructs a Velox reader and uses its HDF5 tree and notes. Add a file dispatcher and an appropriate inspector when introducing another format. The exporter accepts a series and an ordered list of distinct frame numbers. Supply a function handle as `options.progress` with arguments (completed, total). Throw an exception to cancel. The exporter refuses existing destinations and removes its incomplete files after a handled error.

```matlab
r = msl.VeloxReader('examples/synthetic.emd');
s = r.series(1);
c = msl.Calibration.twoPoint([10 10; 40 50],2,'nm',1);
s.setCalibration(1:4,c);
exporter = msl.FileExporter();
opts = struct('format','raw','includeMetadata',false);
manifest = exporter.write(s,[3 1],tempname,opts);
```

The format values are `tiff`, `bigtiff`, `raw`, `png`, `png-view` and `jpeg`. For previews, supply a two-element increasing vector in `options.limits`. By default the script API takes its whole-series window from the first selected frame. Non-finite values in previews map to black.

## Independent verification

Python 3.11 or later is recommended for the optional tools. They do not run inside the MATLAB viewer. Install the dependencies in a virtual environment, then run from the repository root.

```sh
python -m pip install -r tools/requirements.txt
python -m unittest discover -s tools
python tools/reference.py examples/synthetic.emd --roundtrip --big
python tools/reference.py example.emd --report reference.json --roundtrip
python tools/reference.py example.emd --check path/to/matlab-export
python tools/reference.py example.emd --extract new-output-folder
```

The strict checker expects finite scalar images, valid per-frame or shared JSON and a known v9 layout. It can independently extract native TIFF and RAW plus a separate reference JSON. The `--check` option tests native TIFF, BigTIFF, RAW or PNG exported by MATLAB. The reference JSON records pixel probes and dataset identifiers. Keep real acquisition reports private. The reference tool is intentionally independent of the application and only normalizes spatial units to nm.

```matlab
checkReference('example.emd','reference.json',true)
```

This tests per-frame descriptors, dimensions, dtype, metadata, calibration, intensity statistics and six indexed pixels against Python. The final argument additionally enables a full readback of temporary MATLAB TIFF and RAW files. For arbitrary datasets, preflight disk space for two copies of all selected pixels. The synthetic fixture is included. Its generator `tools/make_demo.py` only creates a new file. Regenerate its JSON with the reference tool if changing the fixture.

## Before tagging a release

1. On MATLAB Desktop run `results = runtests('tests'); assertSuccess(results); smokeViewer`. Verify zoom, point picking, reset, progress cancellation, UTF-8 paths and frame order with local acquisitions. Check an export with the Python verifier.
2. For a standalone build, use `buildStandalone` on the target platform with MATLAB Compiler installed. The output directory is `build/<architecture>`. Keep the license with the executable. Test on a separate machine with the corresponding MATLAB Runtime. No binary or runtime ships in this source alpha.
3. Inspect the files staged for Git. Only the synthetic EMD and its synthetic reference belong in the public fixture directory. Keep private examples, metadata and test reports outside the repository.
4. Record MATLAB and OS versions, supported container versions, known failures and changes in the release notes. Reports should include an anonymized shape, type and reproducer whenever possible.

### References

- [MathWorks HDF5 array conventions](https://www.mathworks.com/help/matlab/import_export/export-to-hdf5-files.html)
- [HDF5 subset reading](https://www.mathworks.com/help/matlab/ref/h5read.html)
- [MATLAB Tiff and BigTIFF](https://www.mathworks.com/help/matlab/ref/tiff.html)
- [Standalone application builds](https://www.mathworks.com/help/compiler/compiler.build.standaloneapplication.html)
- [MIT license](https://opensource.org/license/mit)
