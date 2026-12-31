"""Run with python -m unittest discover -s tools from the project root."""
import json
import tempfile
import unittest
from pathlib import Path

import h5py
import numpy as np
from PIL import Image
from reference import catalog, check_export, export_checked, frame_record, read_frame


class ReferenceTests(unittest.TestCase):
    def setUp(self):
        folder = Path(__file__).resolve().parents[1] / 'examples'
        self.f = h5py.File(folder / "synthetic.emd", 'r')
        self.addCleanup(self.f.close)
        self.ref = json.loads((folder / "synthetic.json").read_text())["datasets"]
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.work = Path(temp.name)

    def test_fixture(self):
        items = catalog(self.f)
        self.assertEqual(items[0]["label"], "Demo HAADF")
        for d in items:
            group = self.f[d["path"]]
            d["frames"] = [frame_record(group, i) for i in range(d["count"])]
        self.assertEqual(items, self.ref)
        a = read_frame(self.f[items[0]['path']], 2, matlab=True)
        self.assertEqual(a.shape, (96, 160))
        np.testing.assert_array_equal(a[:2, :3], [[3000, 3001, 3002], [3003, 3004, 3005]])

    def test_reader_and_verifier(self):
        for idx, d in enumerate(self.ref):
            g = self.f[d['path']]
            for big in (False, True):
                folder = self.work / f"set{idx}-{big}"
                export_checked(g, d, folder, big, True)
                m = dict(count=d['count'], dataset=d['path'],
                         frames=[dict(index=f["index"], working=f["calibration"]) for f in d["frames"]])
                formats = ["bigtiff" if big else "tiff", "raw"]
                if d["type"] == "uint16":
                    formats.append('png')
                    for i in range(d["count"]):
                        Image.fromarray(read_frame(g, i)).save(folder / f"frame_{i+1:06}.png")
                for fmt in formats:
                    m['format'] = fmt
                    (folder / "manifest.json").write_text(json.dumps(m))
                    check_export(self.f, folder)
                # A changed pixel must be detected.
                m['format'] = "raw"
                (folder / "manifest.json").write_text(json.dumps(m))
                with (folder / "frames.raw").open("r+b") as fh:
                    fh.write(b'\xff\xff\xff\xff')
                with self.assertRaises(AssertionError):
                    check_export(self.f, folder)


if __name__ == '__main__':
    unittest.main()
