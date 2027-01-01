"""Regression tests using only generated data."""
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import h5py
import numpy as np

from processing import verify_layers

from emd_copy import inspect, save, verify
from make_layers import write_layers


class CopyTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name)
        self.src = self.folder/"исходник.emd"
        self.out = self.folder/"копия.emd"
        write_layers(self.src)

    def test_bundled_demo(self):
        with h5py.File(Path(__file__).resolve().parents[1]/"examples"/"layers.emd", "r") as a, \
                h5py.File(self.src, "r") as b:
            self.assertEqual(inspect(a), inspect(b))
            self.assertEqual(inspect(a, "raw-only")["images"], ["/Data/Image/z-source"])

    def test_preserve_frames_and_shared_overlay(self):
        before = self.src.read_bytes()
        for mode, n in [("no-wiener", 2), ("raw-only", 1)]:
            out = self.folder/(mode + ".emd")
            self.assertEqual(save(self.src, out, mode), dict(frames_verified=n*3, kept_sets=n,
                                                            excluded_annotations=1))
            self.assertEqual(before, self.src.read_bytes())
            with h5py.File(out) as f:
                self.assertEqual(list(f["Data/Shape"]), ["shared"])
                self.assertEqual(list(f["Presentation/Overlays/Annotation"]), ["shared"])
                self.assertEqual(list(f["Data/WienerFilterSettings"]), ["spare"])
                self.assertNotIn("/Operations/ImageFilteringOperation", f)
                self.assertEqual("/Features/DcfiFeature" in f, n == 2)
                self.assertEqual(len(f["Data/Image"]), n)
                self.assertIn("z-source", f["Data/Image"])

    def test_repeat_selection_and_exact_copy(self):
        save(self.src, self.out, "no-wiener")
        raw = self.folder/"raw.emd"
        save(self.out, raw, "raw-only")
        copy = self.folder/"all.emd"
        save(raw, copy, "all")
        self.assertEqual(raw.read_bytes(), copy.read_bytes())
        for mode in ("no-wiener", "raw-only"):
            with self.assertRaises(ValueError):
                save(raw, self.folder/"cannot.emd", mode)
        self.assertFalse((self.folder/"cannot.emd").exists())

    def add_dcfi(self, mode):
        with h5py.File(self.src, "r+") as f:
            src = f["/Data/Image/z-source"]
            g = f.create_group("/Data/Image/msl-00000001")
            g.attrs["MicroScopeLab"] = json.dumps(dict(
                schema="MicroScopeLab/1", operation="DCFI", parentPath=src.name,
                method="running-correlation-dft-v1", mode=mode, frames=3, maxStepPx=8,
                gridPx=.05, referenceFrame=1, interpolation="linear", cropX=1, cropY=1,
                columns="appliedDxPx,appliedDyPx,score,secondPeakRatio"))
            g["Registration"] = np.array([[0, 0, 1, 0], [-6, 0, .9, .4], [-12, 0, .88, .3]])
            g["Metadata"] = src["Metadata"][:, :1]
            g["FrameLookupTable"] = np.zeros(1, dtype="<u4")
            result = sum(src["Data"][:, 6*i:6*i+48, i].astype(float) for i in range(3))
            g["Data"] = (result/(3 if mode == "mean" else 1)).astype("<f4")[:, :, None]
            return g.name

    def test_dcfi_selection(self):
        key = self.add_dcfi("mean")
        summary = save(self.src, self.out, "no-wiener")
        self.assertEqual(summary["frames_verified"], 7)
        with h5py.File(self.out) as f:
            self.assertEqual(verify_layers(f), 1)
        raw = self.folder/"raw.emd"
        save(self.out, raw, "raw-only")
        with h5py.File(raw) as f:
            self.assertNotIn(key, f)
            self.assertEqual(verify_layers(f), 0)

    def test_dcfi_detect_corruption(self):
        key = self.add_dcfi("sum")
        with h5py.File(self.src, "r+") as f:
            self.assertEqual(verify_layers(f), 1)
            g = f[key]
            g["Registration"][1, 0] = -6.25
            with self.assertRaises(AssertionError):
                verify_layers(f)
            g["Registration"][1, 0] = -9
            with self.assertRaises(ValueError):
                inspect(f)

    def test_dcfi_verify_registration_bytes(self):
        key = self.add_dcfi("mean")
        save(self.src, self.out, "no-wiener")
        with h5py.File(self.out, "r+") as f:
            f[key]["Registration"][2, 3] = .7
        with self.assertRaises(ValueError):
            verify(self.src, self.out, "no-wiener")

    def test_never_overwrite(self):
        before = self.src.read_bytes()
        self.out.write_bytes(b"keep me")
        for mode in ("all", "raw-only", "no-wiener"):
            for dest in (self.src, self.out):
                with self.assertRaises(FileExistsError):
                    save(self.src, dest, mode)
        self.assertEqual(self.src.read_bytes(), before)
        self.assertEqual(self.out.read_bytes(), b"keep me")

    def test_late_conflict(self):
        def create_conflict(*args):
            self.out.write_bytes(b"keep me")
            return verify(*args)
        with patch("emd_copy.verify", create_conflict), self.assertRaises(FileExistsError):
            save(self.src, self.out, "raw-only")
        self.assertEqual(self.out.read_bytes(), b"keep me")
        self.assertEqual(set(self.folder.iterdir()), {self.src, self.out})

    def test_unknown_graph(self):
        with h5py.File(self.src, "r+") as f:
            obj = f["Operations/ImageFilteringOperation/f"]
            info = json.loads(obj[0])
            info["filterType"] = "Other"
            obj[0] = json.dumps(info)
        before = self.src.read_bytes()
        with self.assertRaises(ValueError):
            save(self.src, self.out, "raw-only")
        self.assertFalse(self.out.exists())
        save(self.src, self.out, "all")
        self.assertEqual(before, self.out.read_bytes())

    def test_aliased_acquisition(self):
        with h5py.File(self.src, "r+") as f:
            f["Data/Image/alias"] = f["Data/Image/z-source"]
        with self.assertRaises(ValueError):
            save(self.src, self.out, "raw-only")
        self.assertFalse(self.out.exists())

    def test_orphan_reference(self):
        with h5py.File(self.src, "r+") as f:
            f["Experiment"][0] = '{"used":"/Data/Image/a-filter"}'
        with self.assertRaises(ValueError):
            save(self.src, self.out, "raw-only")
        self.assertFalse(self.out.exists())

    def test_detect_single_bit_changes_in_copy(self):
        for name in ("Data", "Metadata", "FrameLookupTable"):
            out = self.folder/(name + ".emd")
            save(self.src, out, "raw-only")
            with h5py.File(out, "r+") as f:
                d = f["Data/Image/z-source"][name]
                pos = (-1,)*d.ndim
                d[pos] = int(d[pos]) ^ 1
            with self.assertRaises(ValueError):
                verify(self.src, out, "raw-only")

    def test_interrupted_write(self):
        with patch("emd_copy.verify", side_effect=OSError("interrupted")), self.assertRaises(OSError):
            save(self.src, self.out, "raw-only")
        self.assertEqual(list(self.folder.iterdir()), [self.src])

    def add_blur(self, parent, i):
        from processing import gaussian
        with h5py.File(self.src, "r+") as f:
            src = f[parent]
            g = f.create_group(f"/Data/Image/msl-{i:08d}")
            for key in ("Metadata", "FrameLookupTable"):
                f.copy(src[key], g, key)
            pixels = g.create_dataset("Data", shape=src["Data"].shape, dtype="<f4")
            for k in range(pixels.shape[2]):
                pixels[:, :, k] = gaussian(src["Data"][:, :, k], 1.25)
            g.attrs["MicroScopeLab"] = json.dumps(dict(
                schema="MicroScopeLab/1", operation="GaussianBlur", parentPath=src.name,
                sigmaPx=1.25, radiusPx=4, boundary="replicate", axes="XY"))
            return g.name

    def test_gaussian_chain(self):
        from processing import verify_layers
        from reference import catalog
        a = self.add_blur("/Data/Image/z-source", 1)
        self.add_blur("/Data/Image/a-filter", 2)
        b = self.add_blur(a, 3)
        with h5py.File(self.src) as f:
            self.assertEqual(verify_layers(f), 7)
            self.assertEqual(catalog(f)[-1]["operation"], "GaussianBlur")
        save(self.src, self.out, "no-wiener")
        with h5py.File(self.out) as f:
            self.assertEqual(inspect(f)["images"][-2:], [a, b])
            self.assertEqual(verify_layers(f), 6)
        raw = self.folder/"stem.emd"
        save(self.out, raw, "raw-only")
        with h5py.File(raw) as f:
            self.assertEqual(inspect(f)["images"], ["/Data/Image/z-source"])

    def test_broken_processing_link(self):
        a = self.add_blur("/Data/Image/z-source", 1)
        with h5py.File(self.src, "r+") as f:
            op = json.loads(f[a].attrs["MicroScopeLab"])
            op["parentPath"] = a
            f[a].attrs["MicroScopeLab"] = json.dumps(op)
        with self.assertRaises(ValueError):
            save(self.src, self.out, "raw-only")
        self.assertFalse(self.out.exists())

    def test_processed_pixel_mismatch(self):
        from processing import verify_layers
        a = self.add_blur("/Data/Image/z-source", 1)
        with h5py.File(self.src, "r+") as f:
            f[a]["Data"][0, 0, 1] += 1
            with self.assertRaises(AssertionError):
                verify_layers(f)
