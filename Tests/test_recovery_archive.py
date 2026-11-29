"""Real encrypted backup export/import and transaction bytes on macOS CI."""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class RecoveryArchiveChecks(unittest.TestCase):
    @unittest.skipUnless(sys.platform == 'darwin' and shutil.which('swiftc'),
                         'requires macOS CryptoKit/CommonCrypto/filesystem')
    def test_actual_backup_roundtrip_wrong_password_and_no_overwrite(self):
        library = (ROOT/'ThreeOneOSFive/helpers/PatchProjectLibrary.swift').read_text(encoding='utf-8')
        methods = library[library.index('    private struct RecoveryPayload:'):
                          library.index('    static func load(')]
        boundaries = (ROOT/'Tests/DirectTransactionBoundaries.swift').read_text(encoding='utf-8')
        boundaries = boundaries[:boundaries.index('enum PatchProjectLibrary {')] + 'func sandbox_extension_release_handle(_ handle: Int64) {}\n'
        actual = '''import Foundation
import CryptoKit
import CommonCrypto
import Security
enum RecoveryFixture { static var root = URL(fileURLWithPath: "/unused") }
enum PatchProjectLibrary {
    static func backupRootURL() throws -> URL {
        try FileManager.default.createDirectory(at: RecoveryFixture.root, withIntermediateDirectories: true)
        return RecoveryFixture.root
    }
''' + methods + '}\n'
        with tempfile.TemporaryDirectory() as directory:
            actual_source = Path(directory)/'ActualRecoveryLibrary.swift'
            actual_source.write_text(actual, encoding='utf-8')
            boundary_source = Path(directory)/'Boundaries.swift'
            boundary_source.write_text(boundaries, encoding='utf-8')
            binary = Path(directory)/'archive-selfcheck'
            subprocess.run(['swiftc', '-swift-version', '5',
                str(ROOT/'ThreeOneOSFive/helpers/PatchProjectModels.swift'),
                str(ROOT/'ThreeOneOSFive/helpers/DirectPatchExecutor.swift'),
                str(ROOT/'ThreeOneOSFive/helpers/PatchTransaction.swift'),
                str(boundary_source), str(actual_source), str(ROOT/'Tests/RecoveryArchiveSelfCheck.swift'),
                '-o', str(binary)], check=True)
            subprocess.run([str(binary)], check=True)


if __name__ == '__main__':
    unittest.main()
