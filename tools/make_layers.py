"""Synthetic graph for selective-copy tests. All values are artificial."""
import json
from pathlib import Path

import h5py
import numpy as np

from emd_copy import thumbnail


def write_layers(path):
    with h5py.File(path, "x") as f:
        def write(key, **record):
            f.create_dataset(key, data=[json.dumps(record)], chunks=(1,), dtype=h5py.string_dtype("ascii"))
            return key

        def image(name, pixels):
            key = "/Data/Image/" + name
            group = f.create_group(key)
            y, x, n = pixels.shape
            group.create_dataset("Data", data=pixels, chunks=(y, x, 1), maxshape=(y, x, None))
            group.create_dataset("FrameLookupTable", data=np.arange(n, dtype="<u4"), chunks=(1,), maxshape=(None,))
            meta = np.zeros((1024, n), "u1")
            for k in range(n):
                doc = dict(BinaryResult=dict(PixelSize=dict(width="2e-10", height="3e-10"),
                                             PixelUnitX="m", PixelUnitY="m", Detector="Demo"),
                           Frame=str(k), Note="Тест Å")
                b = json.dumps(doc, ensure_ascii=False).encode("utf-8")
                meta[:len(b), k] = np.frombuffer(b, "u1")
            group.create_dataset("Metadata", data=meta, chunks=(1024, 1), maxshape=(1024, None))
            return key

        write("/Version", format="Velox", version="9")
        write("/Info", name="MicroScope Lab test")
        write("/Experiment", name="Synthetic")
        y, x = np.indices((32, 60))
        frames = np.stack([3*x + y + (i+1)*500 + 20000*((x-i*6-15)**2+(y-16)**2 < 36)
                           for i in range(3)], axis=-1).astype("<u2")
        raw = image("z-source", frames)
        summed = image("m-integration", np.cumsum(frames, axis=2, dtype="<u2"))
        filtered = image("a-filter", np.mean(frames, axis=2, keepdims=True, dtype="<f4"))
        preview = thumbnail(frames[:, :, -1])
        f.create_dataset("Thumbnail.jpg", data=preview, chunks=preview.shape)

        def mark(name):
            shape = write("/Data/Shape/"+name, kind="Point", x="15", y="6")
            return {"Annotation": write("/Presentation/Overlays/Annotation/"+name, dataPath=shape)}

        shared, local = mark("shared"), mark("local")

        def view(i, img, label, marks):
            return write("/Presentation/Displays/ImageDisplay/"+i, dataPath=img,
                         display=dict(id=i, label=label, overlays=marks))

        a = view("a", raw, "Demo%20HAADF", [shared])
        b = view("b", summed, "DCFI%28Demo%29", "")
        c = view("c", filtered, "Radial%20Wiener", [local, shared])
        html = write("/Presentation/Displays/HtmlDisplay/log", dataPath=write("/Data/Text/log", text="Demo"),
                     display=dict(id="Log", label="Log", overlays=""))

        def operation(kind, name, targets, **kw):
            outputs = [dict(outputIndex="0", operation=target, inputIndex="0") for target in targets]
            return write(f"/Operations/{kind}Operation/{name}", outputs=outputs or "", **kw)

        levels = operation("DisplayLevels", "s", [a])
        dc_levels = operation("DisplayLevels", "d", [b])
        write("/Data/WienerFilterSettings/spare", kind="Unlinked")
        settings = write("/Data/WienerFilterSettings/demo", kind="Test")
        filter_op = operation("ImageFiltering", "f", [], imageOutputPath=filtered,
                              filterType="RadialWiener", settingsPath=settings)
        integration = operation("Integration", "i", [filter_op, dc_levels], dataPath=summed)
        shift = operation("ShiftMeasurement", "m", [integration], dataPath="")
        stem = operation("StemInput", "s", [shift, levels], dataPath=raw, detector="Demo",
                         scanArea=["0", "0", "1", "1"])
        sf = write("/Features/STEMFeature/stem", stemInputOperations=[stem],
                   displayLevelsOperations=[levels], imageDisplays=[a])
        df = write("/Features/DcfiFeature/dc", shiftMeasurementOperation=shift, integrationOperation=integration,
                   displayLevelsOperation=dc_levels, imageDisplay=b)
        ff = write("/Features/ImageFilteringFeature/f", imageFilteringOperationRecord=filter_op, imageDisplay=c)

        def index(*paths):
            return [{path.split("/")[-2]: path} for path in paths]

        write("/Features/Features", features=index(ff, df, sf))
        write("/Operations/Operations", operations=index(filter_op, shift, integration, dc_levels, stem, levels))
        write("/Presentation/DisplayIndex", displays=index(html, a, b, c))
        tabs = [dict(index=str(i), stretchFactor="1", selectedTab="0", displayIds=[{"0": k}])
                for i, k in enumerate("abc")]
        write("/Application/Velox/DisplayLayout", rootNode=dict(tabs="", splitters=[dict(tabs=tabs, splitters="")]))


if __name__ == "__main__":
    write_layers(Path(__file__).resolve().parents[1] / "examples" / "layers.emd")
