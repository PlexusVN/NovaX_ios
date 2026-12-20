"""Check the current network-only app and native rebuild workflow.

The standalone endpoint harness does not execute the UIKit TLS delegate.
"""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
TRUST = 'ThreeOneOSFive/helpers/NovaXServerTrust.swift'


class SecurityBuildWiringTests(unittest.TestCase):
    def test_endpoint_harness_uses_portable_production_sources(self):
        workflow = (ROOT / '.github/workflows/build.yml').read_text(encoding='utf-8')
        command = re.search(r'swiftc\s+.*?Tests/ProtectedArtifactSelfCheck\.swift\s+-o',
                            workflow, re.DOTALL)
        self.assertIsNotNone(command)
        inputs = re.findall(r'(?:ThreeOneOSFive|Tests)/[\w/]+\.swift', command.group())
        self.assertIn('ThreeOneOSFive/helpers/SecureAPIClient.swift', inputs)
        for source in inputs:
            self.assertTrue((ROOT / source).is_file(), source)
            self.assertNotRegex((ROOT / source).read_text(encoding='utf-8'), r'(?m)^import UIKit\b')

    def test_compiled_ios_trust_requires_standard_tls_and_pin(self):
        source = (ROOT / 'ThreeOneOSFive/views/SecurityUtils.swift').read_text(encoding='utf-8')
        trust = source.split('enum NovaXServerTrust {')[1].split('final class CertPinningDelegate')[0]
        self.assertIn('SecTrustEvaluateWithError(trust, &trustError)', trust)
        self.assertLess(trust.index('SecTrustEvaluateWithError'),
                        trust.index('leafCertificatePins.contains(pin)'))
        self.assertNotIn('authAndDataProtectionOnly', trust)
        delegate = source.split('final class CertPinningDelegate')[1].split('private final class ProxyProbeDelegate')[0]
        self.assertNotIn('authAndDataProtectionOnly', delegate)
        self.assertNotIn('.performDefaultHandling', delegate)
        self.assertIn('guard NovaXServerTrust.accepts', delegate)
        self.assertIn('NovaXServerTrust.protectedHost', delegate)
        self.assertIn('completionHandler(nil)', delegate)
        self.assertNotRegex((ROOT / 'Tests/ProtectedArtifactSelfCheck.swift').read_text(encoding='utf-8'),
                            r'\b(?:enum|class|struct) NovaXServerTrust\b')

    def test_actual_tls_delegate_is_in_the_ios_sources_build_phase(self):
        project = (ROOT / 'ThreeOneOSFive.xcodeproj/project.pbxproj').read_text(encoding='utf-8')
        build = re.search(r'(\w+) /\* SecurityUtils\.swift in Sources \*/ = '
                          r'\{isa = PBXBuildFile; fileRef = (\w+);', project)
        self.assertIsNotNone(build)
        self.assertRegex(project, re.escape(build[2]) + r' /\* SecurityUtils\.swift \*/ = '
                         r'\{isa = PBXFileReference;[^\n]*path = SecurityUtils\.swift;')
        phase = project.split('/* Begin PBXSourcesBuildPhase section */')[1].split(
            '/* End PBXSourcesBuildPhase section */')[0]
        self.assertIn(build[1] + ',', phase)
        self.assertNotIn('NovaXServerTrust.swift in Sources', phase)

    def test_moving_trust_preserves_the_host_origin_and_leaf_pin(self):
        source = (ROOT / TRUST).read_text(encoding='utf-8')
        for name, expected in [('protectedHost', 'zynox.click'),
                               ('protectedOrigin', 'https://zynox.click')]:
            encoded = re.search(r'static let ' + name + r' = decode\(\[(.*?)\],\s*(0x[\da-fA-F]+)\)',
                                source, re.DOTALL)
            self.assertIsNotNone(encoded)
            decoded = bytes(int(value) ^ int(encoded[2], 16)
                            for value in re.findall(r'\d+', encoded[1])).decode('utf-8')
            self.assertEqual(decoded, expected)
        self.assertIn('7NfgIVpP+fdJQCMiloG7ljIWxP5OZEiAGfsc6+jgcQA=', source)

    def test_framework_gate_and_workflow_have_no_removed_engine_artifacts(self):
        workflow = (ROOT / '.github/workflows/build.yml').read_text(encoding='utf-8')
        gate = (ROOT / 'ReleaseTools/verify_native_compatibility.py').read_text(encoding='utf-8')
        self.assertNotIn('build_airlift_compat.sh', workflow)
        self.assertNotIn('AirliftFFI', workflow)
        self.assertNotIn('AirTraffic', gate)
        self.assertIn('python3 ReleaseTools/verify_native_compatibility.py --app "$APP_NAME" --max-ios 16.0', workflow)
        self.assertIn('! strings "$APP_NAME/$EXECUTABLE" | grep -F "proceeding with direct writeDirectory"', workflow)

    def test_network_only_distribution_does_not_quarantine_unsigned_installs(self):
        app = (ROOT / 'ThreeOneOSFive/App.swift').read_text(encoding='utf-8')
        self.assertNotIn('evidence.append(binaryEvidence)', app)
        self.assertNotIn('evidence.append(releaseEvidence)', app)
        self.assertNotIn('quarantineForJailbreak', app)
        config = (ROOT / 'ThreeOneOSFive/helpers/AppSecurityConfiguration.swift').read_text(encoding='utf-8')
        self.assertIn('static let localIntegrityEnforced = false', config)
        download = (ROOT / 'ThreeOneOSFive/helpers/ProtectedDownloadService.swift').read_text(encoding='utf-8')
        lease = download.split('private func ensureReleaseLease()')[1].split('func reportIntegrityFailure')[0]
        self.assertIn('guard AppSecurityConfiguration.localIntegrityEnforced else { return }', lease)
        self.assertIn('post("/api/v2/security/integrity-v2"', lease)
        self.assertIn('signed:true,purpose:"app-integrity-v2"', lease)


if __name__ == '__main__':
    unittest.main()
