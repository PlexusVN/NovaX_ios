"""Keep filesystem work and user-visible technical diagnostics out of rendering."""
from pathlib import Path
import plistlib
import unittest
from check_airlift_pairing_finish import extract_function

ROOT = Path(__file__).resolve().parents[1]

class FeatureRenderingChecks(unittest.TestCase):
    def test_render_getters_read_memory_and_snapshot_loading_runs_on_a_worker(self):
        source = (ROOT/'ThreeOneOSFive/helpers/FeaturePatchService.swift').read_text(encoding='utf-8')
        for signature in ['func displayApplicationState(', 'func isDisplayPendingRestore(',
                          'func isDisplayToggleOn(', 'func isDisplayStateReady(',
                          'func cachedImage(', 'func categoryImage(']:
            body = extract_function(source, signature)
            for forbidden in ['FileManager', 'Data(contentsOf:', 'contentsOfFile:',
                              'patchStorageSlug(', 'catalogApplications.', 'projectApplicationState(']:
                self.assertNotIn(forbidden, body, signature)
        loader = extract_function(source, 'private func refreshDisplayStates(for ')
        self.assertIn('Task.detached', loader)
        self.assertIn('revision == displayRefreshRevision', loader)
        self.assertLess(loader.index('Task.detached'), loader.index('backupRootURL()'))
        sync = extract_function(source, 'private func performCatalogSync(')
        publish = sync.index('patches = response.patches')
        invalidate = sync.index('applicationRevision &+= 1')
        refresh = sync.index('await refreshDisplayStates(for: response.patches)')
        self.assertLess(publish, invalidate)
        self.assertLess(invalidate, refresh)

    def test_feature_screen_has_no_backup_surface_or_disk_read_state_api(self):
        view = (ROOT/'ThreeOneOSFive/views/FeaturesView.swift').read_text(encoding='utf-8')
        for forbidden in ['recoveryPanel', '.fileImporter(', 'RecoveryActivityView',
                          'service.recoveryItems', 'service.patchApplicationState(',
                          'service.isPatchToggleOn(', 'service.isPatchDisabledPendingRestore(',
                          '.repeatForever(', 'copyText: fullLog']:
            self.assertNotIn(forbidden, view)
        self.assertIn('service.refreshDisplayStates()', view)
        self.assertIn('!isStateReady', view)
        info = plistlib.loads((ROOT/'ThreeOneOSFive/Info.plist').read_bytes())
        self.assertFalse(info.get('UIFileSharingEnabled', False))
        self.assertFalse(info.get('LSSupportsOpeningDocumentsInPlace', False))
        self.assertNotIn('CFBundleDocumentTypes', info)
        self.assertNotIn('UTExportedTypeDeclarations', info)
        self.assertNotIn('CFBundleURLTypes', info)

if __name__ == '__main__':
    unittest.main()
