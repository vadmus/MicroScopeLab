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
        parent = record["parentPath"]
        if not int(key[-8:]):
            raise ValueError("Invalid processing ID")
        if not re.fullmatch(r"/Data/Image/[^/]+", parent) or parent not in f:
            raise ValueError("Missing parent")
        src = f[parent]
        if "MicroScopeLab" in src.attrs and parent not in result:
            raise ValueError("Invalid dependency order")
        if record["operation"] == "DCFI":
            check_dcfi(g, src, record)
            result[g.name] = record
            continue
        sigma = record["sigmaPx"]
        if not 0 < sigma <= 100 or record != dict(
                schema="MicroScopeLab/1", operation="GaussianBlur", parentPath=parent,
                sigmaPx=sigma, radiusPx=math.ceil(3*sigma), boundary="replicate", axes="XY"):
            raise ValueError("Invalid Gaussian processing record")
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


def check_dcfi(g, src, record):
    h, w, n = src["Data"].shape
    mode, step = record["mode"], record["maxStepPx"]
    if (n < 2 or mode not in ("mean", "sum") or not isinstance(step, int)
            or not 1 <= step < min(w, h)/2
            or set(g) != {"Data", "Metadata", "FrameLookupTable", "Registration"}
            or g["Registration"].shape != (n, 4) or g["Registration"].dtype.name != "float64"):
        raise ValueError("Invalid DCFI group")
    t = g["Registration"][:]
    xy = t[:, :2]
    if (not np.isfinite(t).all() or not np.array_equal(t[0], [0, 0, 1, 0])
            or np.any(np.abs(np.diff(xy, axis=0)) > step+1e-8)
            or np.any(np.abs(xy*20-np.round(xy*20)) > 1e-7)
            or (t[:, 2] < .1).any() or (t[:, 3] < 0).any() or (t[:, 2:] > 1+1e-6).any()):
        raise ValueError("Invalid DCFI trace")
    x, y = np.ceil(xy.max(axis=0)).astype(int)
    right, bottom = [w, h] + np.floor(xy.min(axis=0)).astype(int)
    if record != dict(schema="MicroScopeLab/1", operation="DCFI", parentPath=src.name,
                      method="running-correlation-dft-v1", mode=mode, frames=n, maxStepPx=step,
                      gridPx=.05, referenceFrame=1, interpolation="linear", cropX=x+1, cropY=y+1,
                      columns="appliedDxPx,appliedDyPx,score,secondPeakRatio"):
        raise ValueError("Invalid DCFI processing record")
    if (right <= x or bottom <= y or g["Data"].shape != (bottom-y, right-x, 1)
            or g["Data"].dtype.name != "float32" or g["Metadata"].dtype != src["Metadata"].dtype
            or not np.array_equal(g["Metadata"][:], src["Metadata"][:, :1])
            or g["FrameLookupTable"].dtype.name != "uint32"
            or not np.array_equal(g["FrameLookupTable"][:], [0])):
        raise ValueError("Invalid DCFI result or header")


def integrate(src, group, record):
    """Reconstruct intensities from stored corrections, independently of registration."""
    h, w, _ = group["Data"].shape
    output = np.zeros((h, w))
    for k, (dx, dy, _, _) in enumerate(group["Registration"][:]):
        a = src[:, :, k].astype(float)
        x = np.arange(w) + record["cropX"] - 1 - dx
        y = np.arange(h) + record["cropY"] - 1 - dy
        for xx in (np.floor(x).astype(int), np.floor(x).astype(int)+1):
            for yy in (np.floor(y).astype(int), np.floor(y).astype(int)+1):
                pixels = a[np.ix_(yy.clip(0, a.shape[0]-1), xx.clip(0, a.shape[1]-1))]
                output += pixels * (1-abs(x-xx)) * (1-abs(y-yy))[:, None]
    if record["mode"] == "mean":
        output /= record["frames"]
    return output.astype("<f4")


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
        if op["operation"] == "DCFI":
            expected = integrate(src, f[key], op)
            np.testing.assert_allclose(f[key]["Data"][:, :, 0], expected, rtol=2e-7, atol=1e-6,
                                       equal_nan=False, err_msg=key)
            count += 1
            continue
        for k in range(src.shape[2]):
            expected = gaussian(src[:, :, k], op["sigmaPx"])
            np.testing.assert_allclose(f[key]["Data"][:, :, k], expected, rtol=2e-7, atol=1e-6,
                                       equal_nan=False, err_msg=f"{key}, frame {k+1}")
            count += 1
    return count
