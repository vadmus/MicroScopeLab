"""Independent Velox v9 selective-copy writer and verifier for MicroScope Lab."""
import argparse
import copy
import io
import json
import os
from pathlib import Path
import shutil
import tempfile

import h5py
import numpy as np
from PIL import Image

from processing import records


def require(condition, message):
    if not condition:
        raise ValueError(message)


def refs(x):
    if isinstance(x, dict):
        x = list(x.values())
    if isinstance(x, list):
        for item in x:
            yield from refs(item)
    elif isinstance(x, str) and x.startswith("/"):
        yield x


def only(items):
    require(len(items) == 1, "Expected a unique reference")
    return next(iter(items))


def same(a, b, label):
    require(sorted(a) == sorted(b), f"Inconsistent {label}")


def inspect(f, mode="inspect"):
    """Validate before selection. Do not infer roles from UUID order or labels."""
    require(mode in {"inspect", "raw-only", "no-wiener"}, "Unsupported mode")
    r, groups = {}, set()

    def collect(group):
        require(not group.attrs or group.name.startswith("/Data/Image/"), "Unknown group attributes")
        addr = h5py.h5o.get_info(group.id).addr
        require(addr not in groups, "Aliased group")
        groups.add(addr)
        for name in group:
            require(isinstance(group.get(name, getlink=True), h5py.HardLink), "Non-local HDF5 link")
            obj = group[name]
            if isinstance(obj, h5py.Group):
                collect(obj)
                continue
            require(isinstance(obj, h5py.Dataset) and not obj.is_virtual and not obj.external,
                    "Unsupported external storage or named datatype")
            key = obj.name
            if key.startswith("/Data/Image/") or key == "/Thumbnail.jpg":
                continue
            st = h5py.check_string_dtype(obj.dtype)
            require(obj.shape == (1,) and st and st.length is None, f"Unexpected record {key}")
            r[key] = json.loads(obj[0])
            require(isinstance(r[key], dict), f"Invalid record {key}")

    collect(f)
    version = r["/Version"]
    require(version["format"] == "Velox" and str(version["version"]) == "9", "Expected Velox v9")
    orig = copy.deepcopy(r)
    for k, v in r.items():
        require(all(path in f for path in refs(v)), f"Broken input reference at {k}")

    def family(prefix):
        return {k for k in r if k.startswith(prefix + "/")}

    def op(kind):
        return family("/Operations/" + kind + "Operation")

    def feature(kind):
        return family("/Features/" + kind + "Feature")

    def outputs(key, expected):
        same([row["operation"] for row in r[key]["outputs"]], expected, key)

    stem = only(op("StemInput"))
    levels, dc, shift, flt = op("DisplayLevels"), op("Integration"), op("ShiftMeasurement"), op("ImageFiltering")
    sf, df, ff = feature("STEM"), feature("Dcfi"), feature("ImageFiltering")
    displays = family("/Presentation/Displays/ImageDisplay")
    html = family("/Presentation/Displays/HtmlDisplay")
    ann = family("/Presentation/Overlays/Annotation")
    shapes, settings = family("/Data/Shape"), family("/Data/WienerFilterSettings")
    layout = "/Application/Velox/DisplayLayout"
    indices = {"/Operations/Operations": ("operations", {stem} | levels | dc | shift | flt),
               "/Features/Features": ("features", sf | df | ff),
               "/Presentation/DisplayIndex": ("displays", displays | html)}
    known = {layout, "/Version", "/Experiment", "/Info"} | family("/Data/Text") | ann | shapes | settings
    for k, (field, members) in indices.items():
        known |= {k} | members
        require(list(r[k]) == [field] and isinstance(r[k][field], list), f"Invalid {field}")
        same([only(list(refs(item))) for item in r[k][field]], members, field)
    same(r, known, "inventory")
    require(len(dc) == len(df) == len(shift) <= 1 and len(flt) == len(ff) <= 1,
            "Ambiguous graph")
    stem_feature = r[only(sf)]
    require(only(stem_feature["stemInputOperations"]) == stem, "STEM mismatch")
    src = r[stem]["dataPath"]
    level = only(stem_feature["displayLevelsOperations"])
    view = only(stem_feature["imageDisplays"])
    images, views, mapped_levels = [src], [view], [level]
    outputs(level, [view])
    source_edges = [level]
    remove = set()
    if dc:
        integration, motion = only(dc), only(shift)
        d = r[only(df)]
        require(d["integrationOperation"] == integration and d["shiftMeasurementOperation"] == motion
                and not r[motion]["dataPath"], "Unrecognized DCFI path")
        source_edges.append(motion)
        mapped_levels.append(d["displayLevelsOperation"])
        images.append(r[integration]["dataPath"])
        views.append(d["imageDisplay"])
        outputs(motion, [integration])
        outputs(mapped_levels[-1], [views[-1]])
        outputs(integration, [mapped_levels[-1], *flt])
        if mode == "raw-only":
            remove |= dc | shift | df | {views[-1], mapped_levels[-1], images[-1]}
    else:
        source_edges.extend(flt)
    outputs(stem, source_edges)
    if flt:
        key = only(flt)
        v, fx = r[key], r[only(ff)]
        require(v["filterType"] == "RadialWiener" and v["settingsPath"] in settings
                and fx["imageFilteringOperationRecord"] == key and not v["outputs"], "Unknown filter")
        images.append(v["imageOutputPath"])
        views.append(fx["imageDisplay"])
        if mode != "inspect":
            remove |= ff | flt | {v["settingsPath"], views[-1], images[-1]}
    same(views, displays, "display mapping")
    same(mapped_levels, levels, "display levels")
    extensions = records(f)
    same(images + list(extensions), [g.name for g in f["/Data/Image"].values()], "images")
    native_changed = bool(remove)
    for key, record in extensions.items():
        if mode == "raw-only" or record["parentPath"] in remove:
            remove.add(key)
    require(src not in remove, "Cannot remove the acquisition")
    require(mode == "inspect" or remove, "No matching derived layer")
    lost, kept, ids, all_ids = set(), set(), [], []
    for img, key in zip(images, views):
        require(r[key]["dataPath"] == img, "Display mismatch")
        g = f[img]
        same(g.keys(), ["Data", "Metadata", "FrameLookupTable"], "image group")
        data, meta, lut = g["Data"], g["Metadata"], g["FrameLookupTable"]
        require(data.ndim == 3 and min(data.shape) > 0 and data.dtype.name in ("uint8", "uint16", "float32"),
                "Unsupported pixels")
        require(meta.ndim == 2 and meta.shape[1] in (1, data.shape[2]) and meta.dtype == np.uint8
                and np.array_equal(lut[:], np.arange(data.shape[2])), "Invalid metadata or frame table")
        display = r[key]["display"]
        links = set(refs(display["overlays"]))
        require(links <= ann, "Unknown overlay")
        all_ids.append(display["id"])
        if key in remove:
            lost.update(links)
        else:
            kept.update(links)
            ids.append(display["id"])

    def display_ids(node):
        for tab in node["tabs"]:
            for entry in tab["displayIds"]:
                yield from entry.values()
        for child in node["splitters"]:
            yield from display_ids(child)

    same(list(display_ids(r[layout]["rootNode"])), all_ids, "display layout")
    require(len(set(all_ids)) == len(all_ids), "Repeated display id")
    lost -= kept
    require(all(r[k]["dataPath"] in shapes for k in ann), "Orphan annotation")
    remove |= lost | ({r[k]["dataPath"] for k in lost} - {r[k]["dataPath"] for k in ann-lost})
    if native_changed:
        for k, (field, _) in indices.items():
            r[k][field] = [x for x in r[k][field] if not set(refs(x)) & remove]
        for k in ({stem} | dc) - remove:
            r[k]["outputs"] = [x for x in r[k]["outputs"] if x["operation"] not in remove]
        tabs = [dict(stretchFactor="1", index=str(j), selectedTab="0", displayIds=[{"0": key}])
                for j, key in enumerate(ids)]
        r[layout] = dict(rootNode=dict(stretchFactor="0", index="-1", orientation="1", splitters="", tabs=tabs))
    r = {key: val for key, val in r.items() if key not in remove}
    for key, obj in r.items():
        require(not (set(refs(obj)) & remove), f"Residual reference at {key}")
    return dict(images=[key for key in images + list(extensions) if key not in remove], records=r,
                changed={key for key in r if r[key] != orig[key]}, annotations=len(lost),
                thumbnail="/Thumbnail.jpg" in f)


def thumbnail(a):
    step = max(1, (max(a.shape)+1023)//1024)
    v = a[::step, ::step].astype(float)
    if np.isfinite(v).any():
        lo, hi = np.percentile(v[np.isfinite(v)], [.5, 99.5])
        v = (v-lo) / (hi-lo if hi > lo else 1)
    buf = io.BytesIO()
    Image.fromarray(np.rint(np.clip(np.nan_to_num(v), 0, 1)*255).astype("u1")).save(buf, "JPEG", quality=90)
    return np.frombuffer(buf.getvalue(), dtype="u1")


def write_selected(f, stage, plan):
    with h5py.File(stage, "x") as out:
        for key in [*plan["images"], *plan["records"]]:
            folder, name = key.rsplit("/", 1)
            f.copy(key, out.require_group(folder or "/"), name=name)
            if key in plan["changed"]:
                out[key][0] = json.dumps(plan["records"][key], ensure_ascii=True).encode("ascii")
        if plan["thumbnail"]:
            data = thumbnail(f[plan["images"][0]]["Data"][:, :, 0])
            out.create_dataset("Thumbnail.jpg", data=data, chunks=data.shape)


def verify(source, target, mode):
    if mode == "all":
        with open(source, "rb") as a, open(target, "rb") as b:
            while True:
                part = a.read(2**20)
                require(part == b.read(2**20), "Byte mismatch")
                if not part:
                    break
        return {"exact": True}
    with h5py.File(source, "r") as f, h5py.File(target, "r") as out:
        plan, actual = inspect(f, mode), inspect(out)
        require(actual["images"] == plan["images"], "Unexpected image selection")
        expected_ops = {k: op for k, op in records(f).items() if k in plan["images"]}
        require(records(out) == expected_ops, "Unexpected processing history")
        require(actual["records"] == plan["records"], "Unexpected JSON records")
        require(actual["thumbnail"] == plan["thumbnail"], "Thumbnail presence mismatch")
        if actual["thumbnail"]:
            with Image.open(io.BytesIO(out["Thumbnail.jpg"][:].tobytes())) as preview:
                preview.load()
        n = 0
        for key in plan["images"]:
            for name in ("Data", "Metadata", "FrameLookupTable"):
                a, b = f[key][name], out[key][name]
                require((a.shape, a.dtype, a.chunks, a.maxshape) == (b.shape, b.dtype, b.chunks, b.maxshape),
                        f"Definition changed at {key}/{name}")
                for i in range(a.shape[-1]):
                    require(a[..., i].tobytes() == b[..., i].tobytes(), f"Byte mismatch in {name} at {i+1}")
            n += f[key]["Data"].shape[-1]
        return dict(frames_verified=n, kept_sets=len(plan["images"]), excluded_annotations=plan["annotations"])


def save(source, destination, mode):
    src, dest = Path(source), Path(destination)
    require(mode in ("all", "no-wiener", "raw-only"), "Unknown copy mode")
    require(dest.suffix.lower() == ".emd", "A new .emd filename is required")
    if os.path.lexists(dest) or src.resolve() == dest.resolve():
        raise FileExistsError(dest)
    before = src.stat()
    with tempfile.TemporaryDirectory(dir=dest.parent) as tmp:
        stage = Path(tmp)/"staged.emd"
        if mode == "all":
            shutil.copyfile(src, stage)
        else:
            with h5py.File(src, "r") as f:
                write_selected(f, stage, inspect(f, mode))
        result = verify(src, stage, mode)
        after = src.stat()
        require((before.st_size, before.st_mtime_ns, before.st_ino) ==
                (after.st_size, after.st_mtime_ns, after.st_ino), "Input changed")
        # Same volume, no overwrite, including a destination created during verification.
        os.link(stage, dest)
        return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--mode", choices=("all", "no-wiener", "raw-only"), required=True)
    parser.add_argument("--check", action="store_true", help="Only check an existing copy, including MATLAB output")
    args = parser.parse_args()
    func = verify if args.check else save
    print(json.dumps(func(args.source, args.destination, args.mode)))
