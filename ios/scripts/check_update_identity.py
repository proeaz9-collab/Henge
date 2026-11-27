"""Verify the bundle identity and version against an earlier Henge archive."""

import argparse
import plistlib
import re
from pathlib import Path
from zipfile import BadZipFile, ZipFile


JIT_HELPER = "PlugIns/HengeJITHelper.appex/Info.plist"


def identifier(info):
    if not isinstance(info, dict):
        raise ValueError("Invalid app Info.plist")
    value = info.get("CFBundleIdentifier")
    if not isinstance(value, str) or not value:
        raise ValueError("Missing CFBundleIdentifier")
    return value


def version(info):
    parts = []
    for key in ("CFBundleShortVersionString", "CFBundleVersion"):
        value = info.get(key)
        if not isinstance(value, str) or not re.fullmatch(r"[0-9]+(?:\.[0-9]+){0,2}", value):
            raise ValueError(f"Invalid {key}: {value!r}")
        numbers = tuple(int(component) for component in value.split("."))
        parts.append(numbers + (0,) * (3 - len(numbers)))
    return tuple(parts)


def check_update(app, previous):
    with (app / "Info.plist").open("rb") as file:
        new = plistlib.load(file)
    with (app / JIT_HELPER).open("rb") as file:
        new_helper = plistlib.load(file)
    bundle_id = identifier(new)
    if identifier(new_helper) != bundle_id + ".JITHelper":
        raise ValueError("The JIT helper identifier must match the built app")

    with ZipFile(previous) as archive:
        names = archive.namelist()
        entries = [
            name for name in names if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", name)
        ]
        if len(entries) != 1:
            raise ValueError("The previous archive must contain exactly one app")
        old = plistlib.loads(archive.read(entries[0]))
        old_id = identifier(old)
        if old_id != bundle_id:
            raise ValueError(f"Bundle identifier changed from {old_id} to {bundle_id}")
        old_helper_path = entries[0].rsplit("/", 1)[0] + "/" + JIT_HELPER
        if old_helper_path in names:
            old_helper = plistlib.loads(archive.read(old_helper_path))
            if identifier(old_helper) != identifier(new_helper):
                raise ValueError("The JIT helper identifier changed")

    if version(new) <= version(old):
        raise ValueError("The built app must have a newer version or build number than the previous archive")
    print(f"Update identity verified for {bundle_id} ({old['CFBundleShortVersionString']} → "
          f"{new['CFBundleShortVersionString']}, build {old['CFBundleVersion']} → {new['CFBundleVersion']})")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path, help="built Henge.app")
    parser.add_argument("previous", type=Path, help="previous Henge .ipa or .tipa")
    args = parser.parse_args()
    try:
        check_update(args.app, args.previous)
    except (OSError, ValueError, BadZipFile, plistlib.InvalidFileException) as error:
        parser.exit(1, f"Cannot package this update: {error}\n")
