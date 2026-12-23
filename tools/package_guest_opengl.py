#!/usr/bin/env python3
"""Build the offline arm64 guest ZIP from a compiled henge-gl and pinned conda-forge packages.
Run with Python 3.12+ and zstandard. The iOS target itself needs neither dependency.
"""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import tarfile
import tempfile
import urllib.request
import zipfile

import zstandard

GUEST = Path(__file__).resolve().parent / "guest"
LIBS = ("libOSMesa.8.dylib", "libLLVM.20.1.dylib", "libSPIRV-Tools.dylib",
        "libc++.1.dylib", "libxml2.2.dylib", "liblzma.5.dylib", "libiconv.2.dylib",
        "libzstd.1.dylib", "libz.1.dylib")


def get(url, digest, cache):
    path = cache / url.split("/")[-1]
    if not path.exists():
        with urllib.request.urlopen(url, timeout=120) as response, path.open("wb") as dst:
            shutil.copyfileobj(response, dst)
    with path.open("rb") as handle:
        if hashlib.file_digest(handle, "sha256").hexdigest() != digest:
            raise ValueError(f"Checksum mismatch for {path}")
    return path


def unpack(pkg, stage, root):
    with zipfile.ZipFile(pkg) as archive:
        for entry in archive.namelist():
            if not entry.endswith(".tar.zst"):
                continue
            with archive.open(entry) as data, zstandard.ZstdDecompressor().stream_reader(data) as stream:
                with tarfile.open(mode="r|", fileobj=stream) as content:
                    for item in content:
                        if item.name.startswith("lib/") and item.name.endswith(".dylib"):
                            content.extract(item, stage, filter="data")
                        elif item.isfile() and item.name.startswith("info/licenses/"):
                            content.extract(item, root / "licenses" / pkg.stem, filter="data")
                        elif item.isfile() and pkg.name.startswith("libiconv-") and item.name.startswith("info/recipe/"):
                            content.extract(item, root / "sources/libiconv", filter="data")
                        elif item.isfile() and pkg.name.startswith("mesalib-") and item.name.startswith("include/"):
                            content.extract(item, root, filter="data")


def arm64(path):
    with path.open("rb") as f:
        if f.read(8) != bytes.fromhex("cffaedfe0c000001"):
            raise ValueError(f"{path} is not an arm64 Mach-O")


def package(executable, cache, output):
    arm64(executable)
    cache.mkdir(parents=True, exist_ok=True)
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as temp:
        stage = Path(temp) / "stage"
        root = Path(temp) / "Henge OpenGL"
        (root / "lib").mkdir(parents=True)
        pins = GUEST / "opengl-packages.json"
        for name, digest in json.loads(pins.read_text()).items():
            pkg = get("https://conda.anaconda.org/conda-forge/osx-arm64/" + name, digest, cache)
            unpack(pkg, stage, root)
        for name in LIBS:
            path = stage / "lib" / name
            arm64(path)
            shutil.copyfile(path, root / "lib" / name)
        # GLFW and other clients may request the unversioned install name.
        shutil.copyfile(root / "lib/libOSMesa.8.dylib", root / "lib/libOSMesa.dylib")
        with (root / "runtime.sha256").open("w") as manifest:
            for lib in sorted((root / "lib").glob("*.dylib")):
                with lib.open("rb") as binary:
                    digest = hashlib.file_digest(binary, "sha256").hexdigest()
                manifest.write(f"{digest}  lib/{lib.name}\n")
        # Include the LGPL library's source, packaging patches and build scripts.
        iconv = get("https://ftp.gnu.org/gnu/libiconv/libiconv-1.18.tar.gz",
                    "3b08f5f4f9b4eb82f151a7040bfd6fe6c6fb922efe4b1659c66ea933276965e8", cache)
        shutil.copyfile(iconv, root / "sources/libiconv" / iconv.name)
        mesa = get("https://archive.mesa3d.org/mesa-25.0.5.tar.xz",
                   "c0d245dea0aa4b49f74b3d474b16542e4a8799791cd33d676c69f650ad4378d0", cache)
        with tarfile.open(mesa) as content:
            for item in content:
                if item.isfile() and item.name.startswith("mesa-25.0.5/licenses/"):
                    content.extract(item, root / "licenses", filter="data")
        shutil.copyfile(executable, root / "henge-gl")
        for name in ("OpenGL.command", "Blender OpenGL.command", "Blender Software OpenGL.command",
                     "Install Mesa.command", "henge-graphics", "henge-gl.c",
                     "example.frag", "example.c", "OPENGL.txt", pins.name, "vulkan-check.c"):
            shutil.copyfile(GUEST / name, root / name)
        shutil.copyfile(GUEST.parents[1] / "LICENSE", root / "LICENSE")
        shutil.copyfile(__file__, root / "sources" / Path(__file__).name)
        with zipfile.ZipFile(output, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zipped:
            for file in sorted(root.rglob("*")):
                if file.is_file():
                    file.chmod(0o755 if file.suffix in (".command", ".dylib") or
                               file.name in ("henge-gl", "henge-graphics") else 0o644)
                    zipped.write(file, file.relative_to(root.parent))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--binary", type=Path, required=True)
    parser.add_argument("--cache", type=Path, default=Path("build/opengl-cache"))
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    package(args.binary, args.cache, args.output)
