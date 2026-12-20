"""Offline Mach-O fixtures + production build/timeout wiring. Not a device test."""
from pathlib import Path
import plistlib
import struct
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'ReleaseTools'))
from verify_native_compatibility import (CompatibilityError, archive_members, check_app, check_archive, macho, version)


def object_file(minimum=16, platform=2, symbols=(), legacy=False, filetype=1):
    build = (struct.pack('<IIII', 0x25, 16, minimum << 16, 0) if legacy else
             struct.pack('<IIIIII', 0x32, 24, platform, minimum << 16, 0, 0))
    strings = b'\0'; entries = b''
    for name, typ, desc in symbols:
        offset = len(strings); strings += name.encode() + b'\0'
        entries += struct.pack('<IBBHQ', offset, typ, 1 if typ == 0xf else 0, desc,
                               0x1000 if typ == 0xf else 0)
    commands_size = len(build) + 24
    symoff = 32 + commands_size
    symtab = struct.pack('<IIIIII', 2, 24, symoff, len(symbols), symoff + len(entries), len(strings))
    return (struct.pack('<8I', 0xfeedfacf, 0x100000c, 0, filetype, 2, commands_size, 0, 0)
            + build + symtab + entries + strings)


def archive(*objects):
    result = b'!<arch>\n'
    for index, body in enumerate(objects):
        name = f'object{index}.o/'
        result += f'{name:<16}{0:<12}{0:<6}{0:<6}{0o100644:<8}{len(body):<10}`\n'.encode()
        result += body + (b'\n' if len(body) % 2 else b'')
    return result


class NativeCompatibilityTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(); self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name); self.path = self.root / 'lib.a'

    def check(self, *objects, platform=2, require_abi=False):
        self.path.write_bytes(archive(*objects))
        return check_archive(self.path, platform=platform, require_abi=require_abi)

    def test_ios16_and_older_objects_are_accepted(self):
        result = self.check(object_file(), object_file(10, legacy=True))
        self.assertEqual(result['objects'], 2)
        self.assertEqual(result['deployment_versions'], {'16.0.0': 1, '10.0.0': 1})

    def test_one_ios18_member_rejects_a_mixed_archive(self):
        with self.assertRaisesRegex(CompatibilityError, '1 incompatible objects'):
            self.check(object_file(), object_file(18))

    def test_simulator_must_not_be_mistaken_for_device(self):
        self.check(object_file(platform=7), platform=7)
        with self.assertRaisesRegex(CompatibilityError, 'incompatible objects'):
            self.check(object_file(platform=7), platform=2)

    def test_malformed_archive_and_macho_fail_closed(self):
        for data in [b'', b'!<arch>\nbroken', archive(b'not Mach-O'), archive(object_file()[:35])]:
            self.path.write_bytes(data)
            with self.assertRaises(CompatibilityError): check_archive(self.path, require_abi=False)

    def test_bsd_extended_names_are_parsed(self):
        name = b'long_rust_object_name.rcgu.o\0'
        body = name + object_file()
        header = f'{"#1/" + str(len(name)):<16}{0:<12}{0:<6}{0:<6}{0o100644:<8}{len(body):<10}`\n'.encode()
        raw = b'!<arch>\n' + header + body + (b'\n' if len(body) % 2 else b'')
        members = list(archive_members(raw))
        self.assertEqual(members[0][0], 'long_rust_object_name.rcgu.o')
        self.assertEqual(macho(members[0][1])[0], (2, (16, 0, 0)))

    def app(self, minimum=16, private_weak=True, plist_min='16.0'):
        target = self.root / 'NovaX.app'; target.mkdir(exist_ok=True)
        (target / 'Info.plist').write_bytes(plistlib.dumps({
            'CFBundleExecutable': 'NovaX', 'MinimumOSVersion': plist_min}))
        symbol = ('_IOSurfacePrefetchPages', 1, 0x40 if private_weak else 0)
        (target / 'NovaX').write_bytes(object_file(minimum, symbols=(symbol,), filetype=2))
        return target

    def test_final_ipa_cannot_hide_newer_binary_behind_plist_min16(self):
        with self.assertRaisesRegex(CompatibilityError, 'executable requires newer'):
            check_app(self.app(minimum=18))
        with self.assertRaisesRegex(CompatibilityError, 'Info.plist requires newer'):
            check_app(self.app(plist_min='18.0'))

    def test_private_api_must_be_optional_even_when_the_app_target_is16(self):
        self.assertTrue(check_app(self.app())['private_prefetch_weak'])
        with self.assertRaisesRegex(CompatibilityError, 'must be weak-imported'):
            check_app(self.app(private_weak=False))

    def test_version_comparison_is_numeric(self):
        self.assertLess(version('9.3'), version('16.0'))
        self.assertGreater(version('16.1'), version('16.0'))
        for text in ['', 'bad', '16.-1', '16.0.0.1']:
            with self.assertRaises(CompatibilityError): version(text)


class BuildWiringTests(unittest.TestCase):
    def test_ci_and_xcode_keep_generic_native_target_guard(self):
        flow = (ROOT / '.github/workflows/build.yml').read_text(encoding='utf-8')
        self.assertNotIn('build_airlift_compat.sh', flow)
        self.assertNotIn('AirliftFFI', flow)
        self.assertLess(flow.index('--app "$APP_NAME" --max-ios 16.0'), flow.index('- name: Package IPA'))
        project = (ROOT / 'ThreeOneOSFive.xcodeproj/project.pbxproj').read_text(encoding='utf-8')
        self.assertNotIn('AirliftFFI', project)
        self.assertNotIn('Verify Native iOS Compatibility', project)

    def test_private_symbol_is_guarded_before_native_work_starts(self):
        source = (ROOT / 'ThreeOneOSFive/kexploit/kexploit_opa334.m').read_text(encoding='utf-8')
        self.assertIn('IOSurfacePrefetchPages(IOSurfaceRef surface) __attribute__((weak_import))', source)
        entry = source.split('int kexploit_opa334(void) {')[1]
        self.assertLess(entry.index('IOSurfacePrefetchPages == NULL'), entry.index('g_inExploitPhase = 1'))
        self.assertIn('return -ENOSYS', entry.split('g_inExploitPhase = 1')[0])


if __name__ == '__main__': unittest.main()
