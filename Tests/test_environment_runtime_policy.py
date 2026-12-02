"""Execute local jailbreak decisions and the actual mutation fence without device I/O."""
from pathlib import Path
import subprocess
import tempfile
import unittest
from test_arbitrary_package_targets import swift_commands

ROOT = Path(__file__).resolve().parents[1]
HELPERS = ROOT / 'ThreeOneOSFive/helpers'


class EnvironmentRuntimePolicyTests(unittest.TestCase):
    def test_actual_policy_covers_injection_bootstrap_and_environment_only_sideload(self):
        compiler, translate, execute = swift_commands(self)
        inspector = (HELPERS / 'DeviceEnvironmentInspector.swift').read_text(encoding='utf-8')
        # Only Apple runtime/filesystem acquisition is excluded on Linux. The
        # actual policy, evidence classifiers and result contract run unchanged.
        definitions = inspector.split('// Apple documents')[0]
        classifiers = 'enum DeviceEnvironmentInspector {' + inspector.split('enum DeviceEnvironmentInspector {', 1)[1].split(
            'private static func runtimeSnapshot()', 1)[0] + '\n}\n'
        security_result = (HELPERS / 'AntiTamper.swift').read_text(encoding='utf-8').split(
            'public struct SecurityCheckResult', 1)[1].split('struct ReleaseInspection', 1)[0]
        source = definitions.replace('import Darwin', '').replace('import MachO', '')
        source += classifiers + '\npublic struct SecurityCheckResult' + security_result
        source += '\n@main struct EnvironmentCheck { static func main() throws {\n'
        source += 'try DeviceEnvironmentSelfCheck.run(fixtureURL: URL(fileURLWithPath: CommandLine.arguments[1]))\n}}\n'
        with tempfile.TemporaryDirectory() as directory:
            script = Path(directory) / 'ActualEnvironmentPolicy.swift'
            script.write_text(source, encoding='utf-8')
            binary = Path(directory) / 'environment-policy'
            subprocess.run(compiler + ['-swift-version', '5', '-parse-as-library',
                translate(HELPERS / 'AppSecurityConfiguration.swift'), translate(script),
                translate(ROOT / 'Tests/DeviceEnvironmentSelfCheck.swift'),
                '-o', translate(binary)], check=True, timeout=120)
            subprocess.run(execute(binary) + [translate(ROOT / 'Tests/Fixtures/device_environment_v1.json')],
                check=True, timeout=30)

    def test_confirmed_runtime_violation_prevents_mutation_without_requiring_an_ipa_seal(self):
        compiler, translate, execute = swift_commands(self)
        actual = (HELPERS / 'AntiTamper.swift').read_text(encoding='utf-8')
        barrier = 'enum IntegrityCommitBarrier {' + actual.split('enum IntegrityCommitBarrier {', 1)[1].split(
            '@MainActor final class AppIntegrityRuntime', 1)[0]
        source = '''import Foundation
enum AppSecurityConfiguration {
    static let localIntegrityEnforced = false
    static let deviceEnvironmentEnforced = true
}
enum State { case allowed, blocked, unverified }
struct DeviceEnvironmentResult { let state: State }
enum DeviceEnvironmentInspector {
    static var result = DeviceEnvironmentResult(state: .allowed)
    static func commitMeasurement() -> DeviceEnvironmentResult { result }
}
enum IntegrityError: Error { case invalid }
enum AntiTamper {
    static var recorded = false
    static func recordCommitFailure(_ result: DeviceEnvironmentResult) { recorded = true }
}
@MainActor final class AppIntegrityRuntime {
    static let shared = AppIntegrityRuntime()
    func verifyNow(force: Bool) async -> Bool { false }
}
'''
        source += barrier
        source += '''
@main struct CommitFenceCheck {
    static func main() throws {
        var writes = 0
        try IntegrityCommitBarrier.withCommit { writes += 1 }
        precondition(writes == 1 && IntegrityCommitBarrier.count == 0)
        DeviceEnvironmentInspector.result = DeviceEnvironmentResult(state: .unverified)
        do { try IntegrityCommitBarrier.withCommit { writes += 1 }; preconditionFailure("unknown measurement permitted write") }
        catch IntegrityError.invalid {}
        precondition(writes == 1 && !AntiTamper.recorded)
        DeviceEnvironmentInspector.result = DeviceEnvironmentResult(state: .blocked)
        do { try IntegrityCommitBarrier.withCommit { writes += 1 }; preconditionFailure("runtime injection permitted write") }
        catch IntegrityError.invalid {}
        precondition(writes == 1 && AntiTamper.recorded && IntegrityCommitBarrier.count == 0)
        // Once injection was observed, a later clean-looking snapshot does not
        // reopen the same process. Relaunching establishes a new local context.
        DeviceEnvironmentInspector.result = DeviceEnvironmentResult(state: .allowed)
        do { try IntegrityCommitBarrier.withCommit { writes += 1 }; preconditionFailure("latched block permitted write") }
        catch IntegrityError.invalid {}
        do { try IntegrityCommitBarrier.requireAllowed(); preconditionFailure("latched block permitted entry") }
        catch IntegrityError.invalid {}
        precondition(writes == 1)
        print("[PASS] actual mutation fence rejects unknown/injected state, latches local rejection, and preserves writer accounting")
    }
}
'''
        with tempfile.TemporaryDirectory() as directory:
            script = Path(directory) / 'ActualEnvironmentFence.swift'
            script.write_text(source, encoding='utf-8')
            binary = Path(directory) / 'environment-fence'
            subprocess.run(compiler + ['-swift-version', '5', '-parse-as-library', translate(script),
                '-o', translate(binary)], check=True, timeout=120)
            subprocess.run(execute(binary), check=True, timeout=30)


if __name__ == '__main__':
    unittest.main()
