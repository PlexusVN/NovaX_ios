import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

private enum DirectCheckError: Error { case failed(String), injected }
private final class IgnoredRemovalFileManager: FileManager, @unchecked Sendable {
    override func removeItem(at URL: URL) throws { }
}

@main struct DirectTransactionProvenanceSelfCheck {
    static var checks = 0
    static func check(_ value: @autoclosure () throws -> Bool, _ label: String) throws {
        guard try value() else { throw DirectCheckError.failed(label) }
        checks += 1
    }

    static func main() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("novax-direct-provenance-" + UUID().uuidString)
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }

        let container = root.appendingPathComponent("container")
        let backup = root.appendingPathComponent("backups")
        try files.createDirectory(at: container.appendingPathComponent("Documents"), withIntermediateDirectories: true)
        let target = container.appendingPathComponent("Documents/file")
        let original = Data("before transaction".utf8)
        let replacement = Data("patched".utf8)
        try original.write(to: target)

        let project = PatchProject(name: "direct", rules: [
            PatchRule(bundleID: "com.fixture.app", relativePath: "Documents/file",
                      replacementFilename: "file", replacementData: replacement)
        ])
        let receipt = try PatchTransaction.apply(project: project, backupRoot: backup,
            engine: .worseQuery, containerResolver: { _ in container })
        let store = PatchEngineApplicationStore(backupRoot: backup)
        let record = try store.read(project.id)!
        try check(record.engine == .worseQuery && record.journalID == receipt.id && record.phase == .applied,
                  "apply binds engine provenance to journal")
        try check(try Data(contentsOf: target) == replacement, "apply writes replacement")

        try PatchTransaction.restore(receipt: receipt, containerResolver: { _ in container })
        try check(try Data(contentsOf: target) == original, "restore returns original bytes")
        try check(try store.read(project.id)?.phase == .restored, "restore commits provenance")

        let reapplied = try PatchTransaction.apply(project: project, backupRoot: backup,
            engine: .worseQuery, containerResolver: { _ in container })
        let sidecar = backup.appendingPathComponent(".engine-applications/\(project.id.uuidString).plist")
        let journalData = try Data(contentsOf: reapplied.journalURL)
        var damaged = try PropertyListSerialization.propertyList(from: journalData, format: nil) as! [String: Any]
        var damagedEngine = damaged["engineRecord"] as! [String: Any]
        damagedEngine["journalID"] = UUID().uuidString
        damaged["engineRecord"] = damagedEngine
        try PropertyListSerialization.data(fromPropertyList: damaged, format: .binary, options: 0)
            .write(to: reapplied.journalURL)
        do {
            _ = try store.read(project.id)
            throw DirectCheckError.failed("wrong embedded journal binding trusted")
        } catch PatchEngineStateError.invalidRecord { checks += 1 }
        try check(try Data(contentsOf: target) == replacement, "invalid provenance never changes target")
        try journalData.write(to: reapplied.journalURL)

        try PatchTransaction.restore(receipt: reapplied, containerResolver: { _ in container })
        let previousSidecar = try Data(contentsOf: sidecar)
        do {
            _ = try PatchTransaction.apply(project: project, backupRoot: backup,
                engine: .worseQuery, containerResolver: { _ in container },
                beforeProvenanceWrite: { throw DirectCheckError.injected })
            throw DirectCheckError.failed("provenance failure ignored")
        } catch DirectCheckError.injected { }
        try check(try Data(contentsOf: target) == original, "pre-commit failure leaves target unchanged")
        try check(try Data(contentsOf: sidecar) == previousSidecar, "pre-commit failure preserves sidecar")

        let removalRoot = root.appendingPathComponent("verified-removal")
        let removalContainer = removalRoot.appendingPathComponent("container")
        try files.createDirectory(at: removalContainer.appendingPathComponent("Documents"), withIntermediateDirectories: true)
        let removalTarget = removalContainer.appendingPathComponent("Documents/introduced")
        let removalProject = PatchProject(name: "removal", rules: [
            PatchRule(bundleID: "com.fixture.removal", relativePath: "Documents/introduced",
                      replacementFilename: "introduced", replacementData: replacement)
        ])
        let removalReceipt = try PatchTransaction.apply(project: removalProject,
            backupRoot: removalRoot.appendingPathComponent("backups"),
            containerResolver: { _ in removalContainer })
        do {
            try PatchTransaction.restore(receipt: removalReceipt, containerResolver: { _ in removalContainer },
                fileManager: IgnoredRemovalFileManager())
            throw DirectCheckError.failed("unverified removal committed")
        } catch PatchPackageError.restoreFailed { checks += 1 }
        try check(try Data(contentsOf: removalTarget) == replacement, "failed removal retains target")
        try PatchTransaction.restore(receipt: removalReceipt, containerResolver: { _ in removalContainer })
        try check(!files.fileExists(atPath: removalTarget.path), "verified restore removes introduced target")

        print("Direct transaction provenance: \(checks) checks passed")
    }
}
