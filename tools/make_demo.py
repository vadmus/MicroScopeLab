"""Build a tiny Velox-like HDF5 fixture. No microscope data is used."""
import json
from pathlib import Path

import h5py
import numpy as np


def write_fixture(path):
    with h5py.File(path, "x") as f:
        def record(key, obj):
            f.create_dataset(key, data=[json.dumps(obj)], dtype=h5py.string_dtype("utf-8"))

        record("Version", {"format": "Velox", "version": "9"})
        y, x = np.indices((96, 160))
        frames = np.stack([1000*(i+1) + 3*y + x + 20000*((x-38-22*i)**2 + (y-40)**2 < 225)
                           for i in range(4)], axis=-1).astype("<u2")
        filt = (frames[:, :, :1].astype("<f4")/8 - 150.25).astype("<f4")
        for name, data, op, label in [
            ("z-source", frames, "StemInputOperation", "Demo%20HAADF"),
            ("a-derived", filt, "ImageFilteringOperation", "Preview%28Demo%29")]:
            path = "/Data/Image/" + name
            group = f.create_group(path)
            n = data.shape[-1]
            group.create_dataset("Data", data=data, chunks=(96, 160, 1))
            group.create_dataset("FrameLookupTable", data=np.arange(n, dtype="<u4"))
            meta = np.zeros((2048, n), dtype=np.uint8)
            for k in range(n):
                doc = {"BinaryResult": {"PixelSize": {"width": str((k+1)*1e-10), "height": "2e-10"},
                                        "PixelUnitX": "m", "PixelUnitY": "m", "Detector": "DEMO"},
                       "Scan": {"DwellTime": "1e-6", "FrameTime": "0.02"},
                       "Optics": {"AccelerationVoltage": "200000"},
                       "CustomProperties": {"Test.key": "Модель Å"}}
                buf = json.dumps(doc, ensure_ascii=False).encode("utf-8")
                meta[:len(buf), k] = np.frombuffer(buf, dtype="u1")
            group.create_dataset("Metadata", data=meta, chunks=(2048, 1))
            record(f"Operations/{op}/info",
                   {"dataPath" if n > 1 else "imageOutputPath": path})
            record("Presentation/Displays/ImageDisplay/" + name,
                   {"dataPath": path, "display": {"label": label}})


if __name__ == "__main__":
    write_fixture(Path(__file__).resolve().parents[1] / "examples" / "synthetic.emd")
