# Developer notes

## Project structure

| File or class | Responsibility |
|---|---|
| `MicroScopeLab.m`, `+msl/viewer.m` | Desktop entry point and callbacks |
| `msl.DataReader`, `msl.VeloxReader` | Catalog, one image plane and frame JSON per request |
| `msl.ImageSeries` | Per-frame working scales and lazy spatial filters |
| `msl.LayerSession` | Stable indices, dependency graph, visibility, removal, undo and save plans |
| `msl.gaussianBlur`, `msl.blurDescriptor` | Pixel transform and shared on-disk processing schema |
| `msl.dcfi`, `msl.dcfiDescriptor` | Drift estimation, common crop, integration and trace validation |
| `msl.aboutDialog` | Version information and lattice illustration |
| `msl.blurDialog`, `msl.dcfiDialog`, `msl.layerWindow` | Parameter entry and independent frame comparison |
| `msl.ImageDocument` | Value snapshot of one plane, metadata and both scales |
| `msl.Calibration` | Unit conversion, two-point scaling and distance calculations |
| `msl.Exporter`, `msl.FileExporter` | Streaming export to a new folder |
| `msl.emdPlan`, `msl.saveEMD`, `msl.copyDialog` | Validate the graph, write and verify a new copy, preview the selection |
| `tests`, `examples`, `tools` | MATLAB tests, synthetic fixture and independent Python verifier |

Allocate one series object for each dataset whose edits should persist. Reopening `reader.series(i)` creates a new session. Re-read a frame after changing calibration. A document already returned by `frame` remains a snapshot.

### Native menus

The main figure owns four native `uimenu` objects. File, Layers and Processing use the same construction and layout as 0.2.0. About is a fourth top-level menu. The desktop smoke test checks their parentage, the five File callbacks, DCFI availability and the About version. Manually open File before loading data and after closing the document to verify actual mouse interaction.

### Supported EMD layout

The reader accepts `/Version` with format Velox and version 9. Only `/Data/Image/<id>/Data` with an unsigned 8-bit, unsigned 16-bit or real float32 scalar at each point is supported. A non-sequential `FrameLookupTable` causes that dataset to be skipped with a diagnostic. The original HDF5 tree remains visible when any supported image is available.

HDF5 storage is [Y, X, frame]. MATLAB high-level indexing sees [frame, X, Y]. The reader requests [1, width, height] starting at [k, 1, 1], reshapes to [width, height] and transposes once without conjugation. Metadata is [bytes, frame] on disk, [frame, bytes] in MATLAB. UTF-8 is decoded up to the first zero byte. One common metadata record can be shared between frames. If a record cannot be decoded, pixel values remain accessible and the scale is unknown.

The catalog joins `/Operations/StemInputOperation`, `IntegrationOperation` and `ImageFilteringOperation` to data groups by path. `/Presentation/Displays/ImageDisplay` provides percent-encoded labels. Presentation transforms, overlays, display indices and vendor LUTs are not applied. Frame 1 is the initial view. Vendor processing is never re-executed.

For a reference of length L and a known ratio r = sy/sx, the two-point calculation is sx = L / hypot(Δx, r Δy) and sy = r sx. Measurements use pixel centres. The displayed field width is Nx times sx. No interpolation is applied to exported pixel arrays.

### Derived layers in 0.2.2

A session assigns stable indices to series. Native deletion is allowed only after graph verification. Stored MSL layers point to an earlier parent. A live Gaussian result holds its nearest stored ancestor, a sequence of Gaussian parameters and a snapshot of working calibration overrides. Undo records membership and visibility, without copying pixel stacks. Navigation and export read a single frame. Gaussian blur uses two normalized 1D convolutions with replicated boundaries, double arithmetic and float32 output at each step. Finite pixels and 0 < σ ≤ 100 px are required.

A session save stages the source or a selected native subset. Retained stored results are copied without recalculation. New results are materialized frame by frame and read back, including image metadata and the frame lookup table. The reader then verifies catalog order and descriptors. Every new group has a stable path `/Data/Image/msl-XXXXXXXX` and a `MicroScopeLab` JSON attribute. The synthetic primary image with σ = 1.25 px yields the following record.

```json
{"schema":"MicroScopeLab/1","operation":"GaussianBlur","parentPath":"/Data/Image/z-source","sigmaPx":1.25,"radiusPx":4,"boundary":"replicate","axes":"XY"}
```

These are application-specific images. There is no synthetic vendor operation, display or feature record. Velox may ignore the images or reject the modified file. Keep the source. Stored visibility, window positions, undo and calibration overrides are outside the extension. The acquisition JSON stays unchanged. Export manifests include the immediate processing step for Gaussian and DCFI results.

### Drift-Corrected Frame Integration

`LayerSession.addDCFI` runs two passes over the selected series. The first uses a tapered, mean-subtracted plane, a radial frequency weight and normalized FFT cross-correlation with the running mean of the aligned spectra. Search starts at the preceding correction, initially zero. The default bound is 8 pixels per axis per frame. A local inverse DFT evaluates a 31 × 31 neighborhood at 1/20 px spacing around the winning integer peak. See [Guizar-Sicairos, Thurman and Fienup (2008)](https://doi.org/10.1364/OL.33.000156) for the local DFT approach. This implementation estimates translations only. Periodic samples can produce a strong false maximum. The grid interval does not guarantee an error bound.

The second pass samples unwindowed parent planes with bilinear interpolation. For corrections (dx, dy), the input coordinate is (x − dx, y − dy). In one-based coordinates the common support starts at (1, 1) + ceil(max corrections) and ends at (width, height) + floor(min corrections), componentwise. Every output pixel uses all frames. The double accumulator is divided by the frame count in mean mode, then cast to single. The session caches one integrated plane. Failure or cancellation before completion leaves the undo history intact.

A DCFI group stores float32 `Data` with on-disk shape [height, width, 1], one reference `Metadata` column, `FrameLookupTable` containing zero and a float64 `Registration` array [frame count, 4] on disk. MATLAB sees [4, frame count]. The `MicroScopeLab` attribute identifies the parent, algorithm, mode, source count, grid spacing, maximum step, interpolation and one-based crop origin in frame 1. The four registration columns are applied X (right), applied Y (down), normalized correlation peak and strongest competing integer peak divided by the refined peak. Candidates within 4 px of the winner are excluded from the ratio. Frame 1 is [0, 0, 1, 0]. The viewer flags ratios ≥ 0.9 and shifts within 0.05 px of a search bound. Flat frames, peaks below 0.1, inconsistent scales and an empty intersection stop the operation.

`tools/reference.py --roundtrip` uses NumPy to recompute saved Gaussian frames and DCFI intensities from the recorded shifts. The Python copy verifier checks the registration bytes, parent order, metadata and lookup tables. MATLAB checks include `tests/testDCFI.m`, `tests/testLayers.m` and `smokeViewer.m`. See the [GUI walkthrough](START-RU.md) for a manual comparison and save/reopen procedure.

### EMD copy contract

The `all` mode streams and verifies every byte. Selective modes require one STEM input and its feature and display. Optional DCFI must have a shift measurement and integration. Optional filtering must be a Radial Wiener result. Feature, operation, display and layout references must agree. The writer declines unrecognized records, missing frame tables and unsupported graph topologies. It does not guess from label text or image intensity. A retained output must never reference a removed layer.

`msl.emdPlan(reader,'inspect')` validates without writing. `msl.saveEMD(source,destination,mode,progress)` creates a fresh plan and stages a temporary file in the destination directory. HDF5 object copies preserve each retained image group. The writer updates affected JSON records, regenerates the optional JPEG from the first primary frame and reads back the result. It compares frame bits, full metadata including padding and lookup tables. The optional callback receives a fraction and message and can abort by raising an error. The MATLAB writer requires the JVM. Use a local filesystem with sufficient space for the full output. The Python writer and non-Windows MATLAB writer use hard links to commit without replacement.

The independent Python implementation can generate a copy or verify a MATLAB result. Use a new filename for the first command. Add `--check` for read-only verification. Modes are `all`, `no-wiener` and `raw-only`. The synthetic three-layer fixture is generated by `tools/make_layers.py` and includes a shared overlay. Pixel values are illustrative.

```sh
python tools/emd_copy.py examples/layers.emd filtered-out.emd --mode no-wiener
python tools/emd_copy.py examples/layers.emd filtered-out.emd --mode no-wiener --check
```

The 0.1.1 Python tests cover overwrite races, interrupted verification, graph errors, single-bit changes, chained saves and shared annotations. Opening a selective MATLAB copy in Velox is a separate acceptance test. Check the layer list, first and last retained frame, scale, annotations and operation links. Neither successful HDF5 reading nor a matching pixel array proves vendor compatibility.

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

## Stable release checklist

1. On MATLAB Desktop run `results = runtests('tests'); assertSuccess(results); smokeViewer`. Verify zoom, point picking, reset, progress cancellation, UTF-8 paths and frame order with local acquisitions. Check an export with the Python verifier.
2. For a standalone build, use `buildStandalone` on the target platform with MATLAB Compiler installed. The output directory is `build/<architecture>`. Keep the license with the executable. Test on a separate machine with the corresponding MATLAB Runtime. No binary or runtime ships in this source pre-release.
3. Inspect the files staged for Git. Only generated EMD examples and their synthetic references belong in the public fixture directory. Keep private examples, metadata and test reports outside the repository.
4. Record MATLAB and OS versions, supported container versions, known failures and changes in the release notes. Reports should include an anonymized shape, type and reproducer whenever possible.

### References

- [MathWorks HDF5 array conventions](https://www.mathworks.com/help/matlab/import_export/export-to-hdf5-files.html)
- [HDF5 subset reading](https://www.mathworks.com/help/matlab/ref/h5read.html)
- [MATLAB Tiff and BigTIFF](https://www.mathworks.com/help/matlab/ref/tiff.html)
- [Standalone application builds](https://www.mathworks.com/help/compiler/compiler.build.standaloneapplication.html)
- [MIT license](https://opensource.org/license/mit)
