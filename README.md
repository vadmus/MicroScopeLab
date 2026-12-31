# MicroScope Lab

**0.1.0-alpha.1 · Data Viewer & Converter · MATLAB · MIT**

[Начало работы по-русски](docs/START-RU.md) · [Developer notes](docs/DEVELOPMENT.md) · [License](LICENSE)

MicroScope Lab opens scalar STEM images and frame series from Velox v9 EMD containers. The native MATLAB desktop viewer has a Russian interface. The same reader and exporter work from scripts. The desktop app reads one image plane at a time and only opens the source for reading.

## Quick start

Clone the repository or extract the source archive. In MATLAB Desktop, set the current folder to the directory containing `MicroScopeLab.m` and `+msl`. Target environment is MATLAB R2022b or later. No Python, Image Processing Toolbox or Velox installation is required by the MATLAB application.

```matlab
MicroScopeLab                       % Open a local EMD from the toolbar
demoMicroScopeLab                   % Or try the included synthetic fixture
```

## What this alpha does

- Uses operation paths to distinguish the acquisition from saved integration and filter results. Displays the HDF5 hierarchy and searchable frame metadata.
- Steps through frames, plays a series, adjusts contrast, measures distances and displays a scale bar. An original calibration and a working calibration coexist for each frame.
- Exports native unsigned 8-bit, unsigned 16-bit or single-precision values to TIFF, BigTIFF or little-endian RAW. Native PNG is available for unsigned integers. PNG and JPEG previews use one selected 8-bit display mapping.
- Writes a JSON manifest with frame order and calibration history limited to original and current values. Original frame JSON is opt-in. All exports go to new folders.

## Example for scripts

```matlab
r = msl.VeloxReader(fullfile('examples','synthetic.emd'));
disp(struct2table(r.Catalog))
s = r.series(1);
d = s.frame(2);
disp(d.Original)
s.setCalibration(2,msl.Calibration.make(0.15,0.20,'nm'));
writer = msl.FileExporter();
target = tempname;
manifest = writer.write(s,1:s.Descriptor.count,target,struct('format','tiff'));
disp(target)
s.reset(2)
```

## Verification and scope

```matlab
results = runtests('tests');
assertSuccess(results)
smokeViewer
```

The included example is generated from mathematical patterns. It exercises non-square planes, frame-dependent pixel spacings and signed floating-point values. The public package contains no microscope acquisitions.

Manual testing in MATLAB confirmed that the desktop app launches, opens EMD files, displays metadata and exports data. Independent Python checks covered the synthetic fixture and two Velox v9 acquisitions. The MATLAB automated test suite and the standalone build still need verification. The Python checker can compare a native export against its source.

This release supports the specific Velox v9 image layout documented in [Developer notes](docs/DEVELOPMENT.md). It reads existing DCFI and filter outputs. No registration, filtering or structural analysis is performed. Spectrum streams, other EMD variants, EMI/SER and 4D-STEM require separate readers. Check scale and orientation before quantitative use.

## License

The original project code, documentation and synthetic fixture are distributed under the [MIT License](LICENSE). Retain the copyright and permission notice in redistributed copies or substantial portions. MATLAB, MATLAB Runtime and optional Python dependencies have separate terms. Experimental files belong to their respective owners.
