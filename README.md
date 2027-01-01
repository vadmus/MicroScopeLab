# MicroScope Lab

**0.1.1 · STEM Viewer, Converter & EMD Copy · MATLAB · MIT**

[Начало работы по-русски](docs/START-RU.md) · [Developer notes](docs/DEVELOPMENT.md) · [License](LICENSE)

MicroScope Lab opens scalar STEM images and frame series from Velox v9 EMD containers. The native MATLAB desktop viewer has a Russian interface. The same reader and exporter work from scripts. The desktop app reads one image plane at a time and only opens the source for reading.

## Quick start

Clone the repository or extract the source archive. In MATLAB Desktop, set the current folder to the directory containing `MicroScopeLab.m` and `+msl`. Target environment is MATLAB R2022b or later. No Python, Image Processing Toolbox or Velox installation is required by the MATLAB application.

```matlab
MicroScopeLab                       % Open a local EMD from the toolbar
demoMicroScopeLab                   % Or try the included synthetic fixture
```

## Save an EMD copy in 0.1.1

Open the synthetic three-layer example with `MicroScopeLab('examples/layers.emd')`. Select **Сохранить копию EMD…** and review the table before choosing a new file. The exact copy is the default. A new destination is required in every mode.

| Mode | Result for STEM → DCFI → Radial Wiener |
|---|---|
| `all` | All layers and settings, byte-for-byte copy |
| `no-wiener` | Original STEM and DCFI |
| `raw-only` | Original STEM only |

The original acquisition is always protected. Each selective copy keeps entire image groups including the original frame metadata and frame lookup table. The writer rebuilds the affected links, indexes, layout and preview. Annotations specific to discarded displays are excluded. Shared annotations survive. Session calibration overrides stay in memory. If the graph is ambiguous, only the exact copy is offered.

```matlab
src = fullfile('examples','layers.emd');
out = [tempname '.emd'];
report = msl.saveEMD(src,out,'raw-only');
disp(report)
MicroScopeLab(out)
```

**Pre-release.** Selective writing targets a limited Velox v9 STEM layout. Keep the original acquisition. Confirm a new copy in your version of Velox before using it for further work. See [verification instructions](docs/DEVELOPMENT.md).

## Viewing and exporting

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

Both examples use mathematical patterns. The viewer fixture exercises non-square planes, frame-dependent pixel spacings and signed floating-point values. The public package contains no microscope acquisitions.

The earlier viewer was manually tested in MATLAB for opening files, reading metadata and exporting. Version 0.1.1 passed MATLAB static checks and 12 Python tests. An independent Python implementation verified both selective modes on a 50-frame acquisition, plus an exact copy on a single-frame acquisition. Execution of the new MATLAB writer and opening its output in Velox are still pending.

This release supports the specific Velox v9 image layout documented in [Developer notes](docs/DEVELOPMENT.md). It reads existing DCFI and filter outputs. No registration, filtering or structural analysis is performed. Spectrum streams, other EMD variants, EMI/SER and 4D-STEM require separate readers. Check scale and orientation before quantitative use.

## License

The original project code, documentation and synthetic fixtures are distributed under the [MIT License](LICENSE). Retain the copyright and permission notice in redistributed copies or substantial portions. MATLAB, MATLAB Runtime and optional Python dependencies have separate terms. Experimental files belong to their respective owners.
