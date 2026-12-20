import Foundation

@main struct EngineTransactionSelfCheck {
    static var checks = 0
    static func check(_ value: @autoclosure () throws -> Bool, _ message: String) throws {
        guard try value() else { throw FixtureError.failed(message) }
        checks += 1
    }

    static func project(path: String = "a/file") -> PatchProject {
        PatchProject(name: "fixture", rules: [
            PatchRule(bundleID: "com.fixture.app", relativePath: path,
                      replacementFilename: "file", replacementData: Data([1]))
        ])
    }

    @MainActor static func main() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("novax-engine-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        Fixture.reset(root)

        let id = UUID()
        let journalID = UUID()
        let targets = ["com.fixture.app\0a/file"]
        let record = PatchEngineApplicationRecord(
            projectID: id, engine: .worseQuery, baseline: .capturedPriorState,
            targetKeys: targets, journalID: journalID, phase: .applied)
        try check(PatchEngineApplicationStore.reconcile(record: record, journal: .applied) == .applied,
                  "bound provenance reports applied")
        try check(PatchEngineApplicationStore.reconcile(record: record, journal: .off) == .off,
                  "restored journal reports off")
        try PatchEngineApplicationStore.requireDirectRestore(record: record, receiptID: journalID, journal: .applied)
        do {
            try PatchEngineApplicationStore.requireDirectRestore(record: record, receiptID: UUID(), journal: .applied)
            throw FixtureError.failed("wrong receipt accepted")
        } catch PatchEngineStateError.invalidRecord { checks += 1 }
        try Fixture.store.save(record)
        try check(try Fixture.store.read(id) == record, "provenance survives persistence")

        Fixture.reset(root.appendingPathComponent("apply"))
        let coordinator = StorageEngineCoordinator()
        let applied = project()
        try await coordinator.applyPatchProject(applied)
        let appliedRecord = try Fixture.store.read(applied.id)
        try check(appliedRecord?.phase == .applied, "successful operation records applied")
        try check(Fixture.directWrites == 1, "direct provider commits once")
        try check(coordinator.projectApplicationState(applied.id) == .applied,
                  "coordinator exposes applied state")

        do {
            try await coordinator.applyPatchProject(applied)
            throw FixtureError.failed("duplicate operation accepted")
        } catch PatchEngineStateError.recoveryRequired { checks += 1 }

        Fixture.reset(root.appendingPathComponent("overlap"))
        let first = project(path: "shared/file")
        try await coordinator.applyPatchProject(first)
        var overlapping = project(path: "shared/file")
        overlapping.id = UUID()
        do {
            try await coordinator.applyPatchProject(overlapping)
            throw FixtureError.failed("overlapping target accepted")
        } catch PatchEngineStateError.recoveryRequired { checks += 1 }
        try check(Fixture.directWrites == 1, "overlap rejection has no second write")

        Fixture.reset(root.appendingPathComponent("auth"))
        let authority = AuthManager()
        let revision = authority.authenticationRevision
        Fixture.onPrepareProject = {
            authority.authState = .idle
            authority.authenticationRevision &+= 1
        }
        let operation = try await PatchFilesystemGate.shared.acquire()
        do {
            try await coordinator.applyPatchProjectInOperation(project(), operationID: operation,
                validateAuthorization: {
                    guard authority.authState == .verified,
                          authority.authenticationRevision == revision else {
                        throw FeaturePatchError.notAuthenticated
                    }
                })
            throw FixtureError.failed("authorized operation unexpectedly completed")
        } catch FeaturePatchError.notAuthenticated { checks += 1 }
        await PatchFilesystemGate.shared.release(operation)
        try check(Fixture.directWrites == 0, "revoked authorization prevents commit")

        print("Current direct coordinator/provenance/gate: \(checks) checks passed")
    }
}
