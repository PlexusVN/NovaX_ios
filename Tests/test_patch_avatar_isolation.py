import unittest
from pathlib import Path
from check_airlift_pairing_finish import extract_function

ROOT = Path(__file__).resolve().parents[1]
SERVICE = ROOT / 'ThreeOneOSFive/helpers/FeaturePatchService.swift'
VIEW = ROOT / 'ThreeOneOSFive/views/FeaturesView.swift'

class PatchAvatarIsolationTests(unittest.TestCase):
    def test_patch_image_cache_and_dirs_declared(self):
        text = SERVICE.read_text(encoding='utf-8')
        self.assertIn('@Published private(set) var patchImageCache: [Int: UIImage] = [:]', text)
        self.assertIn('private let patchImagesDir: URL', text)
        self.assertIn('func downloadPatchImageIfNeeded(_ patch: PatchItem', text)

    def test_cached_image_prioritizes_patch_avatar_over_category(self):
        text = SERVICE.read_text(encoding='utf-8')
        cached_impl = extract_function(text, 'func cachedImage(for patch: PatchItem)')
        patch_check = cached_impl.index('patchImageCache[patch.id]')
        cat_check = cached_impl.index('categoryImage(for: patch.categoryId)')
        self.assertLess(patch_check, cat_check, 'Patch avatar must take priority over category fallback')

    def test_catalog_owns_single_image_loading_task(self):
        text = SERVICE.read_text(encoding='utf-8')
        sync = extract_function(text, 'private func performCatalogSync(')
        self.assertIn('categoryImageTask?.cancel()', sync)
        self.assertIn('categoryImageTask = Task', sync)
        self.assertIn('await self.downloadPatchImageIfNeeded(patch)', sync)

    def test_features_view_does_not_start_duplicate_image_loading(self):
        text = VIEW.read_text(encoding='utf-8')
        self.assertNotIn('service.preloadPatchImages()', text)
        self.assertNotIn('service.preloadCategoryImages()', text)

if __name__ == '__main__':
    unittest.main()
