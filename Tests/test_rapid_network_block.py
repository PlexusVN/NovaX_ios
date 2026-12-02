"""Execute production gate revocation and connection-pool epoch transitions."""
from pathlib import Path
import subprocess
import tempfile
import unittest
from test_arbitrary_package_targets import swift_commands

ROOT = Path(__file__).resolve().parents[1]


class RapidNetworkBlockTests(unittest.TestCase):
    def run_swift(self, source, extra_sources=()):
        compiler, translate, execute = swift_commands(self)
        with tempfile.TemporaryDirectory() as directory:
            script = Path(directory) / 'RapidNetwork.swift'
            script.write_text(source, encoding='utf-8')
            binary = Path(directory) / 'rapid-network'
            subprocess.run(compiler + ['-swift-version', '5', '-parse-as-library']
                + [translate(path) for path in extra_sources]
                + [translate(script), '-o', translate(binary)], check=True, timeout=120)
            subprocess.run(execute(binary), check=True, timeout=30)

    def test_proxy_activation_preflight_and_quarter_second_monitor_revoke_old_generations(self):
        source = (ROOT / 'ThreeOneOSFive/helpers/NetworkAccessGate.swift').read_text(encoding='utf-8')
        source = source.replace('import Combine', '').replace(': ObservableObject', '').replace('@Published ', '')
        source += r'''
final class NetworkSecurityGuard {
    static let shared = NetworkSecurityGuard()
    static func hasExplicitSystemProxy() -> Bool { false }
    func observePathChanges(_ onChange: @escaping @Sendable () -> Void) {}
    func probeConnection() async -> NetworkProbeResult { .allowed }
}
final class ProxySwitch: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func set(_ value: Bool) { lock.lock(); self.value = value; lock.unlock() }
    func read() -> Bool { lock.lock(); defer { lock.unlock() }; return value }
}
actor ControlledSleep {
    var waiting: [(TimeInterval, CheckedContinuation<Void, Never>)] = []
    func sleep(_ interval: TimeInterval) async throws {
        await withCheckedContinuation { waiting.append((interval, $0)) }
    }
    func tickLocal() -> Bool {
        guard let index = waiting.firstIndex(where: { $0.0 == 0.25 }) else { return false }
        waiting.remove(at: index).1.resume(); return true
    }
    func finish() { let pending = waiting; waiting = []; pending.forEach { $0.1.resume() } }
}
actor DelayedProbe {
    var waiting: CheckedContinuation<NetworkProbeResult, Never>?
    var started: Bool { waiting != nil }
    func run() async -> NetworkProbeResult { await withCheckedContinuation { waiting = $0 } }
    func finish() { waiting?.resume(returning: .allowed); waiting = nil }
}
@main struct RapidNetworkCheck {
    @MainActor static func main() async throws {
        precondition(NetworkAccessPolicy.localProxyPollingInterval == 0.25)
        let proxy = ProxySwitch(); proxy.set(true)
        let immediate = NetworkAccessGate(probe: { fatalError("proxy must block before TLS") },
            localProxyCheck: { proxy.read() }, automaticallyPoll: false)
        immediate.setActive(true)
        precondition(immediate.state == .blocked && !immediate.isAllowed)
        do { _ = try await immediate.requireAllowed(); preconditionFailure("proxy preflight accepted") }
        catch is NetworkAccessError {}
        immediate.setActive(false)

        proxy.set(false)
        let sleeper = ControlledSleep()
        let gate = NetworkAccessGate(probe: { .allowed }, localProxyCheck: { proxy.read() },
            sleep: { try await sleeper.sleep($0) })
        gate.setActive(true)
        let generation = try await gate.requireAllowed()
        proxy.set(true)
        for _ in 0..<10000 {
            if await sleeper.tickLocal() { break }
            await Task.yield()
        }
        for _ in 0..<10000 { if gate.state == .blocked { break }; await Task.yield() }
        precondition(gate.state == .blocked && !gate.isAllowed)
        do { try gate.validateGeneration(generation); preconditionFailure("old lease revived") }
        catch is NetworkAccessError {}
        proxy.set(false)
        _ = gate.checkLocalProxyConfiguration()
        let recovered = try await gate.requireAllowed()
        precondition(gate.isAllowed && recovered != generation)
        gate.networkPathChanged()
        precondition(!gate.isAllowed && gate.state == .checking)
        gate.setActive(false)
        await sleeper.finish()

        let delayed = DelayedProbe()
        let stale = NetworkAccessGate(probe: { await delayed.run() }, localProxyCheck: { proxy.read() },
            automaticallyPoll: false)
        stale.setActive(true)
        let oldProbe = Task { await stale.checkNow() }
        for _ in 0..<10000 { if await delayed.started { break }; await Task.yield() }
        proxy.set(true)
        stale.rejectProxyConfiguration()
        await delayed.finish()
        await oldProbe.value
        precondition(stale.state == .blocked && !stale.isAllowed)
        stale.setActive(false)
        print("[PASS] 250ms scheduled proxy poll, synchronous activation/preflight, stale TLS result and path revocation")
    }
}
'''
        self.run_swift(source, [ROOT / 'ThreeOneOSFive/helpers/AppSecurityConfiguration.swift'])

    def test_session_pool_is_destroyed_on_revocation_and_old_epoch_cannot_recreate_it(self):
        source = (ROOT / 'ThreeOneOSFive/helpers/SecureAPIClient.swift').read_text(encoding='utf-8')
        source = source.split('/// All authenticated API traffic')[0]
        source = source.replace('import Foundation', 'import Foundation\n#if canImport(FoundationNetworking)\nimport FoundationNetworking\n#endif', 1)
        source += r'''
final class TrackingSession: URLSession, @unchecked Sendable {
    var wasInvalidated = false
    override func invalidateAndCancel() { wasInvalidated = true; super.invalidateAndCancel() }
}
@main struct SessionEpochCheck {
    static func main() throws {
        let registry = APIRequestRegistry()
        let epoch = registry.epoch
        let cancellation = APIRequestCancellation()
        let requestID = UUID()
        try registry.register(cancellation, id: requestID, expectedEpoch: epoch)
        let first = TrackingSession(configuration: .ephemeral)
        let session = try registry.session(expectedEpoch: epoch, make: { first })
        precondition(session === first)
        registry.cancelActive()
        precondition(first.wasInvalidated && cancellation.isCancelled)
        do {
            _ = try registry.session(expectedEpoch: epoch, make: { fatalError("stale epoch created a session") })
            preconditionFailure("stale session authority accepted")
        } catch is CancellationError {}
        let second = TrackingSession(configuration: .ephemeral)
        let recovered = try registry.session(expectedEpoch: registry.epoch, make: { second })
        precondition(recovered === second && recovered !== first && !second.wasInvalidated)
        registry.remove(requestID)
        registry.cancelActive()
        precondition(second.wasInvalidated)
        let raw = URLError(.cannotConnectToHost, userInfo: [NSURLErrorFailingURLErrorKey:
            URL(string: "https://private.invalid/api/license?key=do-not-log")!,
            NSUnderlyingErrorKey: NSError(domain: "private", code: 1)])
        let clean = APITransportError.sanitized(raw) as! URLError
        precondition(clean.code == raw.code && (clean as NSError).userInfo.isEmpty)
        precondition(APITransportError.sanitized(CancellationError()) is CancellationError)
        print("[PASS] synchronous pool invalidateAndCancel; stale epoch fenced; fresh recovery pool; URL error metadata redacted")
    }
}
'''
        self.run_swift(source)


if __name__ == '__main__': unittest.main()
