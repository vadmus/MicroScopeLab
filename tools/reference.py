"""Independent readback checks and optional lossless conversion for Velox v9 images.

No GUI dependencies. Only use files from trusted sources. File paths, absolute time
and unfiltered instrument metadata are excluded from the compact reference.
"""
import argparse
import json
import math
import tempfile
from pathlib import Path
from urllib.parse import unquote

import h5py
import numpy as np
import tifffile
from PIL import Image

from processing import records, verify_layers


def json_record(d):
    return json.loads(d[0])


def json_meta(d, k):
    i = 0 if d.shape[1] == 1 else k
    return json.loads(d[:, i].tobytes().split(b"\0", 1)[0])


def calibration(m):
    b = m.get("BinaryResult", {})
    factors = {"m": 1e9, "mm": 1e6, "um": 1e3, "µm": 1e3, "nm": 1.0,
               "A": 0.1, "Å": 0.1, "pm": 0.001}
    try:
        x = float(b["PixelSize"]["width"]) * factors[b["PixelUnitX"]]
        y = float(b["PixelSize"]["height"]) * factors[b["PixelUnitY"]]
        if min(x, y) > 0 and all(map(math.isfinite, [x, y])):
            return dict(x=x, y=y, unit="nm")
    except (TypeError, ValueError, KeyError):
        pass
    return dict(x=None, y=None, unit="px")


def catalog(f):
    v = json_record(f["Version"])
    if v["format"].lower() != "velox" or str(v["version"]) != "9":
        raise ValueError("Expected Velox v9")
    names, roles = {}, {}
    for display in f.get("Presentation/Displays/ImageDisplay", {}).values():
        obj = json_record(display)
        names[obj["dataPath"]] = unquote(obj["display"]["label"])
    for i, op in enumerate(("StemInputOperation", "IntegrationOperation", "ImageFilteringOperation")):
        for row in f.get("Operations/" + op, {}).values():
            obj = json_record(row)
            roles[obj.get("imageOutputPath") or obj.get("dataPath")] = (i, op)
    items = []
    layers = records(f)
    for g in f["Data/Image"].values():
        a = g["Data"]
        if a.ndim != 3 or a.dtype.name not in ("uint8", "uint16", "float32"):
            raise ValueError(f"Unsupported image at {g.name}")
        h, w, n = a.shape
        if "FrameLookupTable" in g and not np.array_equal(g["FrameLookupTable"][:], np.arange(n)):
            raise ValueError("Non-sequential frame table")
        rank, op = roles.get(g.name, (3, "Unknown"))
        if g.name in layers:
            if op != "Unknown":
                raise ValueError("Conflicting vendor and MSL operations")
            rec = layers[g.name]
            rank, op = 3 + int(g.name[-8:]), rec["operation"]
            if op == "DCFI":
                names[g.name] = f"DCFI  ·  {rec['mode']}  ·  {rec['frames']} → 1"
            else:
                names[g.name] = f"Gaussian Blur  ·  σ = {rec['sigmaPx']:.8g} px"
        typ = "single" if a.dtype.name == "float32" else a.dtype.name
        items.append(dict(priority=rank, path=g.name, label=names.get(g.name, g.name.rsplit("/", 1)[1]),
                          operation=op, width=w, height=h, count=n, type=typ))
    if not items:
        raise ValueError("No images")
    return sorted(items, key=lambda x: x["priority"])


def read_frame(g, i, *, matlab=False):
    if not matlab:
        return g["Data"][:, :, i]
    # Emulate the high-level h5read slice and MATLAB's column-major reshape.
    slab = g["Data"][:, :, i:i+1].transpose(2, 1, 0)
    return np.reshape(slab, slab.shape[1:], order="F").T


def frame_record(g, i):
    a = read_frame(g, i)
    if not np.isfinite(a).all():
        raise ValueError("This reference test expects finite pixels")
    np.testing.assert_array_equal(a, read_frame(g, i, matlab=True))
    h, w = a.shape
    m = json_meta(g["Metadata"], i)
    scan = m.get("Scan", {})
    coords = [(0, 0), (0, min(1, w-1)), (min(1, h-1), 0),
              (h//2, w//3), (h-1, w-1), (h//4, 3*w//4)]
    return dict(index=i+1, minimum=float(a.min()), maximum=float(a.max()),
                total=float(a.sum(dtype=np.float64)), calibration=calibration(m),
                probes=[[y+1, x+1, float(a[y, x])] for y, x in coords],
                dwellSeconds=float(scan["DwellTime"]) if "DwellTime" in scan else None,
                frameSeconds=float(scan["FrameTime"]) if "FrameTime" in scan else None)


def exact(a, b):
    if a.dtype.name != b.dtype.name or a.shape != b.shape:
        raise ValueError("Type or shape mismatch")
    np.testing.assert_array_equal(a, b)


def export_checked(g, item, folder, big=False, check_previews=False):
    """Independent native TIFF and RAW copies. Each is read back before success."""
    folder.mkdir()
    dt = g["Data"].dtype.newbyteorder("<")
    raw_path = folder / "frames.raw"
    tiff_path = folder / "frames.tif"
    n = item["count"]
    big = big or g["Data"].size*dt.itemsize + 65536*n >= 3.8e9
    with raw_path.open("xb") as raw, tifffile.TiffWriter(tiff_path, bigtiff=big) as tif:
        for i in range(n):
            a = read_frame(g, i)
            raw.write(a.astype(dt, copy=False).tobytes(order="C"))
            cal = item["frames"][i]["calibration"]
            tags = {}
            if cal["unit"] == "nm" and min(cal["x"], cal["y"]) > 1e7/4.29e9:
                tags = dict(resolution=(1e7/cal["x"], 1e7/cal["y"]), resolutionunit="CENTIMETER")
            tif.write(a, metadata=None, photometric="minisblack", **tags,
                      description=json.dumps({"frame": i+1, "working": cal, "original": cal}))
    with tifffile.TiffFile(tiff_path) as tif, raw_path.open("rb") as raw:
        if len(tif.pages) != n or tif.is_bigtiff != big:
            raise ValueError("Wrong TIFF page count or mode")
        for i, page in enumerate(tif.pages):
            a = read_frame(g, i)
            exact(a, page.asarray())
            if json.loads(page.description)["working"] != item["frames"][i]["calibration"]:
                raise ValueError("TIFF metadata mismatch")
            b = np.fromfile(raw, dt, count=a.size).reshape(a.shape)
            exact(a, b)
            if check_previews:
                check_formats(a, folder)
        if raw.read(1):
            raise ValueError("Unexpected trailing bytes")
    info = dict(item, rawByteOrder="little-endian", rawLayout="frame,row,column (C)",
                bigTiff=big, indexBase=1, rawFile="frames.raw", tiffFile="frames.tif")
    (folder / "reference.json").write_text(json.dumps(info, indent=2), encoding="utf-8")


def check_formats(a, folder):
    """Check encoders. This does not simulate MATLAB's choice of JPEG codec."""
    p = folder / "preview.png"
    if a.dtype.kind == "u":
        Image.fromarray(a).save(p)
        with Image.open(p) as im:
            b = np.asarray(im)
            np.testing.assert_array_equal(a, b)
        p.unlink()
    lo, hi = np.percentile(a, [0.5, 99.5])
    v = np.round(np.clip((a.astype(float) - lo)/max(hi-lo, 1e-12), 0, 1)*255).astype("u1")
    for ext in ("png", "jpg"):
        p = folder / ("preview." + ext)
        Image.fromarray(v).save(p, quality=95)
        with Image.open(p) as im:
            b = np.asarray(im)
            if b.shape != a.shape or b.dtype != np.uint8:
                raise ValueError("Preview dimensions")
            if ext == "png":
                exact(v, b)
        p.unlink()


def check_export(f, folder):
    """Compare a MATLAB scientific export to its EMD, including frame order."""
    m = json.loads((folder / "manifest.json").read_text(encoding="utf-8"))
    g = f[m["dataset"]]
    fmt = m["format"]
    frames = m["frames"]
    if len(frames) != m["count"]:
        raise ValueError("Bad manifest")
    if fmt in ("bigtiff", "tiff"):
        with tifffile.TiffFile(folder / "frames.tif") as tif:
            if len(tif.pages) != len(frames) or (fmt == "bigtiff") != tif.is_bigtiff:
                raise ValueError("Bad page count or mode")
            for entry, p in zip(frames, tif.pages):
                exact(read_frame(g, entry["index"]-1), p.asarray())
                desc = json.loads(p.description)
                if desc["frame"] != entry["index"] or desc["working"] != entry["working"]:
                    raise ValueError("Page metadata mismatch")
    elif fmt == "raw":
        dt = g["Data"].dtype.newbyteorder("<")
        with (folder / "frames.raw").open("rb") as raw:
            for entry in frames:
                a = read_frame(g, entry["index"]-1)
                exact(a, np.fromfile(raw, dt, count=a.size).reshape(a.shape))
            if raw.read(1):
                raise ValueError("Trailing bytes")
    elif fmt == "png":
        for entry in frames:
            k = entry["index"]
            with Image.open(folder / f"frame_{k:06}.png") as im:
                np.testing.assert_array_equal(read_frame(g, k-1), np.asarray(im))
    else:
        raise ValueError("Only native TIFF, RAW and PNG exports are quantitative")
    print(f'Verified {len(frames)} frames: {folder}')


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("source", type=Path)
    p.add_argument("--report", type=Path, help="new JSON reference for checkReference.m")
    p.add_argument("--extract", type=Path, help="new folder for TIFF and RAW reference copies")
    p.add_argument("--roundtrip", action="store_true", help="temporary lossless and display checks")
    p.add_argument("--big", action="store_true", help="force BigTIFF")
    p.add_argument("--check", type=Path, help="validate a MATLAB export directory")
    args = p.parse_args()
    with h5py.File(args.source, "r") as f, tempfile.TemporaryDirectory() as temp:
        if args.check:
            check_export(f, args.check)
            return
        sets = catalog(f)
        if args.roundtrip:
            print("Processed frames checked:", verify_layers(f))
        if args.extract:
            args.extract.mkdir()
        for idx, item in enumerate(sets, 1):
            g = f[item["path"]]
            item["frames"] = [frame_record(g, i) for i in range(item["count"])]
            folder = args.extract or Path(temp)
            if args.roundtrip or args.extract:
                export_checked(g, item, folder / f"set_{idx:02}", args.big, args.roundtrip)
            print(idx, item["label"], item["width"], item["height"], item["count"],
                  item["type"], item["frames"][0]["calibration"])
        if args.report:
            with args.report.open("x", encoding="utf-8") as out:
                json.dump({"schema": 1, "datasets": sets}, out, indent=2, allow_nan=False)
        print("PASS", sum(d["count"] for d in sets), "frames")


if __name__ == "__main__":
    main()
