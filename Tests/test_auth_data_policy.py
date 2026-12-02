"""Execute the actual client gate with the owner-selected distribution policy."""
from pathlib import Path
import subprocess
import tempfile
import unittest
from test_arbitrary_package_targets import swift_commands

ROOT = Path(__file__).resolve().parents[1]

class AuthDataPolicyTests(unittest.TestCase):
    def test_actual_gate_never_probes_expires_or_revokes_auth_data_traffic(self):
        compiler, translate, execute = swift_commands(self)
        source = (ROOT/'ThreeOneOSFive/helpers/NetworkAccessGate.swift').read_text(encoding='utf-8')
        source = source.replace('import Combine', '')
        source = source.replace(': ObservableObject', '').replace('@Published ', '')
        source += '''
final class NetworkSecurityGuard {
    static let shared = NetworkSecurityGuard()
    static func hasExplicitSystemProxy() -> Bool { false }
    func observePathChanges(_ onChange: @escaping @Sendable () -> Void) {}
    func probeConnection() async -> NetworkProbeResult { fatalError("shared gate must not probe") }
}
final class InvalidationCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func increment() { lock.lock(); value += 1; lock.unlock() }
    var count: Int { lock.lock(); defer { lock.unlock() }; return value }
}
@main struct AuthDataPolicyCheck {
    @MainActor static func main() async throws {
        precondition(AppSecurityConfiguration.authAndDataProtectionOnly)
        precondition(!AppSecurityConfiguration.localIntegrityEnforced)
        precondition(AppSecurityConfiguration.networkProtectionEnforced)
        let counter = InvalidationCounter()
        let observer = NotificationCenter.default.addObserver(forName: .astraNetworkAccessInvalidated,
            object: nil, queue: nil) { _ in counter.increment() }
        defer { NotificationCenter.default.removeObserver(observer) }
        let gate = NetworkAccessGate(probe: { fatalError("auth/data mode must not probe") },
            clock: { 99_999_999 }, sleep: { _ in fatalError("auth/data mode must not poll or expire") },
            enforcesNetworkPolicy: false)
        precondition(gate.isAllowed && gate.state == .allowed && gate.blockingMessage == nil)
        let beforeForeground = try await gate.requireAllowed()
        precondition(beforeForeground == 0)
        gate.setActive(true)
        await gate.checkNow()
        try gate.validateGeneration(beforeForeground)
        gate.recordCertificateFailure()
        precondition(gate.isAllowed && gate.state == .allowed)
        gate.setActive(false)
        try gate.validateGeneration(beforeForeground)
        precondition(gate.blockingMessage == nil && counter.count == 0)
        let cancelled = Task { @MainActor in
            try Task.checkCancellation()
            return try await gate.requireAllowed()
        }
        cancelled.cancel()
        do { _ = try await cancelled.value; preconditionFailure("request cancellation must survive") }
        catch is CancellationError {}
        // Only an explicitly disabled injected policy may bypass the probe.
        // Production's shared gate now enforces the network flag independently.
        let shared = NetworkAccessGate.shared
        precondition(!shared.isAllowed && shared.state == .checking)
        print("[PASS] disabled injected gate compatibility retained; production gate starts closed")
    }
}
'''
        with tempfile.TemporaryDirectory() as directory:
            script = Path(directory)/'ActualAuthDataGate.swift'
            script.write_text(source, encoding='utf-8')
            binary = Path(directory)/'auth-data-gate'
            subprocess.run(compiler+['-swift-version','5','-parse-as-library',
                translate(ROOT/'ThreeOneOSFive/helpers/AppSecurityConfiguration.swift'),
                translate(script),'-o',translate(binary)],check=True,timeout=120)
            subprocess.run(execute(binary),check=True,timeout=30)

if __name__ == '__main__': unittest.main()
