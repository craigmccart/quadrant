"""Temporary comparison data for disposable Windows guests. See COMPARISONS.md."""
import argparse
import ctypes
from ctypes import wintypes
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import stat
import tempfile
import time
import uuid

MIB = 1 << 20
REMOVED = {
    "unchanged": set(),
    "duplicates": {"Copies/a.bin", "Copies/renamed.bin", "Copies/b.bin"},
    "large": {"Media/largest.bin"},
    "clean": {"old-a.tmp", "old-b.tmp"},
}


def layout(kind, unit=MIB):
    # Relative path, byte count and content key. Keys can repeat across names.
    if kind == "temp":
        return {
            "old-a.tmp": (8 * unit, "old-a"),
            "old-b.tmp": (8 * unit, "old-b"),
            "recent.tmp": (unit, "recent"),
            "recent-copy.tmp": (unit, "recent-copy"),
        }
    return {
        "Media/largest.bin": (101 * unit, "largest"),
        "Media/cutoff.bin": (100 * unit, "cutoff"),
        "Archive/below.bin": (99 * unit, "below"),
        "Keep/a.bin": (2 * unit, "a"),
        "Copies/a.bin": (2 * unit, "a"),
        "Copies/renamed.bin": (2 * unit, "a"),
        "Keep/b.bin": (unit, "b"),
        "Copies/b.bin": (unit, "b"),
        "Keep/lookalike.bin": (2 * unit, "a"),
        **{f"Small/{i:03}.bin": (unit // 128, f"small-{i}") for i in range(512)},
    }


def blocks(name, size, key):
    for offset in range(0, size, MIB):
        seed = f"quadrant-v1/{key}/{offset}".encode("ascii")
        data = hashlib.shake_256(seed).digest(min(MIB, size - offset))
        if name == "Keep/lookalike.bin" and offset + len(data) == size:
            data = data[:-1] + bytes([data[-1] ^ 1])
        yield data


def backdate(stream, creation):
    # Only on a new file we hold open. An old write time alone is a control.
    import msvcrt

    ticks = (int(time.time()) + 11644473600 - 7 * 86400) * 10_000_000
    old = wintypes.FILETIME(ticks & 0xFFFFFFFF, ticks >> 32)
    timestamp = ctypes.byref(old)
    set_time = ctypes.WinDLL("kernel32", use_last_error=True).SetFileTime
    set_time.argtypes = [wintypes.HANDLE] + [ctypes.POINTER(wintypes.FILETIME)] * 3
    set_time.restype = wintypes.BOOL
    handle = msvcrt.get_osfhandle(stream.fileno())
    if not set_time(handle, timestamp if creation else None, None, timestamp):
        raise ctypes.WinError(ctypes.get_last_error())


def write_new(root, entries):
    for folder in sorted({Path(name).parent for name in entries} - {Path(".")}):
        (root / folder).mkdir()
    for name, spec in entries.items():
        with (root / name).open("xb") as stream:
            stream.writelines(blocks(name, *spec))
            stream.flush()
            if name in REMOVED["clean"] or name == "recent-copy.tmp":
                backdate(stream, name in REMOVED["clean"])


def plain_directory(path):
    meta = path.lstat()
    if not stat.S_ISDIR(meta.st_mode) or meta.st_file_attributes & stat.FILE_ATTRIBUTE_REPARSE_POINT:
        raise ValueError("Expected an ordinary local folder")


def file_digest(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(MIB), b""):
            digest.update(chunk)
    return digest.digest()


def verify(root, entries, expected):
    # Recreate the reference from code. No manifest in the target to be cleaned.
    removed = REMOVED[expected]
    if not removed.issubset(entries):
        raise ValueError("The expected action does not match this dataset")
    plain_directory(root)
    errors = []
    reference = hashlib.sha256()
    present = 0
    folders = {Path(name).parent for name in entries} | {Path(".")}
    for folder in sorted(folders):
        current = root / folder
        try:
            plain_directory(current)
        except FileNotFoundError:
            if folder == Path(".") or any(
                    Path(name).parent == folder for name in entries.keys() - removed):
                errors.append(f"Missing folder {folder}")
            continue
        for child in current.iterdir():
            rel = child.relative_to(root)
            if rel not in folders and rel.as_posix() not in entries:
                errors.append(f"Unexpected entry in {folder}")
    for name, spec in sorted(entries.items()):
        digest = hashlib.sha256()
        for chunk in blocks(name, *spec):
            digest.update(chunk)
        reference.update(f"{name} {spec[0]} {digest.hexdigest()}\n".encode("ascii"))
        path = root / name
        try:
            meta = path.lstat()
        except FileNotFoundError:
            if name not in removed:
                errors.append(f"Missing {name}")
            continue
        if (not stat.S_ISREG(meta.st_mode) or meta.st_nlink != 1
                or meta.st_file_attributes & stat.FILE_ATTRIBUTE_REPARSE_POINT):
            raise ValueError(f"Unexpected file type or link at {name}")
        present += meta.st_size
        if name in removed:
            errors.append(f"Still present {name}")
        if meta.st_size != spec[0] or file_digest(path) != digest.digest():
            errors.append(f"Changed {name}")
        if name.endswith(".tmp"):
            cutoff = time.time() - 86400
            created = meta.st_birthtime if hasattr(meta, "st_birthtime") else meta.st_ctime
            if ((created < cutoff) != (name in REMOVED["clean"])
                    or (meta.st_mtime < cutoff) != (name != "recent.tmp")):
                errors.append(f"Unexpected age for {name}")
    return dict(referenceSha256=reference.hexdigest(), originalFiles=len(entries),
                originalBytes=sum(size for size, _ in entries.values()),
                remainingKnownBytes=present, expected=expected, errors=errors)


def self_test(temp):
    with tempfile.TemporaryDirectory(dir=temp, prefix="quadrant-scratch-") as scratch:
        for kind, action in [("files", "duplicates"), ("files", "large"), ("temp", "clean")]:
            root = Path(scratch) / action
            root.mkdir()
            entries = layout(kind, 4096)
            write_new(root, entries)
            result = verify(root, entries, "unchanged")
            if result["errors"] or result["originalBytes"] != (314 if kind == "files" else 18) * 4096:
                raise ValueError(result)
            for name in REMOVED[action]:
                (root / name).unlink()
            if verify(root, entries, action)["errors"] or not verify(root, entries, "unchanged")["errors"]:
                raise ValueError("Incorrect removal check")
            if kind == "files":
                (root / "Keep/lookalike.bin").write_bytes((root / "Keep/a.bin").read_bytes())
                if verify(root, entries, action)["errors"] != ["Changed Keep/lookalike.bin"]:
                    raise ValueError("Missed a one-byte difference")
    print("Scratch checks passed. No products were tested.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--prepare", choices=["files", "temp"])
    mode.add_argument("--check", metavar="TOKEN")
    mode.add_argument("--self-test", action="store_true")
    parser.add_argument("--expect", choices=REMOVED, default="unchanged")
    args = parser.parse_args()
    if os.name != "nt":
        parser.error("Use Windows with a local temporary folder")
    temp = Path(os.environ["TEMP"])
    if (not temp.is_absolute() or temp.drive.startswith("\\")
            or temp.resolve(strict=True) != (Path(os.environ["LOCALAPPDATA"]) / "Temp").resolve(strict=True)):
        parser.error("Use the default local user Temp folder")
    plain_directory(temp)
    if args.self_test:
        return self_test(temp)
    if args.prepare and args.expect != "unchanged":
        parser.error("--expect is only for --check")
    token = args.check if args.check is not None else f"{args.prepare}-{uuid.uuid4().hex}"
    if not re.fullmatch(r"(files|temp)-[0-9a-f]{32}", token):
        parser.error("Use the token from --prepare")
    root = temp / f"quadrant-{token}"
    entries = layout(token.split("-")[0])
    if args.prepare:
        if shutil.disk_usage(temp).free < 1024 * MIB:
            parser.error("At least 1 GiB free required")
        root.mkdir()
        write_new(root, entries)
    result = verify(root, entries, args.expect)
    samples = []
    for _ in range(3):
        time.sleep(1)
        samples.append(shutil.disk_usage(temp).free)
    result.update(folder=str(root), token=token, freeSamples=samples, medianFreeBytes=sorted(samples)[1])
    print(json.dumps(result, indent=2))
    return int(bool(result["errors"]))


if __name__ == "__main__":
    raise SystemExit(main())
