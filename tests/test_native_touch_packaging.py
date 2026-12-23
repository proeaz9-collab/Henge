#!/usr/bin/env python3
"""The guest helpers claim no entitlements: the touch companion publishes
Henge's emulated USB touchscreen, so no signing variable or provisioning
profile is needed, and any entitlement appearing in the signed bundle fails
packaging. The source must not import CoreHID or publish a virtual device."""
import importlib.util
from pathlib import Path
import re
import unittest
import tempfile
import tarfile
from types import SimpleNamespace
from unittest.mock import patch
import sys
sys.dont_write_bytecode = True

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('packaging', ROOT / 'tools/package_native_touch.py')
packaging = importlib.util.module_from_spec(spec)
spec.loader.exec_module(packaging)


class PackagingTests(unittest.TestCase):
    def test_signed_sharing_app_contains_guest_gl(self):
        # The Mac build performs the actual signing. Check what goes into its bundle.
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            binary = folder / "sample"
            binary.write_bytes(b"fixture")
            output = folder / "guest.tar.gz"
            args = SimpleNamespace(binary=binary, sharing_binary=binary, gl_binary=binary,
                                   bundle_id="dev.henge.test", output=output)
            with patch.object(packaging, "sign"):
                packaging.package(args)
            with tarfile.open(output) as archive:
                base = "Henge Sharing Agent.app/Contents/Resources/OpenGL/"
                for name in ("henge-gl", "OpenGL.command", "Blender OpenGL.command",
                             "Blender Software OpenGL.command", "example.frag", "henge-graphics"):
                    entry = archive.getmember(base + name)
                    self.assertGreater(entry.size, 0)
                    if name == "henge-gl" or name.endswith(".command"):
                        self.assertTrue(entry.mode & 0o111)

    def test_no_provisioning_surface(self):
        # The entitlement machinery is gone: no profile variables, no
        # entitlement constants, nothing to sign with but the default.
        self.assertFalse(hasattr(packaging, 'profile_entitlements'))
        self.assertFalse(hasattr(packaging, 'HID'))
        source = (ROOT / 'tools/package_native_touch.py').read_text(encoding='utf-8')
        for gone in ('HENGE_TOUCH_PROFILE', 'HENGE_TOUCH_IDENTITY', 'HENGE_TOUCH_DEVELOPMENT',
                     'hid.virtual.device', 'profile_entitlements'):
            self.assertNotIn(gone, source)

    def test_no_corehid_in_companion_sources(self):
        sources = [ROOT / 'tools/henge-touch-agent.swift'] + sorted((ROOT / 'tools/native-touch').glob('*.swift'))
        self.assertTrue(sources)
        for path in sources:
            text = path.read_text(encoding='utf-8')
            self.assertNotIn('CoreHID', text, path)
            self.assertNotIn('HIDVirtualDevice', text, path)

    def test_signing_claims_no_entitlements(self):
        # sign() verifies the claimed entitlements are empty; the check is
        # against the empty dictionary it signs with.
        source = (ROOT / 'tools/package_native_touch.py').read_text(encoding='utf-8')
        self.assertRegex(source, r'plistlib\.dumps\(\{\}\)')
        self.assertRegex(source, r'claimed != \{\}')


if __name__ == '__main__':
    unittest.main()
