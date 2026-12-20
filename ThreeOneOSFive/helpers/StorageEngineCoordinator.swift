//
//  StorageEngineCoordinator.swift
//  ThreeOneOSFive
//
//  Coordinates authenticated direct filesystem access for the supported
//  3105, worse_query, and hotd0g providers.
//

import Foundation
import SwiftUI
import Combine

@MainActor
final class StorageEngineCoordinator: ObservableObject {
    static let shared = StorageEngineCoordinator()

    private init() {}

    func applicationStore() throws -> PatchEngineApplicationStore {
        PatchEngineApplicationStore(backupRoot: try PatchProjectLibrary.backupRootURL())
    }

    func projectApplicationState(_ projectID: UUID) -> PatchApplicationState? {
        do {
            return PatchEngineApplicationStore.reconcile(
                record: try applicationStore().read(projectID),
                journal: DevicePatchService.recordedApplicationState(projectID: projectID),
                legacyProvenance: PatchEngineApplicationStore.hasLegacyAppliedMarker(projectID))
        } catch {
            return .recoveryRequired
        }
    }

    /// Writes or replaces a file using the direct provider selected for the
    /// current OS. No remote tunnel or pairing state is involved.
    func writeFile(data: Data, toPath destinationPath: String) async throws {
        try await withExclusivePatchOperation { operationID in
            try await self.writeFileInOperation(data: data, toPath: destinationPath, operationID: operationID)
        }
    }

    func writeFileInOperation(data: Data, toPath destinationPath: String, operationID: UUID,
        validateAuthorization: @escaping @MainActor @Sendable () throws -> Void = requirePatchTaskActive) async throws {
        let authorization = PatchAuthorizationLease()
        try authorization.check()
        try validateAuthorization()
        try await PatchFilesystemGate.shared.validate(operationID)
        try await AppIntegrityRuntime.shared.requireAllowed(force: true)
        let networkGeneration = try await NetworkAccessGate.shared.requireAllowed()
        try authorization.check()
        try validateAuthorization()
        try Task.checkCancellation()
        try NetworkAccessGate.shared.validateGeneration(networkGeneration)

        let provider = ExploitSupportPolicy.currentAccessProvider
        guard ExploitSupportPolicy.currentStorageMode != .unsupported else {
            throw WorseQueryError.unsupportedOS(AppInfo.osBuild)
        }
        if provider == .worseQuery {
            guard WorseQueryHelper.isScopeSupported(for: destinationPath) else {
                throw WorseQueryError.invalidPath(destinationPath)
            }
            guard WorseQueryHelper.isAvailable else { throw WorseQueryError.appGroupUnavailable }
            log("storage: routing write via on-device WorseQuery provider for \(destinationPath)")
            try await DirectPatchExecutor.run(validation: {
                try authorization.check()
                try validateAuthorization()
                try NetworkAccessGate.shared.validateGeneration(networkGeneration)
            }) {
                try IntegrityCommitBarrier.withCommit {
                    try WorseQueryHelper.writeFile(data: data, to: destinationPath)
                }
            }
            return
        }
        if provider == .hotdog {
            guard HotdogHelper.isScopeSupported(for: destinationPath) else {
                throw HotdogError.unsupportedPath(destinationPath)
            }
            log("storage: routing write via on-device hotd0g provider for \(destinationPath)")
            try await DirectPatchExecutor.run(validation: {
                try authorization.check()
                try validateAuthorization()
                try NetworkAccessGate.shared.validateGeneration(networkGeneration)
            }) {
                try IntegrityCommitBarrier.withCommit {
                    try HotdogHelper.writeFile(data: data, to: destinationPath)
                }
            }
            return
        }

        log("storage: routing write via direct/kernel provider for \(destinationPath)")
        let url = URL(fileURLWithPath: destinationPath)
        try await DirectPatchExecutor.run(validation: {
            try authorization.check()
            try validateAuthorization()
            try NetworkAccessGate.shared.validateGeneration(networkGeneration)
        }) {
            let handle = ContainerStore.grantContainerAccess(destinationPath)
            defer { if handle >= 0 { sandbox_extension_release_handle(handle) } }
            let parent = url.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: parent.path) {
                try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            }
            try IntegrityCommitBarrier.withCommit {
                try data.write(to: url, options: .atomic)
            }
        }
    }

    /// Reads a file from the direct provider selected for the current OS.
    func readFile(atPath path: String) async throws -> Data {
        let provider = ExploitSupportPolicy.currentAccessProvider
        guard ExploitSupportPolicy.currentStorageMode != .unsupported else {
            throw WorseQueryError.unsupportedOS(AppInfo.osBuild)
        }
        if provider == .worseQuery {
            guard WorseQueryHelper.isScopeSupported(for: path) else { throw WorseQueryError.invalidPath(path) }
            guard WorseQueryHelper.isAvailable else { throw WorseQueryError.appGroupUnavailable }
            return try await DirectPatchExecutor.run(validation: {}) {
                try WorseQueryHelper.readFile(at: path)
            }
        }
        if provider == .hotdog {
            guard HotdogHelper.isScopeSupported(for: path) else { throw HotdogError.unsupportedPath(path) }
            return try await DirectPatchExecutor.run(validation: {}) {
                try HotdogHelper.readFile(at: path)
            }
        }
        return try await DirectPatchExecutor.run(validation: {}) {
            let handle = ContainerStore.grantContainerAccess(path)
            defer { if handle >= 0 { sandbox_extension_release_handle(handle) } }
            return try Data(contentsOf: URL(fileURLWithPath: path))
        }
    }

    func deployGamePatch(sourceFile: URL, targetContainerPath: String, destinationRelativePath: String) async throws {
        let fileData = try Data(contentsOf: sourceFile)
        let fullDestination = (targetContainerPath as NSString).appendingPathComponent(destinationRelativePath)
        try await writeFile(data: fileData, toPath: fullDestination)
    }

    func applyPatchProject(_ project: PatchProject) async throws {
        try await withExclusivePatchOperation { operationID in
            try await self.applyPatchProjectInOperation(project, operationID: operationID)
        }
    }

    /// Applies a complete patch project through the journaled direct path.
    func applyPatchProjectInOperation(_ project: PatchProject, operationID: UUID,
        validateAuthorization: @escaping @MainActor @Sendable () throws -> Void = requirePatchTaskActive) async throws {
        let authorization = PatchAuthorizationLease()
        try authorization.check()
        try validateAuthorization()
        try await PatchFilesystemGate.shared.validate(operationID)
        try await AppIntegrityRuntime.shared.requireAllowed(force: true)
        try authorization.check()
        try validateAuthorization()
        try PatchPackageCodec.validate(project)
        guard ExploitSupportPolicy.currentStorageMode != .unsupported else {
            throw WorseQueryError.unsupportedOS(AppInfo.osBuild)
        }

        let roots = try await DevicePatchService.prepareContainers(bundleIDs: project.allBundleIdentifiers)
        let networkGeneration = try await NetworkAccessGate.shared.requireAllowed()
        try authorization.check()
        try validateAuthorization()
        try Task.checkCancellation()
        try NetworkAccessGate.shared.validateGeneration(networkGeneration)
        _ = try await DirectPatchExecutor.run(validation: {
            try authorization.check()
            try validateAuthorization()
            try NetworkAccessGate.shared.validateGeneration(networkGeneration)
        }) {
            try IntegrityCommitBarrier.withCommit {
                try DevicePatchService.apply(project: project, preparedContainers: roots)
            }
        }
    }
}
