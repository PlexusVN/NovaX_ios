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
        definitions = inspector.split('/// A loaded instrumentation image')[0]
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

    def test_loaded_frida_event_enqueues_once_and_cannot_join_a_stale_clean_inspection(self):
        compiler, translate, execute = swift_commands(self)
        inspector = (HELPERS / 'DeviceEnvironmentInspector.swift').read_text(encoding='utf-8')
        actual = (HELPERS / 'AntiTamper.swift').read_text(encoding='utf-8')
        definitions = inspector.split('/// A loaded instrumentation image')[0]
        monitor = 'final class DeviceEnvironmentImageEventMonitor' + inspector.split(
            'final class DeviceEnvironmentImageEventMonitor', 1)[1].split('// Apple documents', 1)[0]
        classifiers = 'enum DeviceEnvironmentInspector {' + inspector.split('enum DeviceEnvironmentInspector {', 1)[1].split(
            'private static func runtimeSnapshot()', 1)[0] + '\n}\n'
        security_result = 'public struct SecurityCheckResult' + actual.split(
            'public struct SecurityCheckResult', 1)[1].split('struct ReleaseInspection', 1)[0]
        runtime = '@MainActor final class AppIntegrityRuntime' + actual.split(
            '@MainActor final class AppIntegrityRuntime', 1)[1]
        source = definitions.replace('import Darwin', '').replace('import MachO', '')
        source += classifiers + security_result + monitor
        source += '''
protocol ObservableObject: AnyObject {}
@propertyWrapper struct Published<Value> {
    var wrappedValue: Value
    init(wrappedValue: Value) { self.wrappedValue = wrappedValue }
}
enum IntegrityError: Error { case invalid }
enum IntegrityCommitBarrier { static func block() {} }
enum AntiTamper { static func checkAtLaunch() -> SecurityCheckResult { fatalError("use injected inspection") } }
'''
        source += runtime
        source += '''
final class EventFixture: @unchecked Sendable {
    private let lock = NSLock()
    private var work: [@Sendable () -> Void] = []
    private var inspectionCount = 0
    private var invalidationCount = 0
    let finishFirst = DispatchSemaphore(value: 0)
    var queued: Int { lock.lock(); defer { lock.unlock() }; return work.count }
    var calls: Int { lock.lock(); defer { lock.unlock() }; return inspectionCount }
    var invalidations: Int { lock.lock(); defer { lock.unlock() }; return invalidationCount }
    func enqueue(_ action: @escaping @Sendable () -> Void) { lock.lock(); work.append(action); lock.unlock() }
    func invalidate() { lock.lock(); invalidationCount += 1; lock.unlock() }
    func drain() {
        lock.lock(); let pending = work; work=[]; lock.unlock()
        pending.forEach { $0() }
    }
    func inspect() -> SecurityCheckResult {
        lock.lock(); inspectionCount += 1; let call = inspectionCount; lock.unlock()
        if call == 1 { _ = finishFirst.wait(timeout: .now() + 10) }
        return SecurityCheckResult(mask: 0,
            environment: DeviceEnvironmentResult(checkedMask: 16383, signalMask: call == 1 ? 0 : 64),
            releaseRequired: false)
    }
}
@main struct ImageEventCheck {
    @MainActor static func main() async throws {
        let fixture = EventFixture()
        let runtime = AppIntegrityRuntime(inspect: { fixture.inspect() }, enforcesIntegrity: true)
        let observer = NotificationCenter.default.addObserver(
            forName: Notification.Name("AstraNetworkAccessInvalidated"), object: nil, queue: nil
        ) { _ in fixture.invalidate() }
        defer { NotificationCenter.default.removeObserver(observer) }
        let old = Task { await runtime.verifyNow(force: true) }
        let startDeadline = Date().addingTimeInterval(3)
        while fixture.calls == 0, Date() < startDeadline { try await Task.sleep(nanoseconds: 1_000_000) }
        precondition(fixture.calls == 1)
        let monitor = DeviceEnvironmentImageEventMonitor(
            schedule: { work in fixture.enqueue(work) },
            verify: { Task { @MainActor in await runtime.runtimeImageDidChange() } })
        monitor.observe("/App/Astra.app/Frameworks/AirliftFFI.framework/AirliftFFI")
        precondition(fixture.queued == 0)
        monitor.observe("/App/Astra.app/Frameworks/FridaGadget.dylib")
        monitor.observe("/usr/lib/FridaGadget.dylib")
        monitor.observe("/var/jb/usr/lib/libhooker.dylib")
        precondition(fixture.queued == 1 && fixture.calls == 1 && fixture.invalidations == 0,
            "loader event must only enqueue once; no synchronous inspection or actor work")
        fixture.drain()
        let blockDeadline = Date().addingTimeInterval(3)
        while !runtime.blocked, Date() < blockDeadline { try await Task.sleep(nanoseconds: 1_000_000) }
        precondition(runtime.blocked && !runtime.allowed && fixture.calls == 2 && fixture.invalidations >= 2)
        fixture.finishFirst.signal()
        let stale = await old.value
        precondition(!stale && runtime.blocked && !runtime.allowed && runtime.acceptedResult == nil,
            "pre-event clean inspection cannot reopen the app or connections")
        print("[PASS] known Frida load queues one asynchronous recheck, invalidates connections and rejects stale clean authorization")
    }
}
'''
        with tempfile.TemporaryDirectory() as directory:
            script = Path(directory) / 'ActualEnvironmentImageEvent.swift'
            script.write_text(source, encoding='utf-8')
            binary = Path(directory) / 'environment-image-event'
            subprocess.run(compiler + ['-swift-version', '5', '-parse-as-library',
                translate(HELPERS / 'AppSecurityConfiguration.swift'), translate(script),
                '-o', translate(binary)], check=True, timeout=120)
            subprocess.run(execute(binary), check=True, timeout=30)


if __name__ == '__main__':
    unittest.main()
