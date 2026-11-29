import Foundation

enum RecoveryCheckError: Error { case failed(String) }
@main struct RecoveryArchiveSelfCheck {
    static func check(_ ok: @autoclosure () throws -> Bool, _ label: String) throws {
        guard try ok() else { throw RecoveryCheckError.failed(label) }
    }
    static func stage<T>(_ name: String, _ body: () throws -> T) throws -> T {
        do { return try body() }
        catch {
            FileHandle.standardError.write(Data("RECOVERY_ARCHIVE_STAGE=\(name) ERROR=\(error)\n".utf8))
            throw error
        }
    }
    static func main() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("astra-recovery-" + UUID().uuidString)
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }
        let container = base.appendingPathComponent("container", isDirectory: true)
        try fm.createDirectory(at: container.appendingPathComponent("Documents"), withIntermediateDirectories: true)
        let target = container.appendingPathComponent("Documents/data")
        let original = Data("original verified bytes".utf8)
        let patched = Data("protected replacement bytes".utf8)
        try original.write(to: target)
        RecoveryFixture.root = base.appendingPathComponent("before")
        let project = PatchProject(name: "fixture", isPrivate: true, rules: [
            PatchRule(bundleID: "com.fixture.app", relativePath: "Documents/data",
                replacementFilename: "data", replacementData: patched)
        ])
        let appliedReceipt = try stage("apply") {
            try PatchTransaction.apply(project: project, backupRoot: PatchProjectLibrary.backupRootURL(),
                containerResolver: { _ in container })
        }
        try stage("validate-backup") { try PatchTransaction.validateRecoveryBackup(appliedReceipt) }
        if let entries = FileManager.default.enumerator(at: appliedReceipt.journalURL.deletingLastPathComponent(),
            includingPropertiesForKeys: nil) {
            for case let entry as URL in entries {
                FileHandle.standardError.write(Data("RECOVERY_ARCHIVE_ENTRY=\(entry.path)\n".utf8))
            }
        }
        let archive = try stage("export") {
            try PatchProjectLibrary.exportRecovery(projectID: project.id, password: "long-recovery-password")
        }
        defer { try? fm.removeItem(at: archive) }
        try check(try Data(contentsOf: archive).range(of: original) == nil, "archive must not expose original plaintext")
        RecoveryFixture.root = base.appendingPathComponent("after")
        do {
            try PatchProjectLibrary.importRecovery(from: archive, password: "incorrect-password")
            throw RecoveryCheckError.failed("wrong password imported")
        } catch is RecoveryCheckError { throw RecoveryCheckError.failed("wrong password imported") }
        catch {}
        try stage("import") { try PatchProjectLibrary.importRecovery(from: archive, password: "long-recovery-password") }
        let restoredReceipt = PatchTransaction.latestReceipt(projectID: project.id, backupRoot: RecoveryFixture.root)!
        try stage("restore") { try PatchTransaction.restore(receipt: restoredReceipt, containerResolver: { _ in container }) }
        try check(try Data(contentsOf: target) == original, "imported backup restores exact original bytes")
        do {
            try PatchProjectLibrary.importRecovery(from: archive, password: "long-recovery-password")
            throw RecoveryCheckError.failed("existing history overwritten")
        } catch PatchEngineStateError.recoveryRequired {}
        // Without the exported backup, an already-patched target must not become
        // the new original baseline after an uninstall/reinstall.
        try patched.write(to: target)
        do {
            _ = try PatchTransaction.apply(project: project, backupRoot: base.appendingPathComponent("no-original"),
                containerResolver: { _ in container })
            throw RecoveryCheckError.failed("replacement adopted as original")
        } catch PatchEngineStateError.originalBackupUnavailable {}
        print("[PASS] Real encrypted recovery archive, password rejection, no overwrite, original restore and baseline guard")
    }
}
