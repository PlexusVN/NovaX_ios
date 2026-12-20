"""Exercise production resolver dispatch, with native/file transport replaced by spies."""
from pathlib import Path
import os
import shutil
import subprocess
import tempfile
import unittest
from source_extract import extract_function

ROOT = Path(__file__).resolve().parents[1]
HELPERS = ROOT / 'ThreeOneOSFive/helpers'


class StrictEngineRouting(unittest.TestCase):
    def test_missing_wq_group_cannot_skip_preparation_or_write_raw_files(self):
        coordinator = (HELPERS / 'StorageEngineCoordinator.swift').read_text(encoding='utf-8')
        for signature in ['func writeFileInOperation(', 'func readFile(']:
            body = extract_function(coordinator, signature)
            self.assertIn('currentStorageMode != .unsupported', body)
            self.assertTrue('provider == .worseQuery' in body or 'currentAccessProvider == .worseQuery' in body)
            self.assertNotIn('AirLift', body)
            self.assertIn('guard WorseQueryHelper.isAvailable else { throw WorseQueryError.appGroupUnavailable }', body)
        preparation = (HELPERS / 'IOS27ContainerPreparation.swift').read_text(encoding='utf-8')
        self.assertNotIn('chooseAirLift', preparation)
        self.assertNotIn('canUseAirLift', preparation)
        restore = extract_function((HELPERS / 'FeaturePatchService.swift').read_text(encoding='utf-8'), 'func restorePatch(')
        self.assertNotIn('AppInfo.versionTuple.major >= 27', restore)

    def test_hotdog_and_app_group_probe_routing_contracts(self):
        hotdog = (HELPERS / 'HotdogHelper.swift').read_text(encoding='utf-8')
        self.assertIn('WorseQueryHelper.containerRoot(for: target) ?? target', hotdog)
        wq = (HELPERS / 'WorseQueryHelper.swift').read_text(encoding='utf-8')
        self.assertIn('probeActiveAppGroupInBackground', wq)
        app = (ROOT / 'ThreeOneOSFive/App.swift').read_text(encoding='utf-8')
        self.assertIn('WorseQueryHelper.probeActiveAppGroupInBackground', app)
        store = (HELPERS / 'ContainerStore.swift').read_text(encoding='utf-8')
        self.assertIn('case .carrierRequired, .serviceUnavailable:', store)
        self.assertIn('try runDiscovery(useHotdog: true)', store)
        self.assertIn('WorseQueryHelper.markGroupAccessDenied()', store)
        self.assertIn('func markGroupAccessDenied()', wq)
        self.assertIn('acquireExactDirectoryAccess', hotdog)
        self.assertIn('acquireExactDirectoryAccess', wq)
        self.assertIn('worse_query(effectiveTarget, group, !firstAlt, createDir)', wq)
        tx = (HELPERS / 'PatchTransaction.swift').read_text(encoding='utf-8')
        self.assertIn('prepareDirectory: ((URL) throws -> Void)? = nil', tx)
        self.assertIn('acquireExactDirectoryAccess(for: dirPath)', tx)

    def test_actual_production_container_resolver_and_grant_routing(self):
        native = shutil.which('swiftc')
        distro = os.environ.get('NOVAX_SWIFT_WSL_DISTRIBUTION')
        if native:
            compiler, translate = [native], str
            execute = lambda binary: [str(binary)]
        elif os.name == 'nt' and distro:
            native = subprocess.check_output(['wsl','-d',distro,'--','bash','-lc','command -v swiftc'], text=True).strip()
            if not native:
                self.skipTest('Swift unavailable in configured WSL distribution')
            compiler = ['wsl','-d',distro,'--',native]
            def translate(value):
                value = str(Path(value).resolve()).replace('\\','/')
                return '/mnt/' + value[0].lower() + value[2:]
            execute = lambda binary: ['wsl','-d',distro,'--',translate(binary)]
        else:
            self.skipTest('requires Swift; NOVAX_SWIFT_WSL_DISTRIBUTION enables Windows checks')
        policy = (HELPERS / 'KernelExploit.swift').read_text(encoding='utf-8')
        policy = policy[policy.index('enum ExploitSupportPolicy {'):policy.index('// MARK: - Sandbox & Filesystem Access Helpers')]
        store = (HELPERS / 'ContainerStore.swift').read_text(encoding='utf-8')
        code = 'import Foundation\n' + policy + '\nenum ContainerStore {\n'
        code += extract_function(store, 'private static var shouldUseBadQuery: Bool') + '\n'
        for signature in ['static func resolveAppContainerPath(', 'static func resolveAppContainerForPatch(', 'static func grantContainerAccess(']:
            code += extract_function(store, signature) + '\n'
        code += '''
static func isApplicationContainerPath(_ path: String) -> Bool { path == Calls.root || path == Calls.freshRoot }
static func resolveAppContainerPathByMetadataScan(bundleID: String) -> String? { Calls.events.append("metadata"); return nil }
static func resolveContainerWithWorseQuery(bundleID: String) throws -> String { preconditionFailure("unexpected scan") }
}
'''
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / 'Routing.swift'
            source.write_text(code, encoding='utf-8')
            binary = Path(directory) / 'routing'
            subprocess.run(compiler + ['-swift-version', '5', translate(source), translate(ROOT / 'Tests/EngineDispatchSelfCheck.swift'), '-o', translate(binary)], check=True)
            subprocess.run(execute(binary), check=True)

    def test_forge_stale_receipt_recovery_and_hotdog_status_sanitization(self):
        forge = (ROOT / 'ThreeOneOSFive' / 'views' / 'ForgeStudioView.swift').read_text(encoding='utf-8')
        self.assertIn('clearStaleForgeArtifacts(projectID:', forge)
        self.assertIn('catch PatchPackageError.restoreFailed', forge)
        self.assertIn('PatchPackageError.projectAlreadyApplied', forge)
        self.assertIn('PatchEngineStateError.recoveryRequired', forge)
        self.assertIn('airlift.applied.', forge)

        hotdog = (HELPERS / 'HotdogHelper.swift').read_text(encoding='utf-8')
        self.assertIn('rawStatus.hasPrefix("active (")', hotdog)
        self.assertIn('rawStatus.localizedCaseInsensitiveContains("carrier")', hotdog)


if __name__ == '__main__':
    unittest.main()
