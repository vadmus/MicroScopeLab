"""Read and independently check the MicroScope Lab v1 image extension."""
import json
import math
import re

import numpy as np


def records(f):
    """Return valid MSL groups in dependency order. Never infer from a label."""
    groups = f["/Data/Image"]
    result = {}
    for key in sorted(groups):
        g = groups[key]
        if not re.fullmatch(r"msl-[0-9]{8}", key) or "MicroScopeLab" not in g.attrs:
            continue
        raw = g.attrs["MicroScopeLab"]
        if isinstance(raw, np.ndarray):
            raw = raw.item()
        record = json.loads(raw)
        sigma, parent = record["sigmaPx"], record["parentPath"]
        if not 0 < sigma <= 100 or not int(key[-8:]) or record != dict(
                schema="MicroScopeLab/1", operation="GaussianBlur", parentPath=parent,
                sigmaPx=sigma, radiusPx=math.ceil(3*sigma), boundary="replicate", axes="XY"):
            raise ValueError("Invalid Gaussian processing record")
        if not re.fullmatch(r"/Data/Image/[^/]+", parent) or parent not in f:
            raise ValueError("Missing parent")
        src = f[parent]
        if "MicroScopeLab" in src.attrs and parent not in result:
            raise ValueError("Invalid dependency order")
        if (set(g) != {"Data", "Metadata", "FrameLookupTable"} or g["Data"].dtype.name != "float32"
                or g["Data"].shape != src["Data"].shape):
            raise ValueError("Invalid processed image")
        for name in ("FrameLookupTable", "Metadata"):
            a, b = g[name], src[name]
            if (a.shape, a.dtype) != (b.shape, b.dtype):
                raise ValueError("Header shape or type mismatch")
            for i in range(a.shape[-1]):
                if a[..., i].tobytes() != b[..., i].tobytes():
                    raise ValueError("Frame order or metadata changed")
        result[g.name] = record
    return result


def gaussian(image, sigma):
    radius = math.ceil(3*sigma)
    kernel = np.exp(-.5*(np.arange(-radius, radius+1)/sigma)**2)
    kernel /= kernel.sum()
    a = image.astype(np.float64)
    for axis in (1, 0):
        a = np.apply_along_axis(
            lambda v: np.convolve(np.pad(v, radius, mode="edge"), kernel, "valid"), axis, a)
    return a.astype("<f4")


def verify_layers(f):
    count = 0
    for key, op in records(f).items():
        src = f[op["parentPath"]]["Data"]
        for k in range(src.shape[2]):
            expected = gaussian(src[:, :, k], op["sigmaPx"])
            np.testing.assert_allclose(f[key]["Data"][:, :, k], expected, rtol=2e-7, atol=1e-6,
                                       equal_nan=False, err_msg=f"{key}, frame {k+1}")
            count += 1
    return count
