# MicroScope Lab

**0.2.2 · STEM Viewer, Gaussian Blur & DCFI · MATLAB · MIT**

[Начало работы по-русски](docs/START-RU.md) · [Developer notes](docs/DEVELOPMENT.md) · [License](LICENSE)

MicroScope Lab opens scalar STEM images and frame series from Velox v9 EMD containers. The MATLAB desktop viewer has English menus and Russian controls. The same reader and exporter work from scripts. The desktop app reads one image plane at a time and only opens the source for reading.

## Quick start

Clone the repository or extract the source archive. In MATLAB Desktop, set the current folder to the directory containing `MicroScopeLab.m` and `+msl`. Target environment is MATLAB R2022b or later. No Python, Image Processing Toolbox or Velox installation is required by the MATLAB application.

```matlab
MicroScopeLab                       % Open a local EMD from the toolbar
demoMicroScopeLab                   % Or try the included synthetic fixture
```

## Try frame integration

Open `examples/layers.emd`, select **Demo HAADF**, then choose **Processing → DCFI…** (Drift-Corrected Frame Integration). Keep the mean and the default 8 px per-axis inter-frame search limit. The three 60 × 32 input frames yield one 48 × 32 image. Select the result in the main window. In **Метаданные**, the X corrections should be 0, −6 and −12 px. Save the current session under a new name and reopen the copy to check the registration table.

Use an unintegrated series with a fixed pixel size and consistent contrast. The estimator refines translations on a 0.05 px grid. Actual accuracy depends on the data. Repeated lattice peaks can lead to ambiguous shifts. Inspect the shifts before using a result quantitatively. The common crop excludes edges with incomplete coverage. Both mean and sum use all frames. No motion within a frame, rotation or scale change is modeled.

Version 0.2.2 restores the native MATLAB menus and window layout from 0.2.0. **File → Open…** is available on startup and after **File → Close**. **About → About MicroScopeLab…** shows the running version.

## Other menu commands

1. Use **File → Open…** to choose `examples/layers.emd`. The main window shows the selected layer. The right-hand list switches between calibration and searchable metadata.
2. Select **Processing → Gaussian Blur…** and enter σ in pixels (default 1). A new layer opens at the same frame in a separate window. The main view stays on the parent. Use the button in the result window to work on that layer in the main view.
3. **Layers** lets you open a comparison window, hide and show layers, delete a derived layer or a subtree, undo a layer action and inspect processing history. The acquisition is protected. Hiding a layer changes only the view.
4. Use **File → Save As EMD…** and keep the current session selected to persist changes in a new file. New images are stored under `/Data/Image` with MicroScope Lab processing records. **Save Original Data Only…** keeps the original acquisition. **Export…** uses the format and scope on the right. **Close** closes the document.

**Pre-release.** Gaussian and DCFI results use a MicroScope Lab extension. Velox interoperability is unverified. Use MicroScope Lab to reopen processed EMDs and TIFF/RAW to exchange quantitative results.

## Save an EMD copy

Open the synthetic three-layer example with `MicroScopeLab('examples/layers.emd')`. Select **Сохранить копию EMD…** and review the table before choosing a new file. An unchanged session defaults to an exact copy. After a layer edit, the current session is the default where available. The other modes operate on the original file. Each mode needs a new destination.

| Mode | Result for STEM → DCFI → Radial Wiener |
|---|---|
| `session` | Active layers, including hidden layers and new Gaussian and DCFI results |
| `all` | All layers and settings, byte-for-byte copy |
| `no-wiener` | Original STEM, vendor integration and stored MSL descendants of retained images |
| `raw-only` | Original STEM only |

The original acquisition is always protected. Each selective copy keeps entire image groups including the original frame metadata and frame lookup table. The writer rebuilds the affected links, indexes, layout and preview. Annotations specific to discarded displays are excluded. Shared annotations survive. Session calibration overrides stay in memory. Ambiguous native dependencies disable selective removal.

```matlab
src = fullfile('examples','layers.emd');
out = [tempname '.emd'];
report = msl.saveEMD(src,out,'raw-only');
disp(report)
MicroScopeLab(out)
```

Selective writing targets a limited Velox v9 STEM layout. Keep the original acquisition. Confirm a new copy in your version of Velox before using it for further work. See [verification instructions](docs/DEVELOPMENT.md).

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

The 0.2.0 GUI walkthrough was confirmed in MATLAB. For 0.2.2, static analysis and 18 Python tests passed. The numerical kernel was exercised in Octave with a direct DFT implementation. MATLAB Desktop and native MATLAB EMD save/reopen tests for this version still require a MATLAB installation.

The supported Velox v9 image layout is described in [Developer notes](docs/DEVELOPMENT.md). Spectrum streams, other EMD variants, EMI/SER and 4D-STEM require separate readers. Check scale and orientation before quantitative use.

## License

The original project code, documentation and synthetic fixtures are distributed under the [MIT License](LICENSE). Retain the copyright and permission notice in redistributed copies or substantial portions. MATLAB, MATLAB Runtime and optional Python dependencies have separate terms. Experimental files belong to their respective owners.
