// Platform/native boundaries only; coordinator, state, persistence and gate
// bodies are extracted unchanged from production by test_engine_transactions.
enum FixtureError: Error { case failed(String), nativeFailure }
enum ExploitSupportPolicy {
    enum Mode { case direct, unsupported }
    enum AccessProvider { case legacy3105, worseQuery, hotdog, unsupported }
    static var currentStorageMode:Mode = .direct
    static var currentEffectiveStorageMode:Mode { currentStorageMode }
    static var currentEffectiveAccessProvider:AccessProvider = .legacy3105
}
enum AppInfo { static let osBuild="fixture" }
enum WorseQueryError:Error { case unsupportedOS(String) }
enum PatchPackageCodec {
    static func validate(_ project:PatchProject) throws {}
    static func inspect(_ data:Data) throws -> PatchPackageSummary { throw FixtureError.nativeFailure }
}
enum ContainerStore { static func isApplicationContainerPath(_ path:String) -> Bool { true } }
@MainActor enum Fixture {
    static var root=URL(fileURLWithPath:"/unused")
    static var store:PatchEngineApplicationStore { PatchEngineApplicationStore(backupRoot:root) }
    static var directWrites=0,restores=0
    static var enableAssociations=0,restoreAttempts=0
    static var restoreError:Error?
    static var onPrepareReceipt:(() async throws -> Void)?
    static var onPrepareProject:(() async throws -> Void)?
    static var receipt:PatchTransactionReceipt?
    static var events:[String]=[]
    static var journal:PatchApplicationState?
    static func reset(_ root:URL) {
        // The executable owns an isolated temporary process domain; no device
        // preferences are accessed by this fixture.
        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix("patch_applied_fixture_disable_") {
            UserDefaults.standard.removeObject(forKey:key)
        }
        self.root=root;directWrites=0;events=[];journal=nil;restores=0;receipt=nil
        enableAssociations=0;restoreAttempts=0;restoreError=nil;onPrepareReceipt=nil;onPrepareProject=nil
        ExploitSupportPolicy.currentStorageMode = .direct
    }
}
@MainActor final class AppIntegrityRuntime {
    static let shared=AppIntegrityRuntime()
    func requireAllowed(force:Bool) async throws {}
}
@MainActor final class NetworkAccessGate {
    static let shared=NetworkAccessGate()
    func requireAllowed() async throws -> UInt64 { 1 }
    func validateGeneration(_ value:UInt64) throws { try Task.checkCancellation() }
}
@MainActor final class AuthManager {
    enum State { case verified, idle }
    var authState:State = .verified
    var authenticationRevision:UInt64=0
}
enum FeaturePatchError:Error { case notAuthenticated, operationInProgress }
enum PatchRestoreError:Error { case missingReceipt, recoveryRequired, disabledPendingRestore }
func log(_ value:String) {}
struct PatchItem { let identity:String; var downloadIdentity:String { identity } }
enum WorseQueryHelper {
    static let isAvailable=false
    static func isScopeSupported(for path:String)->Bool { false }
    static func removeItem(at path:String) throws { throw FixtureError.nativeFailure }
}
enum HotdogError:Error { case unsupportedPath(String) }
enum HotdogHelper {
    static let isOSSupported=false
    static func isScopeSupported(for path:String)->Bool { false }
    static func withSandboxAccess<T>(for path:String, operation:() throws -> T) throws -> T { try operation() }
    static func writeFile(data:Data, to path:String) throws { throw FixtureError.nativeFailure }
    static func readFile(at path:String) throws -> Data { throw FixtureError.nativeFailure }
}
enum DirectPatchExecutor {
    @MainActor static func run<T>(requiresNetwork: Bool = true,
                                  validation: @escaping @MainActor () throws -> Void,
                                  operation: () throws -> T) async throws -> T {
        try validation(); return try operation()
    }
}
enum IntegrityCommitBarrier { static func withCommit<T>(_ operation:() throws -> T) rethrows -> T { try operation() } }
enum DevicePatchService {
    static func activeTargetKeys() throws -> Set<String> { [] }
    @MainActor static func prepareContainers(bundleIDs:[String]) async throws -> [String:URL] {
        try await Fixture.onPrepareProject?()
        return [:]
    }
    @MainActor static func apply(project:PatchProject,preparedContainers:[String:URL]?) throws {
        let targets = (project.rules.map { $0.bundleID + "\0" + $0.relativePath }
            + project.directories.map { $0.bundleID + "\0" + $0.relativePath }).sorted()
        try Fixture.store.requireNoUnbackedOverlap(projectID: project.id, targetKeys: targets)
        let record = PatchEngineApplicationRecord(
            projectID: project.id,
            engine: .legacy3105,
            baseline: .capturedPriorState,
            targetKeys: targets,
            journalID: UUID(),
            phase: .applied
        )
        try Fixture.store.save(record)
        Fixture.journal = .applied
        Fixture.directWrites += 1
        Fixture.events.append("commit")
    }
    @MainActor static func recordedApplicationState(projectID:UUID) -> PatchApplicationState? { Fixture.journal }
    @MainActor static func latestReceipt(projectID:UUID)->PatchTransactionReceipt? { Fixture.receipt }
    @MainActor static func prepareContainers(receipt:PatchTransactionReceipt) async throws -> [String:URL] {
        try await Fixture.onPrepareReceipt?()
        return [:]
    }
    @MainActor static func restore(receipt:PatchTransactionReceipt,allowChangedTargets:Bool,preparedContainers:[String:URL]) throws {
        Fixture.restoreAttempts += 1
        if let error=Fixture.restoreError { throw error }
        Fixture.restores += 1;Fixture.journal = .off
        if var record=try Fixture.store.read(receipt.projectID) { record.phase = .restored; try Fixture.store.save(record) }
    }
}
