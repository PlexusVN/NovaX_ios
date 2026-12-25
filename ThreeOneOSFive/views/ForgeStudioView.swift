import UserNotifications
import SwiftUI
import WebKit
import UIKit

private final class AimReminder: NSObject, UNUserNotificationCenterDelegate {
    static let shared = AimReminder()
    private let identifier = "novax.aim.off.reminder"

    private var reminderIDs: [String] { [identifier, identifier + ".second"] }

    func prepare() async -> Bool {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        do {
            return try await center.requestAuthorization(options: [.alert, .sound])
        } catch {
            return false
        }
    }

    func cancel() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: reminderIDs)
        center.removeDeliveredNotifications(withIdentifiers: reminderIDs)
    }

    func schedule() async throws {
        let startedAt = Date()
        let content = UNMutableNotificationContent()
        content.title = "NovaX"
        content.body = "Bạn quên tắt Aim? Đã 15 giây kể từ khi kích hoạt."
        content.sound = .default
        let timer = UNTimeIntervalNotificationTrigger(timeInterval: 15, repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: timer)
        try await UNUserNotificationCenter.current().add(request)

        let warning = UNMutableNotificationContent()
        warning.title = "NovaX • Cảnh báo"
        warning.body = "Còn 5 giây đến mốc 25 giây. Hãy tắt Aim ngay để tránh nguy cơ bị khóa tài khoản."
        warning.sound = .default
        let secondTimer = UNTimeIntervalNotificationTrigger(
            timeInterval: max(1, 20 - Date().timeIntervalSince(startedAt)), repeats: false)
        let second = UNNotificationRequest(identifier: reminderIDs[1], content: warning, trigger: secondTimer)
        try await UNUserNotificationCenter.current().add(second)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        if reminderIDs.contains(notification.request.identifier) {
            completionHandler([.banner, .sound, .list])
        } else {
            completionHandler([])
        }
    }
}

enum ForgeModule: String, CaseIterable, Identifiable {
    case aim
    case shader
    case skin
    case chams

    var id: String { rawValue }

    var title: String {
        switch self {
        case .aim: return "AimForge"
        case .shader: return "XrayForge"
        case .skin: return "SkinForge"
        case .chams: return "ChamsForge"
        }
    }

    var subtitle: String {
        switch self {
        case .aim: return "Tùy chỉnh thông số Aim & Anten chuyên sâu"
        case .shader: return "Súng X-Ray 3D & Bom keo tùy chỉnh"
        case .skin: return "Trang phục 3D, hoạt ảnh & nắm đấm"
        case .chams: return "Chams nhân vật 3D"
        }
    }

    var icon: String {
        switch self {
        case .aim: return "scope"
        case .shader: return "square.3.layers.3d"
        case .skin: return "tshirt.fill"
        case .chams: return "person.crop.circle.badge.checkmark"
        }
    }
}

struct ForgeGeneratedPackage {
    let data: Data
    let fileName: String
    let generatedAt: Date
    var needsAimReminder: Bool = false
}

enum ForgeModulePhase {
    case idle
    case generating
    case ready(ForgeGeneratedPackage)
    case applying(ForgeGeneratedPackage)
    case applied(ForgeGeneratedPackage?, PatchTransactionReceipt?)
    case restoring(ForgeGeneratedPackage?, PatchTransactionReceipt?)

    var isBusy: Bool {
        switch self {
        case .generating, .applying, .restoring: return true
        default: return false
        }
    }

    var generatedPackage: ForgeGeneratedPackage? {
        switch self {
        case .ready(let pkg), .applying(let pkg):
            return pkg
        case .applied(let pkg, _), .restoring(let pkg, _):
            return pkg
        case .idle, .generating:
            return nil
        }
    }

    var appliedReceipt: PatchTransactionReceipt? {
        switch self {
        case .applied(_, let receipt), .restoring(_, let receipt):
            return receipt
        default:
            return nil
        }
    }
}

struct ForgeSkinOption: Identifiable, Hashable {
    let id: String
    let name: String
    let isDefault: Bool
    let imageURL: String
}

struct ForgeSkinField: Identifiable {
    let key: String
    let label: String
    let iconURL: String
    let items: [ForgeSkinOption]
    var id: String { key }
}

struct ForgeNamedSkinAsset: Identifiable, Hashable {
    let id: Int
    let name: String
    let img: String
}

struct ForgeGunPreviewItem: Identifiable, Hashable {
    let id: String
    let name: String
    let img: String
}

@MainActor
final class ForgeStudioStore: ObservableObject {
    @Published var phases: [ForgeModule: ForgeModulePhase] = [
        .aim: .idle, .shader: .idle, .skin: .idle, .chams: .idle
    ]
    @Published var errors: [ForgeModule: String] = [:]
    @Published var notices: [ForgeModule: String] = [:]
    @Published var skinFields: [ForgeSkinField] = []
    @Published var skinAnimations: [ForgeNamedSkinAsset] = [
        ForgeNamedSkinAsset(id: 1, name: "Mộng Cảnh", img: "anim/mong-canh.webp"),
        ForgeNamedSkinAsset(id: 2, name: "Thần Ma", img: "anim/than-ma.jpg"),
        ForgeNamedSkinAsset(id: 3, name: "Hỏa Băng", img: "anim/hoa-bang.webp"),
        ForgeNamedSkinAsset(id: 4, name: "Hừng Đông", img: "anim/hung-dong.jpg")
    ]
    @Published var skinFists: [ForgeNamedSkinAsset] = [
        ForgeNamedSkinAsset(id: 1, name: "Chidori", img: "anim/chidori.jpg"),
        ForgeNamedSkinAsset(id: 2, name: "Long Trảo Quyền", img: "anim/long-trao-quyen.jpg"),
        ForgeNamedSkinAsset(id: 3, name: "Kính Đình Quyền", img: "anim/kinh-dinh-quyen.jpg"),
        ForgeNamedSkinAsset(id: 4, name: "Nhất Quyền", img: "anim/nhat-quyen.jpg"),
        ForgeNamedSkinAsset(id: 5, name: "Hỏa Quyền", img: "anim/hoa-quyen.png"),
        ForgeNamedSkinAsset(id: 6, name: "Hắc Ảnh", img: "anim/hac-anh.png"),
        ForgeNamedSkinAsset(id: 7, name: "Thần Sứ Tối Thượng", img: "anim/than-su-toi-thuong.png")
    ]
    @Published var skinGuns: [ForgeGunPreviewItem] = [
        ForgeGunPreviewItem(id: "hac-anh", name: "Hắc Ảnh Thời Không LV7", img: "anim/guns/hac-anh.jpg"),
        ForgeGunPreviewItem(id: "cuong-phong", name: "Cuồng Phong LV7", img: "anim/guns/cuong-phong.jpg"),
        ForgeGunPreviewItem(id: "manh-ho", name: "Mãnh Hổ Oai Hùng LV7", img: "anim/guns/manh-ho.jpg"),
        ForgeGunPreviewItem(id: "hoa-nguc", name: "Hỏa Ngục LV7", img: "anim/guns/hoa-nguc.jpg"),
        ForgeGunPreviewItem(id: "rong-xanh", name: "Rồng Xanh LV7", img: "anim/guns/rong-xanh.jpg"),
        ForgeGunPreviewItem(id: "sat-than", name: "Sát Thần Săn Mộng", img: "anim/guns/sat-than.jpg"),
        ForgeGunPreviewItem(id: "hoa-phuong", name: "Hỏa Phượng Thần Tiễn", img: "anim/guns/hoa-phuong.jpg"),
        ForgeGunPreviewItem(id: "mag7", name: "MAG-7 Chiến Long", img: "anim/guns/mag7.jpg"),
        ForgeGunPreviewItem(id: "m1014", name: "M1014 Huyết Hỏa", img: "anim/guns/m1014.jpg"),
        ForgeGunPreviewItem(id: "mp40", name: "MP40 Tia Chớp Tử Thần", img: "anim/guns/mp40.jpg"),
        ForgeGunPreviewItem(id: "m1887", name: "M1887 Vũ Trụ Hủy Diệt", img: "anim/guns/m1887.jpg"),
        ForgeGunPreviewItem(id: "weapon017", name: "Skin súng 017", img: "anim/guns/weapon017.jpg")
    ]
    @Published var previewBaseURL: String = AppSecurityConfiguration.apiOrigin + "/forge-preview/"
    @Published var isLoadingCatalog = false
    private var persistedReceipts: [ForgeModule: PatchTransactionReceipt] = [:]

    private struct StoredForgeReceipt: Codable {
        let id: UUID
        let projectID: UUID
        let journalPath: String
    }

    init() {
        restorePersistedReceipts()
    }

    private func receiptStorageKey(for module: ForgeModule) -> String {
        "novax.forge.applied.\(module.rawValue)"
    }

    private func restorePersistedReceipts() {
        for module in ForgeModule.allCases {
            guard let data = UserDefaults.standard.data(forKey: receiptStorageKey(for: module)),
                  let stored = try? JSONDecoder().decode(StoredForgeReceipt.self, from: data) else { continue }
            if let live = DevicePatchService.latestReceipt(projectID: stored.projectID) {
                persistedReceipts[module] = live
                phases[module] = .applied(nil, live)
            } else {
                UserDefaults.standard.removeObject(forKey: receiptStorageKey(for: module))
            }
        }
    }

    private func savePersistedReceipt(_ receipt: PatchTransactionReceipt?, for module: ForgeModule) {
        if let receipt {
            persistedReceipts[module] = receipt
            let stored = StoredForgeReceipt(id: receipt.id, projectID: receipt.projectID, journalPath: receipt.journalURL.path)
            if let data = try? JSONEncoder().encode(stored) {
                UserDefaults.standard.set(data, forKey: receiptStorageKey(for: module))
            }
        } else {
            persistedReceipts.removeValue(forKey: module)
            UserDefaults.standard.removeObject(forKey: receiptStorageKey(for: module))
        }
    }

    func phase(for module: ForgeModule) -> ForgeModulePhase {
        phases[module] ?? .idle
    }

    func loadCatalogIfNeeded(auth: AuthManager) async {
        guard skinFields.isEmpty, !isLoadingCatalog else { return }
        isLoadingCatalog = true
        defer { isLoadingCatalog = false }
        do {
            let catalog = try await ProtectedDownloadService.shared.fetchForgeCatalog(auth: auth)
            if let url = catalog["preview_url"] as? String, !url.isEmpty {
                previewBaseURL = url
            }
            if let skin = catalog["skin"] as? [String: Any] {
                if let rawFists = skin["fists"] as? [[String: Any]] {
                    let parsedFists = rawFists.compactMap { item -> ForgeNamedSkinAsset? in
                        guard let id = item["id"] as? Int, id > 0,
                              let name = item["label"] as? String else { return nil }
                        let img = (item["img"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "anim/chidori.jpg"
                        return ForgeNamedSkinAsset(id: id, name: name, img: img)
                    }
                    if !parsedFists.isEmpty { skinFists = parsedFists }
                }
                if let rawAnims = skin["animations"] as? [[String: Any]] {
                    let parsedAnims = rawAnims.compactMap { item -> ForgeNamedSkinAsset? in
                        guard let id = item["id"] as? Int, id > 0,
                              let name = item["label"] as? String else { return nil }
                        let img = (item["img"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "anim/mong-canh.webp"
                        return ForgeNamedSkinAsset(id: id, name: name, img: img)
                    }
                    if !parsedAnims.isEmpty { skinAnimations = parsedAnims }
                }
                if let gunsObj = skin["guns"] as? [String: Any],
                   let rawGuns = gunsObj["items"] as? [[String: Any]] {
                    let parsedGuns = rawGuns.compactMap { item -> ForgeGunPreviewItem? in
                        guard let id = item["id"] as? String,
                              let name = item["name"] as? String,
                              let img = item["img"] as? String else { return nil }
                        return ForgeGunPreviewItem(id: id, name: name, img: img)
                    }
                    if !parsedGuns.isEmpty { skinGuns = parsedGuns }
                }
                if let rawFields = skin["fields"] as? [[String: Any]] {
                    let parsed = parseSkinFields(rawFields)
                    if !parsed.isEmpty {
                        skinFields = parsed
                        return
                    }
                }
            }
        } catch {
            // Fall through to public visual catalog metadata (icons & names only).
        }
        if let url = URL(string: previewBaseURL + "skin-catalog.json") {
            do {
                let req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
                let (data, _) = try await URLSession.shared.data(for: req)
                if let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let rawFields = obj["fields"] as? [[String: Any]] {
                    skinFields = parseSkinFields(rawFields)
                }
            } catch {
                // Retry automatically next time the tab opens.
            }
        }
    }

    private func parseSkinFields(_ rawFields: [[String: Any]]) -> [ForgeSkinField] {
        rawFields.compactMap { entry in
            guard let key = entry["key"] as? String,
                  let label = entry["label"] as? String else { return nil }
            let iconURL = entry["icon_url"] as? String ?? (previewBaseURL + "field/\(key).webp")
            let rawItems = entry["items"] as? [[String: Any]] ?? []
            let items = rawItems.compactMap { item -> ForgeSkinOption? in
                guard let id = item["id"] as? String,
                      let name = item["name"] as? String else { return nil }
                return ForgeSkinOption(
                    id: id,
                    name: name,
                    isDefault: item["def"] as? Bool ?? false,
                    imageURL: item["image_url"] as? String ?? ""
                )
            }
            return ForgeSkinField(key: key, label: label, iconURL: iconURL, items: items)
        }
    }

    func generate(module: ForgeModule, options: [String: Any], auth: AuthManager) async {
        errors[module] = nil
        notices[module] = nil
        phases[module] = .generating
        Haptics.light()
        do {
            let downloaded = try await ProtectedDownloadService.shared.generateForgePatch(
                module: module.rawValue,
                options: options,
                auth: auth
            )
            let pkg = ForgeGeneratedPackage(
                data: downloaded.data,
                fileName: downloaded.fileName,
                generatedAt: Date(),
                needsAimReminder: module == .aim && (options["preset"] as? String) != "goc"
            )
            phases[module] = .ready(pkg)
            notices[module] = "Cấu hình đã sẵn sàng để kích hoạt."
            Haptics.success()
        } catch {
            phases[module] = .idle
            reportForgeFailure(action: "Forge \(module.rawValue) generate", error: error, key: auth.licenseKey)
            errors[module] = sanitizeMessage(error)
            Haptics.error()
        }
    }

    private func resolveForgeContainers(bundleIDs: [String]) async throws -> [String: URL] {
        if ExploitSupportPolicy.currentRequiresDirectPreparation {
            var cached: [String: URL] = [:]
            var missing: [String] = []
            for bundleID in bundleIDs {
                if let path = IOS27ContainerSession.path(for: bundleID),
                   ContainerStore.isApplicationContainerPath(path) {
                    cached[bundleID] = URL(fileURLWithPath: path, isDirectory: true)
                } else {
                    missing.append(bundleID)
                }
            }
            if missing.isEmpty {
                return cached
            }
            if IOS27ContainerPreparation.shared.state != .ready || !IOS27ContainerPreparation.shared.didContinue {
                await IOS27ContainerPreparation.shared.prepareIfNeeded(bundleIDs: missing, force: false)
                if IOS27ContainerPreparation.shared.state == .ready {
                    IOS27ContainerPreparation.shared.enterApplication()
                }
            }
            let prepared = try await DevicePatchService.prepareContainers(bundleIDs: missing)
            for (k, v) in prepared { cached[k] = v }
            return cached
        }
        return try await DevicePatchService.prepareContainers(bundleIDs: bundleIDs)
    }

    @MainActor
    private final class ForgeTimeoutState {
        var settled = false
        var workerTask: Task<Void, Never>?
    }

    @MainActor
    private final class ForgeStageTracker {
        var stage: String
        init(_ stage: String) { self.stage = stage }
    }

    private enum ForgeOperationError: LocalizedError {
        case timedOut(String)
        var errorDescription: String? {
            switch self {
            case .timedOut:
                return "Thao tác quá thời gian phản hồi. Vui lòng thử lại."
            }
        }
    }

    private func withForgeTimeout<T: Sendable>(
        seconds: TimeInterval,
        tracker: ForgeStageTracker,
        operation: @escaping @MainActor @Sendable () async throws -> T
    ) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            let state = ForgeTimeoutState()
            let timerTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(max(1, seconds) * 1_000_000_000))
                guard !state.settled else { return }
                state.settled = true
                state.workerTask?.cancel()
                continuation.resume(throwing: ForgeOperationError.timedOut(tracker.stage))
            }
            state.workerTask = Task { @MainActor in
                do {
                    let result = try await operation()
                    guard !state.settled else { return }
                    state.settled = true
                    timerTask.cancel()
                    continuation.resume(returning: result)
                } catch {
                    guard !state.settled else { return }
                    state.settled = true
                    timerTask.cancel()
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func apply(module: ForgeModule, auth: AuthManager) async {
        guard let pkg = phase(for: module).generatedPackage else { return }
        errors[module] = nil
        notices[module] = nil
        phases[module] = .applying(pkg)
        var canNotify = false
        if pkg.needsAimReminder {
            canNotify = await AimReminder.shared.prepare()
        }
        Haptics.light()
        let tracker = ForgeStageTracker("gate")
        do {
            try await withForgeTimeout(seconds: 50, tracker: tracker) {
                try await withExclusivePatchOperation { operationID in
                    tracker.stage = "integrity_pre"
                    guard auth.authState == .verified else { throw FeaturePatchError.notAuthenticated }
                    let authRevision = auth.authenticationRevision
                    try await AppIntegrityRuntime.shared.requireAllowed(force: true)
                    tracker.stage = "decode"
                    let pkgData = pkg.data
                    let decoded = try await Task.detached(priority: .userInitiated) {
                        try PatchPackageCodec.decode(pkgData, password: nil)
                    }.value

                    tracker.stage = "containers"
                    var roots = try await self.resolveForgeContainers(bundleIDs: decoded.project.allBundleIdentifiers)
                    tracker.stage = "network"
                    let networkGeneration = try await NetworkAccessGate.shared.requireAllowed()
                    tracker.stage = "integrity_post"
                    try await AppIntegrityRuntime.shared.requireAllowed(force: true)
                    try NetworkAccessGate.shared.validateGeneration(networkGeneration)
                    guard auth.authState == .verified, auth.authenticationRevision == authRevision else {
                        throw FeaturePatchError.notAuthenticated
                    }
                    let priorReceipt = self.persistedReceipts[module].flatMap {
                        DevicePatchService.latestReceipt(projectID: $0.projectID)
                    }
                    let project = decoded.project
                    let matchingProjectReceipt = DevicePatchService.latestReceipt(projectID: project.id)
                    var priorReceipts: [PatchTransactionReceipt] = []
                    if let priorReceipt {
                        priorReceipts.append(priorReceipt)
                    }
                    if let matchingProjectReceipt,
                       !priorReceipts.contains(where: { $0.id == matchingProjectReceipt.id && $0.projectID == matchingProjectReceipt.projectID }) {
                        priorReceipts.append(matchingProjectReceipt)
                    }
                    // Resolve containers referenced by any prior receipt of this module so
                    // restoring an older package with different targets never fails with
                    // targetAppUnavailable before rolling it back.
                    let priorBundleIDs = priorReceipts.flatMap {
                        (try? PatchTransaction.requiredBundleIdentifiers(for: $0)) ?? []
                    }
                    let missingPriorBundleIDs = Array(Set(priorBundleIDs).subtracting(roots.keys))
                    if !missingPriorBundleIDs.isEmpty {
                        if let extraRoots = try? await self.resolveForgeContainers(bundleIDs: missingPriorBundleIDs) {
                            for (bundleID, url) in extraRoots where roots[bundleID] == nil {
                                roots[bundleID] = url
                            }
                        }
                    }
                    tracker.stage = "commit"
                    let receipt: PatchTransactionReceipt = try await DirectPatchExecutor.run(validation: {
                        try NetworkAccessGate.shared.validateGeneration(networkGeneration)
                        guard auth.authState == .verified, auth.authenticationRevision == authRevision else {
                            throw FeaturePatchError.notAuthenticated
                        }
                    }) {
                        try IntegrityCommitBarrier.withCommit {
                            for existingReceipt in priorReceipts {
                                do {
                                    try DevicePatchService.restore(receipt: existingReceipt, allowChangedTargets: true, preparedContainers: roots)
                                } catch PatchPackageError.restoreFailed,
                                        PatchPackageError.restoreTargetsChanged,
                                        PatchPackageError.targetAppUnavailable,
                                        is PatchRestoreError,
                                        is PatchEngineStateError {
                                    Self.clearStaleForgeArtifacts(projectID: existingReceipt.projectID, clearLegacyMarkers: false)
                                }
                            }
                            do {
                                return try DevicePatchService.apply(project: project, preparedContainers: roots, allowOverlap: true)
                            } catch PatchPackageError.projectAlreadyApplied,
                                    PatchEngineStateError.recoveryRequired,
                                    PatchEngineStateError.restoreProviderUnavailable {
                                Self.clearStaleForgeArtifacts(projectID: project.id, clearLegacyMarkers: true)
                                return try DevicePatchService.apply(project: project, preparedContainers: roots, allowOverlap: true)
                            }
                        }
                    }
                    tracker.stage = "save_receipt"
                    self.savePersistedReceipt(receipt, for: module)
                    self.phases[module] = .applied(pkg, receipt)
                }
            }
            notices[module] = "Đã kích hoạt cấu hình thành công."
            Haptics.success()
            if module == .aim {
                AimReminder.shared.cancel()
                if pkg.needsAimReminder {
                    if canNotify {
                        do {
                            try await AimReminder.shared.schedule()
                            if case .idle = phase(for: module) { AimReminder.shared.cancel() }
                        } catch {
                            notices[module] = "Aim đã bật nhưng không đặt được lời nhắc."
                        }
                    } else {
                        notices[module] = "Aim đã bật. Cho phép thông báo trong Cài đặt để nhận lời nhắc."
                    }
                }
            }
        } catch {
            if let existing = persistedReceipts[module],
               DevicePatchService.latestReceipt(projectID: existing.projectID) == nil {
                savePersistedReceipt(nil, for: module)
            }
            phases[module] = .ready(pkg)
            reportForgeFailure(action: "Forge \(module.rawValue) apply [\(tracker.stage)]", error: error, key: auth.licenseKey)
            errors[module] = sanitizeMessage(error)
            Haptics.error()
        }
    }

    private nonisolated static func clearStaleForgeArtifacts(projectID: UUID, clearLegacyMarkers: Bool) {
        if let backupRoot = try? PatchProjectLibrary.backupRootURL() {
            let projectBackup = backupRoot.appendingPathComponent(projectID.uuidString, isDirectory: true)
            let sidecar = backupRoot
                .appendingPathComponent(".engine-applications", isDirectory: true)
                .appendingPathComponent("\(projectID.uuidString).plist")
            try? FileManager.default.removeItem(at: projectBackup)
            try? FileManager.default.removeItem(at: sidecar)
        }
        if clearLegacyMarkers {
            let defaults = UserDefaults.standard
            for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("airlift.applied.") {
                defaults.removeObject(forKey: key)
            }
        }
    }

    func restore(module: ForgeModule, auth: AuthManager) async {
        let pkg = phase(for: module).generatedPackage
        let receipt = phase(for: module).appliedReceipt ?? persistedReceipts[module]
        guard let receipt else {
            if case .applied = phase(for: module) {
                phases[module] = pkg.map { .ready($0) } ?? .idle
                notices[module] = "Chọn mục Gốc / Khôi phục gốc rồi bấm Kích hoạt để đưa về mặc định."
            }
            return
        }
        errors[module] = nil
        notices[module] = nil
        phases[module] = .restoring(pkg, receipt)
        Haptics.light()
        let tracker = ForgeStageTracker("gate")
        do {
            try await withForgeTimeout(seconds: 50, tracker: tracker) {
                try await withExclusivePatchOperation { _ in
                    tracker.stage = "integrity"
                    try await AppIntegrityRuntime.shared.requireAllowed(force: true)
                    tracker.stage = "containers"
                    let bundleIDs = try PatchTransaction.requiredBundleIdentifiers(for: receipt)
                    let roots = try await self.resolveForgeContainers(bundleIDs: bundleIDs)
                    tracker.stage = "restore_commit"
                    try await DirectPatchExecutor.run(requiresNetwork: false, validation: {}) {
                        try IntegrityCommitBarrier.withCommit {
                            try DevicePatchService.restore(receipt: receipt, allowChangedTargets: true, preparedContainers: roots)
                        }
                    }
                }
            }
            savePersistedReceipt(nil, for: module)
            if module == .aim { AimReminder.shared.cancel() }
            phases[module] = pkg.map { .ready($0) } ?? .idle
            notices[module] = "Đã đưa về trạng thái mặc định."
            Haptics.success()
        } catch {
            phases[module] = .applied(pkg, receipt)
            reportForgeFailure(action: "Forge \(module.rawValue) restore [\(tracker.stage)]", error: error, key: auth.licenseKey)
            errors[module] = sanitizeMessage(error)
            Haptics.error()
        }
    }

    private func reportForgeFailure(action: String, error: Error, key: String) {
        let detail = "\(String(reflecting: type(of: error))): \(error.localizedDescription)"
        let env = "provider=\(ExploitSupportPolicy.currentEffectiveAccessProvider) storage=\(ExploitSupportPolicy.currentEffectiveStorageMode) os=\(AppInfo.osVersion) (\(AppInfo.osBuild))"
        log("forge: \(action) failed — \(detail) [\(env)]")
        ClientErrorReporter.shared.report(
            key: key,
            action: action,
            message: error.localizedDescription,
            fullLog: "\(action)\n\(detail)\n\(env)\n\(String(reflecting: error))"
        )
    }

    private func sanitizeMessage(_ error: Error) -> String {
        var text = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            return "Không thể hoàn tất thiết lập lúc này. Vui lòng thử lại."
        }
        let replacements: [(String, String)] = [
            ("\\.3105", "gói"),
            ("\\bpatch(es|ed|ing)?\\b", "cấu hình"),
            ("\\brestore(d|ing)?\\b", "khôi phục"),
            ("\\bfiles?\\b", "dữ liệu"),
            ("\\bplist\\b", "cấu trúc"),
            ("bản vá", "cấu hình")
        ]
        for (pattern, replacement) in replacements {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: [.regularExpression, .caseInsensitive])
        }
        return text
    }
}

// MARK: - Live 60 FPS Three.js 3D Preview WebView (Shader / Chams / Skin)

private struct Forge3DPreviewWebView: UIViewRepresentable {
    let baseURL: String
    let viewKind: String
    let payloadJSON: String

    private static let previewCacheGenKey = "forge.preview.cache.gen"
    private static let previewCacheGen = "7.019"

    final class Coordinator: NSObject, WKNavigationDelegate {
        var loaded = false
        var lastPayload = ""
        var loadedBaseURL = ""

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            loaded = true
            if !lastPayload.isEmpty {
                webView.evaluateJavaScript("window.updateForgePreview && window.updateForgePreview(\(lastPayload));", completionHandler: nil)
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    private func previewURL() -> URL? {
        let separator = baseURL.contains("?") ? "&" : "?"
        return URL(string: "\(baseURL)\(separator)view=\(viewKind)&v=7")
    }

    private func loadPreview(_ webView: WKWebView, into coordinator: Coordinator) {
        coordinator.loaded = false
        coordinator.loadedBaseURL = baseURL
        guard let url = previewURL() else { return }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        if UserDefaults.standard.string(forKey: Self.previewCacheGenKey) != Self.previewCacheGen {
            let cacheTypes: Set<String> = [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache]
            WKWebsiteDataStore.default().removeData(ofTypes: cacheTypes, modifiedSince: .distantPast) { [weak webView, weak coordinator] in
                guard let webView = webView, let coordinator = coordinator,
                      webView.navigationDelegate === coordinator,
                      coordinator.loadedBaseURL == baseURL else { return }
                UserDefaults.standard.set(Self.previewCacheGen, forKey: Self.previewCacheGenKey)
                webView.load(request)
            }
        } else {
            webView.load(request)
        }
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = UIColor(Color(hex: 0x071022))
        view.scrollView.isScrollEnabled = false
        context.coordinator.lastPayload = payloadJSON
        loadPreview(view, into: context.coordinator)
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if context.coordinator.loadedBaseURL != baseURL {
            context.coordinator.lastPayload = payloadJSON
            loadPreview(uiView, into: context.coordinator)
            return
        }
        guard context.coordinator.lastPayload != payloadJSON else { return }
        context.coordinator.lastPayload = payloadJSON
        if context.coordinator.loaded {
            uiView.evaluateJavaScript("window.updateForgePreview && window.updateForgePreview(\(payloadJSON));", completionHandler: nil)
        }
    }
}

// MARK: - Shared Action Bar (Tạo Patch -> Apply / Restore + Nút vòng tròn tạo lại)

private struct ForgeActionBar: View {
    let module: ForgeModule
    @ObservedObject var store: ForgeStudioStore
    let onGenerate: () -> Void
    let onApply: () -> Void
    let onRestore: () -> Void

    private var phase: ForgeModulePhase { store.phase(for: module) }

    private var usageWarning: String? {
        switch module {
        case .aim:
            return "Sử dụng cách log 40%\nChờ game tải đến 40% → Kích hoạt Aim → Vào sảnh game → Tắt Aim."
        case .shader, .chams:
            return "Có nguy cơ bị khóa tài khoản.\nBật trước khi vào game."
        default:
            return nil
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            if let err = store.errors[module] {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(AppTheme.statusError)
                    Text(err)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(AppTheme.statusError)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(11)
                .background(AppTheme.statusError.opacity(0.12))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AppTheme.statusError.opacity(0.35), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else if let note = store.notices[module] {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(AppTheme.statusSuccess)
                    Text(note)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(AppTheme.gamingText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(11)
                .background(AppTheme.statusSuccess.opacity(0.12))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AppTheme.statusSuccess.opacity(0.35), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            if let warning = usageWarning {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .accessibilityHidden(true)
                    Text(warning)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundColor(Color(hex: 0xFFD166))
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color(hex: 0xFFD166).opacity(0.28), lineWidth: 0.9))
                .allowsHitTesting(false)
            }

            HStack(spacing: 10) {
                switch phase {
                case .idle:
                    Button(action: onGenerate) {
                        HStack(spacing: 8) {
                            Image(systemName: "sparkles")
                            Text("Khởi tạo cấu hình")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(AppTheme.gamingAccentGradient)
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.white.opacity(0.2), lineWidth: 0.8))
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .shadow(color: AppTheme.gamingBlue.opacity(0.35), radius: 14, x: 0, y: 6)
                    }
                    .buttonStyle(GamingPressButtonStyle(scale: 0.98))

                case .generating:
                    HStack(spacing: 10) {
                        ProgressView().tint(.white)
                        Text("Đang đồng bộ cấu hình...")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundColor(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(AppTheme.gamingSurface)
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppTheme.gamingBorderGradient, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                case .ready:
                    Button(action: onApply) {
                        HStack(spacing: 8) {
                            Image(systemName: "bolt.fill")
                            Text("Kích hoạt")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(AppTheme.gamingAccentGradient)
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.white.opacity(0.2), lineWidth: 0.8))
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .shadow(color: AppTheme.gamingBlue.opacity(0.35), radius: 14, x: 0, y: 6)
                    }
                    .buttonStyle(GamingPressButtonStyle(scale: 0.98))

                    regenerateCircleButton

                case .applying:
                    HStack(spacing: 10) {
                        ProgressView().tint(.white)
                        Text("Đang kích hoạt...")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundColor(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(AppTheme.gamingBlue.opacity(0.65))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                case .applied:
                    Button(action: onRestore) {
                        HStack(spacing: 8) {
                            Image(systemName: "power")
                            Text("Tắt kích hoạt")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(LinearGradient(colors: [Color(hex: 0xFB7185), Color(hex: 0xE11D48)], startPoint: .leading, endPoint: .trailing))
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .shadow(color: Color(hex: 0xFB7185).opacity(0.32), radius: 12, x: 0, y: 5)
                    }
                    .buttonStyle(GamingPressButtonStyle(scale: 0.98))

                    regenerateCircleButton

                case .restoring:
                    HStack(spacing: 10) {
                        ProgressView().tint(.white)
                        Text("Đang đưa về mặc định...")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundColor(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(AppTheme.statusError.opacity(0.65))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
        }
    }

    private var regenerateCircleButton: some View {
        Button(action: onGenerate) {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(AppTheme.gamingBlueBright)
                .frame(width: 50, height: 50)
                .background(AppTheme.gamingSurface)
                .overlay(Circle().stroke(AppTheme.gamingBorderGradient, lineWidth: 1.2))
                .clipShape(Circle())
        }
        .accessibilityLabel("Làm mới cấu hình")
        .buttonStyle(GamingPressButtonStyle(scale: 0.94))
    }
}

// MARK: - Studio Header & Helpers

private struct ForgeTabHeader: View {
    let module: ForgeModule
    @Binding var showSettings: Bool

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(module.title)
                        .font(.system(size: 26, weight: .heavy, design: .rounded))
                        .foregroundStyle(AppTheme.gamingAccentGradient)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(AppTheme.statusSuccess)
                            .frame(width: 6, height: 6)
                        Text("Đang hoạt động")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(AppTheme.gamingTextSecondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(AppTheme.gamingSurface.opacity(0.9))
                    .overlay(Capsule().stroke(AppTheme.gamingBorder, lineWidth: 0.8))
                    .clipShape(Capsule())
                }
                Text(module.subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.gamingTextSecondary)
            }
            Spacer()
            Button {
                Haptics.light()
                showSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(AppTheme.gamingBlueBright)
                    .frame(width: 38, height: 38)
                    .background(AppTheme.gamingSurface)
                    .overlay(Circle().stroke(AppTheme.gamingBlueBright.opacity(0.35), lineWidth: 1))
                    .clipShape(Circle())
            }
        }
    }
}

private func forgeGlassCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
    content()
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(AppTheme.gamingSurface.opacity(0.92))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(AppTheme.gamingBorderGradient, lineWidth: 1)
                )
        )
        .shadow(color: Color.black.opacity(0.36), radius: 18, x: 0, y: 8)
}

private extension Color {
    func toHexString() -> String {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(round(r * 255)), Int(round(g * 255)), Int(round(b * 255)))
    }

    static func randomVibrant() -> Color {
        Color(hue: Double.random(in: 0...1), saturation: 0.9, brightness: 0.95)
    }
}

// MARK: - 1. AimForge Tab (Character Silhouette + Vertical Step Slider + Anten Toggle & Strength)

private struct AimCharacterFigure: View {
    let variant: String
    let antenEnabled: Bool
    let antenLevel: Int

    var body: some View {
        Canvas { ctx, size in
            let scale = min(size.width / 170.0, size.height / 250.0)
            let ox = (size.width - 160 * scale) / 2
            let oy = (size.height - 245 * scale) / 2
            ctx.translateBy(x: ox, y: oy)
            ctx.scaleBy(x: scale, y: scale)

            // Ambient aura behind figure
            let haloRect = CGRect(x: 24, y: 8, width: 112, height: 228)
            ctx.fill(Path(ellipseIn: haloRect), with: .color(Color.white.opacity(0.035)))

            // Magic x4 outer field
            if variant == "magic" {
                let magicRect = CGRect(x: 8, y: 4, width: 144, height: 236)
                let magicPath = Path(roundedRect: magicRect, cornerRadius: 56)
                ctx.fill(magicPath, with: .color(Color(hex: 0xFB7185).opacity(0.14)))
                ctx.stroke(magicPath, with: .color(Color(hex: 0xFB7185).opacity(0.75)), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            }

            // Base silhouette parts
            let headRect = CGRect(x: 61, y: 18, width: 38, height: 45)
            let neckRect = CGRect(x: 72, y: 58, width: 16, height: 15)
            let torsoRect = CGRect(x: 56, y: 72, width: 48, height: 84)
            let leftArm = Path { p in p.move(to: CGPoint(x: 56, y: 80)); p.addQuadCurve(to: CGPoint(x: 42, y: 148), control: CGPoint(x: 44, y: 112)) }
            let rightArm = Path { p in p.move(to: CGPoint(x: 104, y: 80)); p.addQuadCurve(to: CGPoint(x: 118, y: 148), control: CGPoint(x: 116, y: 112)) }
            let leftLeg = Path { p in p.move(to: CGPoint(x: 69, y: 154)); p.addLine(to: CGPoint(x: 64, y: 228)) }
            let rightLeg = Path { p in p.move(to: CGPoint(x: 91, y: 154)); p.addLine(to: CGPoint(x: 96, y: 228)) }

            let fillCol = Color.white.opacity(0.10)
            let strokeCol = Color.white.opacity(0.32)
            ctx.fill(Path(ellipseIn: headRect), with: .color(fillCol))
            ctx.fill(Path(roundedRect: neckRect, cornerRadius: 4), with: .color(fillCol))
            ctx.fill(Path(roundedRect: torsoRect, cornerRadius: 16), with: .color(fillCol))
            ctx.stroke(leftArm, with: .color(strokeCol), style: StrokeStyle(lineWidth: 11, lineCap: .round))
            ctx.stroke(rightArm, with: .color(strokeCol), style: StrokeStyle(lineWidth: 11, lineCap: .round))
            ctx.stroke(leftLeg, with: .color(strokeCol), style: StrokeStyle(lineWidth: 13, lineCap: .round))
            ctx.stroke(rightLeg, with: .color(strokeCol), style: StrokeStyle(lineWidth: 13, lineCap: .round))

            // Dynamic Hitbox Highlighting per Aim step
            let hitFill = Color(hex: 0xFF3B4E).opacity(0.34)
            let hitStroke = Color(hex: 0xFF4D5E)
            if variant == "drag" {
                let r = CGRect(x: 52, y: 10, width: 56, height: 60)
                ctx.fill(Path(ellipseIn: r), with: .color(hitFill))
                ctx.stroke(Path(ellipseIn: r), with: .color(hitStroke), lineWidth: 2)
            } else if variant == "check" {
                let r = CGRect(x: 58, y: 15, width: 44, height: 50)
                ctx.fill(Path(ellipseIn: r), with: .color(hitFill))
                ctx.stroke(Path(ellipseIn: r), with: .color(hitStroke), lineWidth: 2)
            } else if variant == "aimlock" {
                let r = CGRect(x: 58, y: 15, width: 44, height: 50)
                ctx.fill(Path(ellipseIn: r), with: .color(hitFill))
                ctx.stroke(Path(ellipseIn: r), with: .color(hitStroke), lineWidth: 1.8)
                let chest = CGRect(x: 64, y: 68, width: 32, height: 34)
                ctx.fill(Path(roundedRect: chest, cornerRadius: 10), with: .color(hitFill))
                ctx.stroke(Path(roundedRect: chest, cornerRadius: 10), with: .color(hitStroke), lineWidth: 1.6)
            } else if variant == "belly" {
                let r = CGRect(x: 59, y: 104, width: 42, height: 36)
                ctx.fill(Path(ellipseIn: r), with: .color(hitFill))
                ctx.stroke(Path(ellipseIn: r), with: .color(hitStroke), lineWidth: 2)
            }

            // Crisp contour over body
            ctx.stroke(Path(ellipseIn: headRect), with: .color(Color.white.opacity(0.45)), lineWidth: 1.2)
            ctx.stroke(Path(roundedRect: torsoRect, cornerRadius: 16), with: .color(Color.white.opacity(0.38)), lineWidth: 1.2)

            // Anten beam when enabled
            if antenEnabled {
                let t = CGFloat(max(0, min(3, antenLevel - 0x40))) / 3.0
                let tipX: CGFloat = 136 + 16 * t
                let tipY: CGFloat = 78 - 64 * t
                let beamWidth: CGFloat = 3.5 + 3.5 * t
                let beam = Path { p in
                    p.move(to: CGPoint(x: 118, y: 148))
                    p.addLine(to: CGPoint(x: tipX, y: tipY))
                }
                ctx.stroke(beam, with: .color(Color(hex: 0x38BDF8)), style: StrokeStyle(lineWidth: beamWidth, lineCap: .round))
                let dotR: CGFloat = 3.5 + 2.5 * t
                ctx.fill(Path(ellipseIn: CGRect(x: tipX - dotR, y: tipY - dotR, width: dotR * 2, height: dotR * 2)), with: .color(Color(hex: 0x38BDF8)))
            }
        }
    }
}

struct AimForgeTabView: View {
    @EnvironmentObject private var authManager: AuthManager
    @ObservedObject var store: ForgeStudioStore
    @Binding var showSettings: Bool

    @State private var selectedIndex: Int = 1 // Default: CÂN CHECK (80%)
    @State private var antenEnabled: Bool = false
    @State private var antenLevel: Int = 0x43 // rất mạnh

    private let variants: [(id: String, label: String, pct: Int, bytes: Int)] = [
        ("drag", "DRAG", 100, 85),
        ("check", "CÂN CHECK", 80, 86),
        ("aimlock", "AIMLOCK", 60, 100),
        ("belly", "BELLY", 40, 91),
        ("magic", "MAGIC", 20, 81),
        ("goc", "GỐC", 0, 0)
    ]

    private let antenLevels: [(value: Int, label: String, mult: String)] = [
        (0x40, "nhẹ", "×4"),
        (0x41, "vừa", "×16"),
        (0x42, "mạnh", "×64"),
        (0x43, "rất mạnh", "×256")
    ]

    private var currentVariant: (id: String, label: String, pct: Int, bytes: Int) {
        variants[max(0, min(variants.count - 1, selectedIndex))]
    }

    private var aimPreviewPayloadJSON: String {
        let dict: [String: Any] = [
            "mode": currentVariant.id,
            "preset": currentVariant.id,
            "anten": currentVariant.id != "goc" && antenEnabled,
            "anten_level": antenLevel,
            "compact": true
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let str = String(data: data, encoding: .utf8) else {
            return "{\"mode\":\"check\",\"preset\":\"check\",\"anten\":false,\"anten_level\":67,\"compact\":true}"
        }
        return str
    }

    private func selectVariant(_ index: Int, animated: Bool = false) {
        guard variants.indices.contains(index), selectedIndex != index else { return }
        let applySelection = {
            if variants[index].id == "goc" {
                antenEnabled = false
            }
            selectedIndex = index
        }
        if animated {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.8), applySelection)
        } else {
            applySelection()
        }
        Haptics.selection()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                ForgeTabHeader(module: .aim, showSettings: $showSettings)

                // Interactive Silhouette + Vertical Step Slider Card
                forgeGlassCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("CHỌN CẤU HÌNH")
                            .font(.system(size: 11, weight: .bold))
                            .tracking(1.4)
                            .foregroundColor(AppTheme.gamingTextSecondary)

                        HStack(spacing: 10) {
                            // Left: Live 3D Character Aim Hitbox Preview + active variant name
                            VStack(spacing: 8) {
                                Forge3DPreviewWebView(
                                    baseURL: store.previewBaseURL,
                                    viewKind: "aim",
                                    payloadJSON: aimPreviewPayloadJSON
                                )
                                .frame(width: 132, height: 210)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .stroke(AppTheme.gamingBorderGradient, lineWidth: 1)
                                )
                                .shadow(color: Color.black.opacity(0.32), radius: 10, x: 0, y: 4)

                                Text(currentVariant.label)
                                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                                    .foregroundColor(.white)
                            }
                            .frame(width: 134)

                            // Middle: Vertical Track Slider + Right: 6 Step Labels
                            HStack(spacing: 8) {
                                GeometryReader { geo in
                                    let trackHeight = max(1, geo.size.height - 20)
                                    let fraction = CGFloat(selectedIndex) / CGFloat(variants.count - 1)
                                    let thumbY = 10 + fraction * trackHeight

                                    ZStack(alignment: .top) {
                                        Capsule()
                                            .fill(Color.white.opacity(0.14))
                                            .frame(width: 4)
                                            .padding(.vertical, 10)
                                        Capsule()
                                            .fill(AppTheme.gamingAccentGradient)
                                            .frame(width: 4, height: max(4, trackHeight - (thumbY - 10)))
                                            .offset(y: thumbY)
                                        Circle()
                                            .fill(Color.white)
                                            .frame(width: 14, height: 14)
                                            .shadow(color: AppTheme.gamingBlueBright.opacity(0.8), radius: 6)
                                            .offset(y: thumbY - 7)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .contentShape(Rectangle())
                                    .gesture(
                                        DragGesture(minimumDistance: 0)
                                            .onChanged { value in
                                                let clamped = max(0, min(trackHeight, value.location.y - 10))
                                                let idx = Int(round((clamped / trackHeight) * CGFloat(variants.count - 1)))
                                                selectVariant(idx)
                                            }
                                    )
                                }
                                .frame(width: 22, height: 210)

                                VStack(spacing: 4) {
                                    ForEach(Array(variants.enumerated()), id: \.offset) { idx, item in
                                        let active = idx == selectedIndex
                                        Button {
                                            selectVariant(idx, animated: true)
                                        } label: {
                                            HStack {
                                                Text(item.label)
                                                    .font(.system(size: 12.5, weight: active ? .bold : .medium, design: .rounded))
                                                    .foregroundColor(active ? .white : AppTheme.gamingTextSecondary)
                                                Spacer()
                                                Text("\(item.pct)%")
                                                    .font(.system(size: 11.5, weight: active ? .bold : .regular, design: .monospaced))
                                                    .foregroundColor(active ? AppTheme.gamingBlueBright : AppTheme.gamingTextSecondary.opacity(0.75))
                                            }
                                            .padding(.horizontal, 10)
                                            .frame(height: 31)
                                            .background(active ? Color.white.opacity(0.11) : Color.clear)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                                    .stroke(active ? AppTheme.gamingBlueBright.opacity(0.45) : Color.clear, lineWidth: 1)
                                            )
                                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }

                        Text("Kéo lên / xuống trên thanh hoặc bấm trực tiếp từng nấc.")
                            .font(.system(size: 11))
                            .foregroundColor(AppTheme.gamingTextSecondary.opacity(0.8))
                    }
                }

                // Anten (định vị) Card
                forgeGlassCard {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Anten (định vị)")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundColor(.white)
                            Text("Thay đổi kích thước từ thấp đến cao.")
                                .font(.system(size: 12))
                                .foregroundColor(AppTheme.gamingTextSecondary)
                        }

                        Toggle(isOn: $antenEnabled.animation(.spring(response: 0.25, dampingFraction: 0.85))) {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(antenEnabled ? AppTheme.statusSuccess : AppTheme.statusError)
                                    .frame(width: 8, height: 8)
                                Text("Bật anten")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.white)
                                Text(currentVariant.id == "goc" ? "khóa ở Gốc" : (antenEnabled ? "đang bật" : "đang tắt"))
                                    .font(.system(size: 12.5))
                                    .foregroundColor(AppTheme.gamingTextSecondary)
                            }
                        }
                        .disabled(currentVariant.id == "goc")
                        .tint(AppTheme.gamingBlue)

                        HStack(spacing: 6) {
                            ForEach(antenLevels, id: \.value) { lvl in
                                let picked = antenLevel == lvl.value
                                Button {
                                    Haptics.selection()
                                    antenLevel = lvl.value
                                } label: {
                                    Text(lvl.label)
                                        .font(.system(size: 12, weight: picked ? .bold : .medium, design: .rounded))
                                        .foregroundColor(picked ? .white : AppTheme.gamingTextSecondary)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 36)
                                        .background(picked ? (antenEnabled ? AppTheme.gamingBlue : Color.white.opacity(0.18)) : Color.clear)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(4)
                        .background(Color(hex: 0x050B18))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(AppTheme.gamingBorder, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .opacity(antenEnabled ? 1.0 : 0.55)
                        .disabled(currentVariant.id == "goc")
                    }
                }

                // Kết quả Telemetry Card
                forgeGlassCard {
                    HStack {
                        VStack(spacing: 4) {
                            Text("\(currentVariant.bytes + (antenEnabled ? 2 : 0))")
                                .font(.system(size: 20, weight: .heavy, design: .rounded))
                                .foregroundColor(.white)
                            Text("mức tinh chỉnh")
                                .font(.system(size: 11))
                                .foregroundColor(AppTheme.gamingTextSecondary)
                        }
                        .frame(maxWidth: .infinity)

                        Rectangle().fill(AppTheme.gamingBorder).frame(width: 1, height: 32)

                        VStack(spacing: 4) {
                            let mult = antenLevels.first(where: { $0.value == antenLevel })?.mult ?? "×256"
                            Text(antenEnabled ? "2 (\(mult))" : "—")
                                .font(.system(size: 20, weight: .heavy, design: .rounded))
                                .foregroundColor(antenEnabled ? AppTheme.gamingBlueBright : AppTheme.gamingTextSecondary)
                            Text("tín hiệu anten")
                                .font(.system(size: 11))
                                .foregroundColor(AppTheme.gamingTextSecondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }

                ForgeActionBar(
                    module: .aim,
                    store: store,
                    onGenerate: {
                        let opts: [String: Any] = [
                            "preset": currentVariant.id,
                            "anten": currentVariant.id != "goc" && antenEnabled,
                            "anten_level": antenLevel
                        ]
                        Task { await store.generate(module: .aim, options: opts, auth: authManager) }
                    },
                    onApply: { Task { await store.apply(module: .aim, auth: authManager) } },
                    onRestore: { Task { await store.restore(module: .aim, auth: authManager) } }
                )
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 120)
        }
    }
}

// MARK: - Shared Scan & 7-Color Helpers

private struct ScanColorPreset: Identifiable {
    let id: String
    let label: String
    let tint: UInt32
    let rim: UInt32
    let scan: UInt32
}

private let sharedScanPresets: [ScanColorPreset] = [
    ScanColorPreset(id: "cyber", label: "CYBER XANH", tint: 0x00FF8A, rim: 0x00E5FF, scan: 0xFFFFFF),
    ScanColorPreset(id: "tim", label: "TÍM NEON", tint: 0xB02BFF, rim: 0xFF2BD6, scan: 0xE6D6FF),
    ScanColorPreset(id: "do", label: "ĐỎ LỬA", tint: 0xFF2B1A, rim: 0xFF8A00, scan: 0xFFF2B0),
    ScanColorPreset(id: "bang", label: "BĂNG GIÁ", tint: 0x9FE8FF, rim: 0xFFFFFF, scan: 0x7FFFE0)
]

private func cosineBandsGradient(bands: Int) -> LinearGradient {
    let rawCount = max(2, min(40, bands * 7))
    var stops: [Gradient.Stop] = []
    stops.reserveCapacity(rawCount * 2)
    for i in 0..<rawCount {
        let t = floor((Double(i) / Double(rawCount)) * 7.0) / 7.0
        let r = 0.5 + 0.5 * cos(2.0 * Double.pi * (t + 0.0))
        let g = 0.5 + 0.5 * cos(2.0 * Double.pi * (t + 1.0 / 3.0))
        let b = 0.5 + 0.5 * cos(2.0 * Double.pi * (t + 2.0 / 3.0))
        let col = Color(red: max(0, min(1, r)), green: max(0, min(1, g)), blue: max(0, min(1, b)))
        let p0 = Double(i) / Double(rawCount)
        let p1 = Double(i + 1) / Double(rawCount)
        stops.append(.init(color: col, location: p0))
        stops.append(.init(color: col, location: p1))
    }
    return LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing)
}

private func forgeColorRow(title: String, color: Binding<Color>, onChange: (() -> Void)? = nil) -> some View {
    HStack {
        Text(title)
            .font(.system(size: 13.5, weight: .medium))
            .foregroundColor(AppTheme.gamingText)
        Spacer()
        Text(color.wrappedValue.toHexString())
            .font(.system(size: 12, weight: .medium, design: .monospaced))
            .foregroundColor(AppTheme.gamingTextSecondary)
        ColorPicker("", selection: Binding(
            get: { color.wrappedValue },
            set: { newVal in
                color.wrappedValue = newVal
                onChange?()
            }
        ), supportsOpacity: false)
        .labelsHidden()
    }
}

private func forgeSliderRow(title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, format: String, onChange: (() -> Void)? = nil) -> some View {
    VStack(spacing: 6) {
        HStack {
            Text(title)
                .font(.system(size: 13))
                .foregroundColor(AppTheme.gamingTextSecondary)
            Spacer()
            Text(String(format: format, value.wrappedValue))
                .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                .foregroundColor(AppTheme.gamingBlueBright)
        }
        Slider(value: Binding(
            get: { value.wrappedValue },
            set: { newVal in
                value.wrappedValue = newVal
                onChange?()
            }
        ), in: range, step: step)
        .tint(AppTheme.gamingBlueBright)
    }
}

private func forgeStatItem(value: String, label: String) -> some View {
    VStack(spacing: 2) {
        Text(value)
            .font(.system(size: 18, weight: .heavy, design: .rounded))
            .foregroundColor(.white)
        Text(label)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundColor(AppTheme.gamingTextSecondary)
    }
    .frame(maxWidth: .infinity)
}

// MARK: - 2. XrayForge (Shader) Tab with Live 3D Gun & Gloo Wall

struct ShaderForgeTabView: View {
    @EnvironmentObject private var authManager: AuthManager
    @ObservedObject var store: ForgeStudioStore
    @Binding var showSettings: Bool

    @State private var mode = "single"
    @State private var activePreset = "den-vang"
    @State private var xrayColor = Color(hex: 0x000000)
    @State private var outlineColor = Color(hex: 0xFEFB41)
    @State private var decalColor = Color(hex: 0x0000FF)
    @State private var outlineWidth: Double = 4.0
    @State private var decalAlpha: Double = 1.0

    // SCAN (Hologram) states
    @State private var scanPreset = "cyber"
    @State private var scanTint = Color(hex: 0x00FF8A)
    @State private var scanRim = Color(hex: 0x00E5FF)
    @State private var scanColor = Color(hex: 0xFFFFFF)
    @State private var scanLineX: Double = 100
    @State private var scanLineY: Double = 100
    @State private var scanThickness: Double = 50
    @State private var scanSpeed: Double = 1.0
    @State private var scanGlitch: Double = 0.5

    // 7 MÀU (Rainbow) states
    @State private var sevenBands: Double = 10
    @State private var sevenSpeed: Double = 3.0
    @State private var sevenRim = Color(hex: 0x000000)

    private let modes: [(id: String, label: String)] = [
        ("single", "1 MÀU"),
        ("scan", "SCAN"),
        ("seven", "7 MÀU"),
        ("restore", "GỐC")
    ]

    private let presets: [(id: String, label: String, xray: UInt32, outline: UInt32, decal: UInt32)] = [
        ("den-vang", "ĐEN VÀNG", 0x000000, 0xFEFB41, 0x0000FF),
        ("tim-vang", "TÍM VÀNG", 0xBE38F3, 0xFEFB41, 0x0000FF),
        ("trang-xanh", "TRẮNG XANH", 0x01C7FC, 0xFFFFFF, 0x0000FF)
    ]

    private var previewPayloadJSON: String {
        var obj: [String: Any] = [
            "mode": mode,
            "xray": xrayColor.toHexString(),
            "outline": outlineColor.toHexString(),
            "decal": decalColor.toHexString(),
            "alpha": decalAlpha,
            "width": outlineWidth,
            "tint": scanTint.toHexString(),
            "scanColor": scanColor.toHexString(),
            "lineX": scanLineX,
            "lineY": scanLineY,
            "thickness": scanThickness,
            "speed": scanSpeed,
            "glitch": scanGlitch,
            "bands": sevenBands,
            "bandSpeed": sevenSpeed
        ]
        obj["rim"] = (mode == "seven" ? sevenRim : scanRim).toHexString()
        if let data = try? JSONSerialization.data(withJSONObject: obj),
           let str = String(data: data, encoding: .utf8) {
            return str
        }
        return "{\"mode\":\"\(mode)\"}"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                ForgeTabHeader(module: .shader, showSettings: $showSettings)

                // Modern Mode Segmented Bar
                HStack(spacing: 4) {
                    ForEach(modes, id: \.id) { m in
                        let selected = mode == m.id
                        Button {
                            Haptics.selection()
                            mode = m.id
                        } label: {
                            Text(m.label)
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .foregroundColor(selected ? Color(hex: 0x030712) : AppTheme.gamingTextSecondary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 36)
                                .background(selected ? Color.white : Color.clear)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(4)
                .background(AppTheme.gamingSurface)
                .overlay(Capsule().stroke(AppTheme.gamingBorder, lineWidth: 1))
                .clipShape(Capsule())

                // Live 3D Rotatable Gun + Gloo Wall Preview
                Forge3DPreviewWebView(baseURL: store.previewBaseURL, viewKind: "shader", payloadJSON: previewPayloadJSON)
                    .frame(height: 225)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(AppTheme.gamingBorderGradient, lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.4), radius: 18, x: 0, y: 8)

                if mode == "single" {
                    // Color Presets
                    forgeGlassCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Bản màu")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundColor(.white)

                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8)], spacing: 8) {
                                ForEach(presets, id: \.id) { p in
                                    let active = activePreset == p.id
                                    Button {
                                        Haptics.selection()
                                        activePreset = p.id
                                        xrayColor = Color(hex: p.xray)
                                        outlineColor = Color(hex: p.outline)
                                        decalColor = Color(hex: p.decal)
                                    } label: {
                                        HStack(spacing: 6) {
                                            RoundedRectangle(cornerRadius: 4)
                                                .fill(Color(hex: p.xray))
                                                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color(hex: p.outline), lineWidth: 1.8))
                                                .frame(width: 14, height: 14)
                                            Text(p.label)
                                                .font(.system(size: 11.5, weight: .bold))
                                                .foregroundColor(active ? Color(hex: 0x030712) : .white)
                                        }
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 36)
                                        .background(active ? Color.white : Color(hex: 0x071122))
                                        .overlay(Capsule().stroke(active ? Color.white : AppTheme.gamingBorder, lineWidth: 1))
                                        .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }

                                Button {
                                    Haptics.selection()
                                    activePreset = "random"
                                    xrayColor = .randomVibrant()
                                    outlineColor = .randomVibrant()
                                    decalColor = .randomVibrant()
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "dice.fill").font(.system(size: 12))
                                        Text("NGẪU NHIÊN").font(.system(size: 11.5, weight: .bold))
                                    }
                                    .foregroundColor(AppTheme.gamingBlueBright)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 36)
                                    .background(Color(hex: 0x071122))
                                    .overlay(Capsule().stroke(AppTheme.gamingBlueBright.opacity(0.45), lineWidth: 1))
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // Custom Colors & Sliders
                    forgeGlassCard {
                        VStack(spacing: 13) {
                            HStack {
                                Text("Màu tùy chỉnh")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundColor(.white)
                                Spacer()
                            }
                            forgeColorRow(title: "Màu ruột súng", color: $xrayColor) { activePreset = "custom" }
                            Divider().background(AppTheme.gamingBorder)
                            forgeColorRow(title: "Màu viền", color: $outlineColor) { activePreset = "custom" }
                            Divider().background(AppTheme.gamingBorder)
                            forgeColorRow(title: "Màu decal (bom keo)", color: $decalColor) { activePreset = "custom" }
                            Divider().background(AppTheme.gamingBorder)
                            forgeSliderRow(title: "Độ đậm (bom keo)", value: $decalAlpha, range: 0.05...1.0, step: 0.05, format: "%.2f")
                            forgeSliderRow(title: "Độ dày viền", value: $outlineWidth, range: 1.0...10.0, step: 0.5, format: "%.1f")
                        }
                    }

                    forgeGlassCard {
                        HStack {
                            forgeStatItem(value: "3", label: "shader đổi màu")
                            Divider().frame(height: 28).background(AppTheme.gamingBorder)
                            forgeStatItem(value: "16", label: "byte mỗi shader")
                            Divider().frame(height: 28).background(AppTheme.gamingBorder)
                            forgeStatItem(value: "1.65", label: "MB dữ liệu")
                        }
                    }
                } else if mode == "scan" {
                    // SCAN Presets
                    forgeGlassCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Bản màu scan")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundColor(.white)

                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                                ForEach(sharedScanPresets) { p in
                                    let active = scanPreset == p.id
                                    Button {
                                        Haptics.selection()
                                        scanPreset = p.id
                                        scanTint = Color(hex: p.tint)
                                        scanRim = Color(hex: p.rim)
                                        scanColor = Color(hex: p.scan)
                                    } label: {
                                        HStack(spacing: 6) {
                                            Circle()
                                                .fill(Color(hex: p.tint))
                                                .overlay(Circle().stroke(Color(hex: p.rim), lineWidth: 1.8))
                                                .frame(width: 13, height: 13)
                                            Text(p.label)
                                                .font(.system(size: 11.5, weight: .bold))
                                                .foregroundColor(active ? Color(hex: 0x030712) : .white)
                                        }
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 36)
                                        .background(active ? Color.white : Color(hex: 0x071122))
                                        .overlay(Capsule().stroke(active ? Color.white : AppTheme.gamingBorder, lineWidth: 1))
                                        .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            Button {
                                Haptics.selection()
                                scanPreset = "custom"
                                scanTint = .randomVibrant()
                                scanRim = .randomVibrant()
                                scanColor = .randomVibrant()
                                decalColor = .randomVibrant()
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "dice.fill").font(.system(size: 12))
                                    Text("NGẪU NHIÊN").font(.system(size: 11.5, weight: .bold))
                                }
                                .foregroundColor(AppTheme.gamingBlueBright)
                                .frame(maxWidth: .infinity)
                                .frame(height: 36)
                                .background(Color(hex: 0x071122))
                                .overlay(Capsule().stroke(AppTheme.gamingBlueBright.opacity(0.45), lineWidth: 1))
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // SCAN Colors + Bom keo
                    forgeGlassCard {
                        VStack(spacing: 13) {
                            HStack {
                                Text("Màu tùy chỉnh")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundColor(.white)
                                Spacer()
                            }
                            forgeColorRow(title: "Màu thân", color: $scanTint) { scanPreset = "custom" }
                            Divider().background(AppTheme.gamingBorder)
                            forgeColorRow(title: "Màu viền", color: $scanRim) { scanPreset = "custom" }
                            Divider().background(AppTheme.gamingBorder)
                            forgeColorRow(title: "Màu vạch quét", color: $scanColor) { scanPreset = "custom" }
                            Divider().background(AppTheme.gamingBorder)
                            forgeColorRow(title: "Màu decal (bom keo)", color: $decalColor)
                            forgeSliderRow(title: "Độ đậm (bom keo)", value: $decalAlpha, range: 0.05...1.0, step: 0.05, format: "%.2f")
                        }
                    }

                    // SCAN Parameters
                    forgeGlassCard {
                        VStack(spacing: 12) {
                            HStack {
                                Text("Tham số quét")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundColor(.white)
                                Spacer()
                            }
                            forgeSliderRow(title: "Mật độ vạch dọc", value: $scanLineX, range: 0...300, step: 1, format: "%.0f") { scanPreset = "custom" }
                            forgeSliderRow(title: "Mật độ vạch ngang", value: $scanLineY, range: 0...300, step: 1, format: "%.0f") { scanPreset = "custom" }
                            forgeSliderRow(title: "Độ dày vạch", value: $scanThickness, range: 0...200, step: 1, format: "%.0f") { scanPreset = "custom" }
                            forgeSliderRow(title: "Tốc độ quét", value: $scanSpeed, range: 0...20, step: 0.5, format: "%.1f") { scanPreset = "custom" }
                            forgeSliderRow(title: "Méo / glitch", value: $scanGlitch, range: 0...3, step: 0.05, format: "%.2f") { scanPreset = "custom" }
                        }
                    }

                    forgeGlassCard {
                        HStack {
                            forgeStatItem(value: "17", label: "shader hologram")
                            Divider().frame(height: 28).background(AppTheme.gamingBorder)
                            forgeStatItem(value: "52", label: "byte màu")
                            Divider().frame(height: 28).background(AppTheme.gamingBorder)
                            forgeStatItem(value: "1.65", label: "MB dữ liệu")
                        }
                    }
                } else if mode == "seven" {
                    // 7 MÀU Customizer
                    forgeGlassCard {
                        VStack(spacing: 13) {
                            HStack {
                                Text("Tùy chỉnh cầu vồng")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundColor(.white)
                                Spacer()
                                Button {
                                    Haptics.selection()
                                    sevenRim = .randomVibrant()
                                    decalColor = .randomVibrant()
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "dice.fill").font(.system(size: 11))
                                        Text("NGẪU NHIÊN").font(.system(size: 10.5, weight: .bold))
                                    }
                                    .foregroundColor(AppTheme.gamingBlueBright)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Color(hex: 0x071122))
                                    .overlay(Capsule().stroke(AppTheme.gamingBlueBright.opacity(0.45), lineWidth: 1))
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }

                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(cosineBandsGradient(bands: Int(sevenBands)))
                                .frame(height: 16)
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Color.white.opacity(0.2), lineWidth: 0.8))

                            forgeSliderRow(title: "Số dải màu", value: $sevenBands, range: 1...20, step: 1, format: "%.0f")
                            forgeSliderRow(title: "Tốc độ đổi màu", value: $sevenSpeed, range: 0...10, step: 0.1, format: "%.1f")
                            Divider().background(AppTheme.gamingBorder)
                            forgeColorRow(title: "Màu viền", color: $sevenRim)
                        }
                    }

                    forgeGlassCard {
                        VStack(spacing: 13) {
                            HStack {
                                Text("Bom keo (decal)")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundColor(.white)
                                Spacer()
                            }
                            forgeColorRow(title: "Màu decal (bom keo)", color: $decalColor)
                            forgeSliderRow(title: "Độ đậm (bom keo)", value: $decalAlpha, range: 0.05...1.0, step: 0.05, format: "%.2f")
                        }
                    }

                    forgeGlassCard {
                        HStack {
                            forgeStatItem(value: "\(min(70, Int(sevenBands) * 7))", label: "dải màu")
                            Divider().frame(height: 28).background(AppTheme.gamingBorder)
                            forgeStatItem(value: String(format: "%.1f", sevenSpeed), label: "tốc độ")
                            Divider().frame(height: 28).background(AppTheme.gamingBorder)
                            forgeStatItem(value: "1.65", label: "MB dữ liệu")
                        }
                    }
                } else {
                    forgeGlassCard {
                        HStack(spacing: 10) {
                            Image(systemName: "arrow.uturn.backward.circle.fill")
                                .font(.system(size: 18))
                                .foregroundColor(AppTheme.gamingBlueBright)
                            Text("Chế độ Gốc sẽ đưa giao diện vũ khí và bom keo về mặc định ban đầu.")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(AppTheme.gamingTextSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                ForgeActionBar(
                    module: .shader,
                    store: store,
                    onGenerate: {
                        let opts: [String: Any]
                        if mode == "scan" {
                            opts = [
                                "mode": "scan",
                                "tint_color": scanTint.toHexString(),
                                "rim_color": scanRim.toHexString(),
                                "scan_color": scanColor.toHexString(),
                                "line_x": scanLineX,
                                "line_y": scanLineY,
                                "thickness": scanThickness,
                                "speed": scanSpeed,
                                "glitch": scanGlitch,
                                "decal_color": decalColor.toHexString(),
                                "decal_alpha": decalAlpha
                            ]
                        } else if mode == "seven" {
                            opts = [
                                "mode": "seven",
                                "bands": Int(sevenBands),
                                "speed": sevenSpeed,
                                "rim_color": sevenRim.toHexString(),
                                "decal_color": decalColor.toHexString(),
                                "decal_alpha": decalAlpha
                            ]
                        } else if mode == "restore" {
                            opts = ["mode": "restore"]
                        } else {
                            opts = [
                                "mode": "single",
                                "xray_color": xrayColor.toHexString(),
                                "outline_color": outlineColor.toHexString(),
                                "decal_color": decalColor.toHexString(),
                                "outline_width": outlineWidth,
                                "decal_alpha": decalAlpha
                            ]
                        }
                        Task { await store.generate(module: .shader, options: opts, auth: authManager) }
                    },
                    onApply: { Task { await store.apply(module: .shader, auth: authManager) } },
                    onRestore: { Task { await store.restore(module: .shader, auth: authManager) } }
                )
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 120)
        }
    }
}

// MARK: - 3. ChamsForge Tab with Live 3D Character

struct ChamsForgeTabView: View {
    @EnvironmentObject private var authManager: AuthManager
    @ObservedObject var store: ForgeStudioStore
    @Binding var showSettings: Bool

    @State private var mode = "single"
    @State private var activePreset = "do"
    @State private var chamsColor = Color(hex: 0xFF4015)
    @State private var chamsLineColor = Color(hex: 0x8A1C05)
    @State private var chamsLineWidth: Double = 4.0

    // SCAN (Hologram) states — character mirrors tint to rim just like web
    @State private var scanPreset = "cyber"
    @State private var scanTint = Color(hex: 0x00FF8A)
    @State private var scanColor = Color(hex: 0xFFFFFF)
    @State private var scanLineX: Double = 100
    @State private var scanLineY: Double = 100
    @State private var scanThickness: Double = 50
    @State private var scanSpeed: Double = 10.0
    @State private var scanGlitch: Double = 0.5

    // 7 MÀU (Rainbow) states
    @State private var sevenBands: Double = 10
    @State private var sevenSpeed: Double = 3.0
    @State private var sevenRim = Color(hex: 0x00FFFF)

    private let modes: [(id: String, label: String)] = [
        ("single", "1 MÀU"),
        ("scan", "SCAN"),
        ("seven", "7 MÀU"),
        ("restore", "GỐC")
    ]

    private let presets: [(id: String, label: String, hex: UInt32, line: UInt32)] = [
        ("do", "ĐỎ", 0xFF4015, 0x8A1C05),
        ("vang", "VÀNG", 0xF5EC00, 0x857D00),
        ("xanh-la", "XANH LÁ", 0x76BB40, 0x33601A),
        ("cyan", "CYAN", 0x00E5FF, 0x006875)
    ]

    private var previewPayloadJSON: String {
        let obj: [String: Any] = [
            "mode": mode,
            "color": chamsColor.toHexString(),
            "outline": chamsLineColor.toHexString(),
            "width": chamsLineWidth,
            "tint": scanTint.toHexString(),
            "scanColor": scanColor.toHexString(),
            "lineX": scanLineX,
            "lineY": scanLineY,
            "thickness": scanThickness,
            "speed": scanSpeed,
            "glitch": scanGlitch,
            "bands": sevenBands,
            "bandSpeed": sevenSpeed,
            "rim": (mode == "seven" ? sevenRim : scanTint).toHexString()
        ]
        if let data = try? JSONSerialization.data(withJSONObject: obj),
           let str = String(data: data, encoding: .utf8) {
            return str
        }
        return "{\"mode\":\"\(mode)\"}"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                ForgeTabHeader(module: .chams, showSettings: $showSettings)

                HStack(spacing: 4) {
                    ForEach(modes, id: \.id) { m in
                        let selected = mode == m.id
                        Button {
                            Haptics.selection()
                            mode = m.id
                        } label: {
                            Text(m.label)
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .foregroundColor(selected ? Color(hex: 0x030712) : AppTheme.gamingTextSecondary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 36)
                                .background(selected ? Color.white : Color.clear)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(4)
                .background(AppTheme.gamingSurface)
                .overlay(Capsule().stroke(AppTheme.gamingBorder, lineWidth: 1))
                .clipShape(Capsule())

                Forge3DPreviewWebView(baseURL: store.previewBaseURL, viewKind: "chams", payloadJSON: previewPayloadJSON)
                    .frame(height: 230)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(AppTheme.gamingBorderGradient, lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.4), radius: 18, x: 0, y: 8)

                if mode == "single" {
                    forgeGlassCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Bản màu Chams")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundColor(.white)

                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 95), spacing: 8)], spacing: 8) {
                                ForEach(presets, id: \.id) { p in
                                    let active = activePreset == p.id
                                    Button {
                                        Haptics.selection()
                                        activePreset = p.id
                                        chamsColor = Color(hex: p.hex)
                                        chamsLineColor = Color(hex: p.line)
                                    } label: {
                                        HStack(spacing: 6) {
                                            Circle().fill(Color(hex: p.hex)).frame(width: 12, height: 12)
                                            Text(p.label)
                                                .font(.system(size: 11.5, weight: .bold))
                                                .foregroundColor(active ? Color(hex: 0x030712) : .white)
                                        }
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 36)
                                        .background(active ? Color.white : Color(hex: 0x071122))
                                        .overlay(Capsule().stroke(active ? Color.white : AppTheme.gamingBorder, lineWidth: 1))
                                        .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }

                                Button {
                                    Haptics.selection()
                                    activePreset = "random"
                                    chamsColor = .randomVibrant()
                                    chamsLineColor = .randomVibrant()
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "dice.fill").font(.system(size: 11.5))
                                        Text("NGẪU NHIÊN").font(.system(size: 11, weight: .bold))
                                    }
                                    .foregroundColor(AppTheme.gamingBlueBright)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 36)
                                    .background(Color(hex: 0x071122))
                                    .overlay(Capsule().stroke(AppTheme.gamingBlueBright.opacity(0.45), lineWidth: 1))
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }

                            Divider().background(AppTheme.gamingBorder)
                            forgeColorRow(title: "Màu tùy chỉnh", color: $chamsColor) { activePreset = "custom" }
                        }
                    }

                    forgeGlassCard {
                        VStack(spacing: 12) {
                            HStack {
                                Text("Viền nhân vật")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundColor(.white)
                                Spacer()
                            }
                            forgeColorRow(title: "Màu viền", color: $chamsLineColor)
                            Divider().background(AppTheme.gamingBorder)
                            forgeSliderRow(title: "Độ dày viền", value: $chamsLineWidth, range: 0.0...10.0, step: 0.5, format: "%.1f")
                            Text("Xem trước 3D · cấu hình áp dụng 1 màu đồng nhất.")
                                .font(.system(size: 11))
                                .foregroundColor(AppTheme.gamingTextSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }

                    forgeGlassCard {
                        HStack {
                            forgeStatItem(value: "47", label: "vị trí màu")
                            Divider().frame(height: 28).background(AppTheme.gamingBorder)
                            forgeStatItem(value: "0.38", label: "MB dữ liệu")
                        }
                    }
                } else if mode == "scan" {
                    forgeGlassCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Bản màu scan")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundColor(.white)

                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                                ForEach(sharedScanPresets) { p in
                                    let active = scanPreset == p.id
                                    Button {
                                        Haptics.selection()
                                        scanPreset = p.id
                                        scanTint = Color(hex: p.tint)
                                        scanColor = Color(hex: p.scan)
                                    } label: {
                                        HStack(spacing: 6) {
                                            Circle()
                                                .fill(Color(hex: p.tint))
                                                .overlay(Circle().stroke(Color(hex: p.scan), lineWidth: 1.4))
                                                .frame(width: 13, height: 13)
                                            Text(p.label)
                                                .font(.system(size: 11.5, weight: .bold))
                                                .foregroundColor(active ? Color(hex: 0x030712) : .white)
                                        }
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 36)
                                        .background(active ? Color.white : Color(hex: 0x071122))
                                        .overlay(Capsule().stroke(active ? Color.white : AppTheme.gamingBorder, lineWidth: 1))
                                        .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            Button {
                                Haptics.selection()
                                scanPreset = "custom"
                                scanTint = .randomVibrant()
                                scanColor = .randomVibrant()
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "dice.fill").font(.system(size: 12))
                                    Text("NGẪU NHIÊN").font(.system(size: 11.5, weight: .bold))
                                }
                                .foregroundColor(AppTheme.gamingBlueBright)
                                .frame(maxWidth: .infinity)
                                .frame(height: 36)
                                .background(Color(hex: 0x071122))
                                .overlay(Capsule().stroke(AppTheme.gamingBlueBright.opacity(0.45), lineWidth: 1))
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    forgeGlassCard {
                        VStack(spacing: 13) {
                            HStack {
                                Text("Màu tùy chỉnh")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundColor(.white)
                                Spacer()
                            }
                            forgeColorRow(title: "Màu thân", color: $scanTint) { scanPreset = "custom" }
                            Divider().background(AppTheme.gamingBorder)
                            forgeColorRow(title: "Màu vạch quét", color: $scanColor) { scanPreset = "custom" }
                            Text("Viền nhân vật tự đồng bộ theo màu thân để tránh bị ghi đè.")
                                .font(.system(size: 11))
                                .foregroundColor(AppTheme.gamingTextSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }

                    forgeGlassCard {
                        VStack(spacing: 12) {
                            HStack {
                                Text("Tham số quét")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundColor(.white)
                                Spacer()
                            }
                            forgeSliderRow(title: "Mật độ vạch dọc", value: $scanLineX, range: 0...300, step: 1, format: "%.0f") { scanPreset = "custom" }
                            forgeSliderRow(title: "Mật độ vạch ngang", value: $scanLineY, range: 0...300, step: 1, format: "%.0f") { scanPreset = "custom" }
                            forgeSliderRow(title: "Độ dày vạch", value: $scanThickness, range: 0...200, step: 1, format: "%.0f") { scanPreset = "custom" }
                            forgeSliderRow(title: "Tốc độ quét", value: $scanSpeed, range: 0...20, step: 0.5, format: "%.1f") { scanPreset = "custom" }
                            forgeSliderRow(title: "Méo / glitch", value: $scanGlitch, range: 0...3, step: 0.05, format: "%.2f") { scanPreset = "custom" }
                        }
                    }

                    forgeGlassCard {
                        HStack {
                            forgeStatItem(value: "6", label: "shader hologram")
                            Divider().frame(height: 28).background(AppTheme.gamingBorder)
                            forgeStatItem(value: "52", label: "byte màu")
                            Divider().frame(height: 28).background(AppTheme.gamingBorder)
                            forgeStatItem(value: "0.38", label: "MB dữ liệu")
                        }
                    }
                } else if mode == "seven" {
                    forgeGlassCard {
                        VStack(spacing: 13) {
                            HStack {
                                Text("Tùy chỉnh cầu vồng")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundColor(.white)
                                Spacer()
                            }

                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(cosineBandsGradient(bands: Int(sevenBands)))
                                .frame(height: 16)
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Color.white.opacity(0.2), lineWidth: 0.8))

                            forgeSliderRow(title: "Số dải màu", value: $sevenBands, range: 1...20, step: 1, format: "%.0f")
                            forgeSliderRow(title: "Tốc độ đổi màu", value: $sevenSpeed, range: 0...10, step: 0.1, format: "%.1f")
                            Divider().background(AppTheme.gamingBorder)
                            forgeColorRow(title: "Màu viền", color: $sevenRim)
                        }
                    }

                    forgeGlassCard {
                        HStack {
                            forgeStatItem(value: "\(min(70, Int(sevenBands) * 7))", label: "dải màu")
                            Divider().frame(height: 28).background(AppTheme.gamingBorder)
                            forgeStatItem(value: String(format: "%.1f", sevenSpeed), label: "tốc độ")
                            Divider().frame(height: 28).background(AppTheme.gamingBorder)
                            forgeStatItem(value: "0.38", label: "MB dữ liệu")
                        }
                    }
                } else {
                    forgeGlassCard {
                        HStack(spacing: 10) {
                            Image(systemName: "arrow.uturn.backward.circle.fill")
                                .font(.system(size: 18))
                                .foregroundColor(AppTheme.gamingBlueBright)
                            Text("Chế độ Gốc sẽ đưa hiển thị nhân vật về mặc định ban đầu.")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(AppTheme.gamingTextSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                ForgeActionBar(
                    module: .chams,
                    store: store,
                    onGenerate: {
                        let opts: [String: Any]
                        if mode == "scan" {
                            opts = [
                                "mode": "scan",
                                "tint_color": scanTint.toHexString(),
                                "scan_color": scanColor.toHexString(),
                                "line_x": scanLineX,
                                "line_y": scanLineY,
                                "thickness": scanThickness,
                                "speed": scanSpeed,
                                "glitch": scanGlitch
                            ]
                        } else if mode == "seven" {
                            opts = [
                                "mode": "seven",
                                "bands": Int(sevenBands),
                                "speed": sevenSpeed,
                                "rim_color": sevenRim.toHexString()
                            ]
                        } else if mode == "restore" {
                            opts = ["mode": "restore"]
                        } else {
                            opts = [
                                "mode": "single",
                                "color": chamsColor.toHexString()
                            ]
                        }
                        Task { await store.generate(module: .chams, options: opts, auth: authManager) }
                    },
                    onApply: { Task { await store.apply(module: .chams, auth: authManager) } },
                    onRestore: { Task { await store.restore(module: .chams, auth: authManager) } }
                )
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 120)
        }
    }
}

// MARK: - 4. SkinForge Tab (3D Dressing Room + 7 Clothing Slots + Search + Visual Grid + Hoạt ảnh & Nắm đấm)

struct SkinForgeTabView: View {
    @EnvironmentObject private var authManager: AuthManager
    @ObservedObject var store: ForgeStudioStore
    @Binding var showSettings: Bool

    @State private var selectedFieldKey = "hair"
    @State private var searchQuery = ""
    @State private var selection: [String: String] = [:]
    @State private var animationEnabled = false
    @State private var healStyle = 1
    @State private var tireStyle = 1
    @State private var windowStyle = 1
    @State private var fistEnabled = false
    @State private var fistStyle = 1
    @State private var gunsEnabled = false
    @State private var showAnimGuideImage = false
    @State private var showFistGuideImages = false

    private var animNames: [String] {
        ["Mặc định"] + store.skinAnimations.map(\.name)
    }

    private var activeSelection: [String: String] {
        guard let suit = selection["suit"] else { return selection }
        var out: [String: String] = ["suit": suit]
        if let action = selection["action"] { out["action"] = action }
        return out
    }

    private var equippedSlotFields: [ForgeSkinField] {
        if activeSelection["suit"] != nil {
            let keys = ["suit", "action"]
            return keys.compactMap { k in store.skinFields.first(where: { $0.key == k }) }
        }
        return store.skinFields.filter { $0.key != "suit" }
    }

    private var slotCapacity: Int {
        activeSelection["suit"] != nil ? 2 : max(1, equippedSlotFields.count)
    }

    private var previewPayloadJSON: String {
        let obj: [String: Any] = ["mode": "skin", "selection": activeSelection]
        if let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
           let str = String(data: data, encoding: .utf8) {
            return str
        }
        return "{\"mode\":\"skin\",\"selection\":{}}"
    }

    private var currentField: ForgeSkinField? {
        store.skinFields.first(where: { $0.key == selectedFieldKey }) ?? store.skinFields.first
    }

    private var filteredItems: [ForgeSkinOption] {
        guard let items = currentField?.items else { return [] }
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return items }
        return items.filter { $0.name.lowercased().contains(q) || $0.id.lowercased().contains(q) }
    }

    private func selectedOption(for field: ForgeSkinField) -> ForgeSkinOption? {
        guard let pickedID = activeSelection[field.key] else { return nil }
        return field.items.first(where: { $0.id == pickedID })
    }

    private func pickItem(_ item: ForgeSkinOption, in fieldKey: String) {
        Haptics.selection()
        let leavingSuit = selection["suit"] != nil && fieldKey != "suit" && fieldKey != "action"
        if leavingSuit {
            selection.removeValue(forKey: "suit")
        }
        if item.isDefault || (!leavingSuit && selection[fieldKey] == item.id) {
            selection.removeValue(forKey: fieldKey)
        } else {
            selection[fieldKey] = item.id
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                ForgeTabHeader(module: .skin, showSettings: $showSettings)

                // Live 3D Alok Dressing Room
                Forge3DPreviewWebView(baseURL: store.previewBaseURL, viewKind: "skin", payloadJSON: previewPayloadJSON)
                    .frame(height: 245)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(AppTheme.gamingBorderGradient, lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.4), radius: 18, x: 0, y: 8)

                // 7 Equipped Clothing Slots Summary Grid
                if !store.skinFields.isEmpty {
                    forgeGlassCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("TRANG BỊ NHÂN VẬT")
                                    .font(.system(size: 11, weight: .bold))
                                    .tracking(1.3)
                                    .foregroundColor(AppTheme.gamingTextSecondary)
                                Spacer()
                                Text("\(activeSelection.count)/\(slotCapacity) ô")
                                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                    .foregroundColor(AppTheme.gamingBlueBright)
                                if !activeSelection.isEmpty {
                                    Button {
                                        Haptics.light()
                                        selection.removeAll()
                                    } label: {
                                        Text("Đặt lại")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundColor(AppTheme.statusError)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(AppTheme.statusError.opacity(0.14))
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                                ForEach(equippedSlotFields) { field in
                                    let picked = selectedOption(for: field)
                                    let active = field.key == selectedFieldKey
                                    Button {
                                        Haptics.selection()
                                        selectedFieldKey = field.key
                                        searchQuery = ""
                                    } label: {
                                        HStack(spacing: 8) {
                                            skinThumb(urlString: picked?.imageURL ?? field.iconURL, size: 32)
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(field.label)
                                                    .font(.system(size: 10, weight: .semibold))
                                                    .foregroundColor(AppTheme.gamingTextSecondary)
                                                Text(picked?.name ?? "Mặc định")
                                                    .font(.system(size: 11.5, weight: picked != nil ? .bold : .medium))
                                                    .foregroundColor(picked != nil ? .white : AppTheme.gamingTextSecondary.opacity(0.8))
                                                    .lineLimit(1)
                                            }
                                            Spacer(minLength: 0)
                                        }
                                        .padding(7)
                                        .background(active ? AppTheme.gamingBlue.opacity(0.22) : Color(hex: 0x060E1F))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .stroke(active ? AppTheme.gamingBlueBright : (picked != nil ? AppTheme.gamingBlue.opacity(0.5) : AppTheme.gamingBorder), lineWidth: 1)
                                        )
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    // Wardrobe Browser (7 Category Tabs + Search + 3-Column Visual Grid)
                    forgeGlassCard {
                        VStack(alignment: .leading, spacing: 11) {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 7) {
                                    ForEach(store.skinFields) { field in
                                        let active = field.key == selectedFieldKey
                                        let hasItem = activeSelection[field.key] != nil
                                        let count = field.items.filter { !$0.isDefault }.count
                                        Button {
                                            Haptics.selection()
                                            selectedFieldKey = field.key
                                            searchQuery = ""
                                        } label: {
                                            HStack(spacing: 5) {
                                                skinThumb(urlString: field.iconURL, size: 18)
                                                Text(field.label)
                                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                                Text("\(count)")
                                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                                    .opacity(0.75)
                                                if hasItem {
                                                    Circle().fill(AppTheme.statusSuccess).frame(width: 5, height: 5)
                                                }
                                            }
                                            .foregroundColor(active ? Color(hex: 0x030712) : AppTheme.gamingText)
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 7)
                                            .background(active ? Color.white : Color(hex: 0x060E1F))
                                            .overlay(Capsule().stroke(active ? Color.white : AppTheme.gamingBorder, lineWidth: 1))
                                            .clipShape(Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }

                            // Search Input
                            HStack(spacing: 8) {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 13))
                                    .foregroundColor(AppTheme.gamingTextSecondary)
                                TextField(
                                    "",
                                    text: $searchQuery,
                                    prompt: Text("Tìm \(currentField?.label.lowercased() ?? "trang phục") theo tên...").foregroundColor(AppTheme.gamingTextSecondary.opacity(0.75))
                                )
                                .font(.system(size: 13))
                                .foregroundColor(.white)
                                .textInputAutocapitalization(.never)
                                .disableAutocorrection(true)
                                if !searchQuery.isEmpty {
                                    Button {
                                        searchQuery = ""
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundColor(AppTheme.gamingTextSecondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 38)
                            .background(Color(hex: 0x050B18))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AppTheme.gamingBorder, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                            // 3-Column Visual Outfit Grid
                            if let field = currentField {
                                ScrollView {
                                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                                        ForEach(filteredItems) { item in
                                            let isPicked = activeSelection[field.key] == item.id
                                            Button {
                                                pickItem(item, in: field.key)
                                            } label: {
                                                VStack(spacing: 5) {
                                                    ZStack(alignment: .topTrailing) {
                                                        skinThumb(urlString: item.imageURL, size: 58)
                                                            .frame(maxWidth: .infinity)
                                                            .padding(.top, 4)
                                                        if isPicked {
                                                            Image(systemName: "checkmark.circle.fill")
                                                                .font(.system(size: 14))
                                                                .foregroundColor(AppTheme.gamingBlueBright)
                                                                .background(Circle().fill(Color(hex: 0x030712)).frame(width: 12, height: 12))
                                                        } else if item.isDefault {
                                                            Text("gốc")
                                                                .font(.system(size: 9, weight: .bold))
                                                                .foregroundColor(AppTheme.gamingTextSecondary)
                                                                .padding(.horizontal, 5)
                                                                .padding(.vertical, 2)
                                                                .background(Color.white.opacity(0.08))
                                                                .clipShape(Capsule())
                                                        }
                                                    }
                                                    Text(item.name)
                                                        .font(.system(size: 10.5, weight: isPicked ? .bold : .medium))
                                                        .foregroundColor(isPicked ? .white : AppTheme.gamingText.opacity(0.9))
                                                        .lineLimit(2)
                                                        .multilineTextAlignment(.center)
                                                        .frame(height: 28, alignment: .top)
                                                }
                                                .padding(7)
                                                .frame(maxWidth: .infinity)
                                                .background(isPicked ? AppTheme.gamingBlue.opacity(0.24) : Color(hex: 0x060E1F))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                                                        .stroke(isPicked ? AppTheme.gamingBlueBright : AppTheme.gamingBorder, lineWidth: isPicked ? 1.4 : 0.8)
                                                )
                                                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.vertical, 2)
                                }
                                .frame(height: 285)
                            }
                        }
                    }
                } else {
                    forgeGlassCard {
                        HStack(spacing: 10) {
                            ProgressView().tint(AppTheme.gamingBlueBright)
                            Text("Đang nạp kho trang phục...")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(AppTheme.gamingTextSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }
                }

                // Hoạt ảnh & Nắm đấm Card
                forgeGlassCard {
                    VStack(spacing: 12) {
                        Toggle(isOn: $animationEnabled.animation(.spring(response: 0.25, dampingFraction: 0.85))) {
                            HStack(spacing: 8) {
                                Circle().fill(animationEnabled ? AppTheme.statusSuccess : AppTheme.statusError).frame(width: 8, height: 8)
                                Text("Hoạt ảnh (Bơm máu / Lốp / Cửa sổ)").font(.system(size: 13.5, weight: .semibold)).foregroundColor(.white)
                            }
                        }
                        .tint(AppTheme.gamingBlue)

                        if animationEnabled {
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                                ForEach(store.skinAnimations) { preset in
                                    let active = healStyle == preset.id && tireStyle == preset.id && windowStyle == (preset.id == 4 ? 1 : preset.id)
                                    Button {
                                        Haptics.selection()
                                        healStyle = preset.id
                                        tireStyle = preset.id
                                        windowStyle = preset.id == 4 ? 1 : preset.id
                                    } label: {
                                        HStack(spacing: 8) {
                                            skinThumb(urlString: store.previewBaseURL + preset.img, size: 34)
                                            Text(preset.name)
                                                .font(.system(size: 12, weight: .bold))
                                                .foregroundColor(.white)
                                                .lineLimit(1)
                                            Spacer(minLength: 0)
                                        }
                                        .padding(7)
                                        .background(active ? AppTheme.gamingBlue.opacity(0.28) : Color(hex: 0x060E1F))
                                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(active ? AppTheme.gamingBlueBright : AppTheme.gamingBorder, lineWidth: 1))
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            HStack {
                                Text("Bơm máu").foregroundColor(AppTheme.gamingTextSecondary)
                                Spacer()
                                Picker("Bơm máu", selection: $healStyle) {
                                    ForEach(0..<animNames.count, id: \.self) { Text(animNames[$0]).tag($0) }
                                }
                                .pickerStyle(.menu)
                                .tint(AppTheme.gamingBlueBright)
                            }
                            HStack {
                                Text("Nhảy lốp xe").foregroundColor(AppTheme.gamingTextSecondary)
                                Spacer()
                                Picker("Nhảy lốp xe", selection: $tireStyle) {
                                    ForEach(0..<animNames.count, id: \.self) { Text(animNames[$0]).tag($0) }
                                }
                                .pickerStyle(.menu)
                                .tint(AppTheme.gamingBlueBright)
                            }
                            HStack {
                                Text("Nhảy cửa sổ").foregroundColor(AppTheme.gamingTextSecondary)
                                Spacer()
                                Picker("Nhảy cửa sổ", selection: $windowStyle) {
                                    ForEach(0..<4, id: \.self) { Text(animNames[$0]).tag($0) }
                                }
                                .pickerStyle(.menu)
                                .tint(AppTheme.gamingBlueBright)
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("1. Bật hoạt ảnh trong cài đặt: Cài Đặt › Đồ Hoạ › Hoạt Ảnh → chọn Mới.")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(Color(hex: 0xFFD166))
                            Button {
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                    showAnimGuideImage.toggle()
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: showAnimGuideImage ? "chevron.up" : "photo")
                                        .font(.system(size: 10.5))
                                    Text(showAnimGuideImage ? "Ẩn ảnh hướng dẫn" : "Xem ảnh hướng dẫn")
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .foregroundColor(AppTheme.gamingBlueBright)
                            }
                            .buttonStyle(.plain)

                            if showAnimGuideImage {
                                AsyncImage(url: URL(string: store.previewBaseURL + "anim/hoat-anh-moi.jpg")) { phase in
                                    if case .success(let image) = phase {
                                        image.resizable().scaledToFit()
                                            .frame(maxWidth: .infinity)
                                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    }
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(Color(hex: 0xFFD166).opacity(0.08))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color(hex: 0xFFD166).opacity(0.28), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                        Divider().background(AppTheme.gamingBorder)

                        Toggle(isOn: $fistEnabled.animation(.spring(response: 0.25, dampingFraction: 0.85))) {
                            HStack(spacing: 8) {
                                Circle().fill(fistEnabled ? AppTheme.statusSuccess : AppTheme.statusError).frame(width: 8, height: 8)
                                Text("Nắm đấm").font(.system(size: 13.5, weight: .semibold)).foregroundColor(.white)
                            }
                        }
                        .tint(AppTheme.gamingPink)

                        if fistEnabled {
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                                ForEach(store.skinFists) { fist in
                                    let active = fistStyle == fist.id
                                    Button {
                                        Haptics.selection()
                                        fistStyle = fist.id
                                    } label: {
                                        HStack(spacing: 8) {
                                            skinThumb(urlString: store.previewBaseURL + fist.img, size: 34)
                                            Text(fist.name)
                                                .font(.system(size: 11.5, weight: .bold))
                                                .foregroundColor(.white)
                                                .lineLimit(1)
                                            Spacer(minLength: 0)
                                        }
                                        .padding(7)
                                        .background(active ? AppTheme.gamingPink.opacity(0.24) : Color(hex: 0x060E1F))
                                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(active ? AppTheme.gamingPink : AppTheme.gamingBorder, lineWidth: 1))
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        let chosenFistName = store.skinFists.first(where: { $0.id == fistStyle })?.name ?? "Chidori"
                        VStack(alignment: .leading, spacing: 5) {
                            Text("⚠️ Lưu ý: Một số skin có thể bị lỗi hiển thị nắm đấm.")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(Color(hex: 0xFFD166))
                            Text("1. Tải tài nguyên nắm đấm \(chosenFistName) trong game.")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(Color(hex: 0xFFD166))
                            Text("2. Bật hoạt ảnh trong cài đặt: Cài Đặt › Đồ Hoạ › Hoạt Ảnh → chọn Mới.")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(Color(hex: 0xFFD166))
                            Text("3. Trang bị tay không, ấn nút chạy nhanh → nằm (cầm vũ khí sẽ mất găng).")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(Color(hex: 0xFFD166))

                            Button {
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                    showFistGuideImages.toggle()
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: showFistGuideImages ? "chevron.up" : "photo.on.rectangle")
                                        .font(.system(size: 10.5))
                                    Text(showFistGuideImages ? "Ẩn ảnh hướng dẫn" : "Xem ảnh hướng dẫn")
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .foregroundColor(AppTheme.gamingPink)
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 2)

                            if showFistGuideImages {
                                VStack(spacing: 6) {
                                    AsyncImage(url: URL(string: store.previewBaseURL + "anim/hoat-anh-moi.jpg")) { phase in
                                        if case .success(let image) = phase {
                                            image.resizable().scaledToFit()
                                                .frame(maxWidth: .infinity)
                                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        }
                                    }
                                    .frame(maxWidth: .infinity)

                                    HStack(spacing: 6) {
                                        ForEach(["anim/fist-step-run.jpg", "anim/fist-step-lie.jpg"], id: \.self) { imgRel in
                                            AsyncImage(url: URL(string: store.previewBaseURL + imgRel)) { phase in
                                                if case .success(let image) = phase {
                                                    image.resizable().scaledToFit()
                                                        .frame(maxWidth: .infinity, maxHeight: 100)
                                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                                }
                                            }
                                            .frame(maxWidth: .infinity)
                                        }
                                    }
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(Color(hex: 0xFFD166).opacity(0.08))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color(hex: 0xFFD166).opacity(0.28), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                        Divider().background(AppTheme.gamingBorder)

                        Toggle(isOn: $gunsEnabled.animation(.spring(response: 0.25, dampingFraction: 0.85))) {
                            HStack(spacing: 8) {
                                Circle().fill(gunsEnabled ? AppTheme.statusSuccess : AppTheme.statusError).frame(width: 8, height: 8)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("Súng (Tất cả)").font(.system(size: 13.5, weight: .semibold)).foregroundColor(.white)
                                    Text(gunsEnabled ? "Áp dụng cho skin Phong Xà" : "Tùy chọn 12 skin súng")
                                        .font(.system(size: 10.5))
                                        .foregroundColor(gunsEnabled ? Color(hex: 0xFFD166) : AppTheme.gamingTextSecondary)
                                }
                            }
                        }
                        .tint(AppTheme.gamingBlue)

                        if gunsEnabled {
                            LazyVGrid(columns: [
                                GridItem(.flexible(), spacing: 6),
                                GridItem(.flexible(), spacing: 6),
                                GridItem(.flexible(), spacing: 6),
                                GridItem(.flexible(), spacing: 6)
                            ], spacing: 6) {
                                ForEach(store.skinGuns) { gun in
                                    VStack(spacing: 3) {
                                        skinThumb(urlString: store.previewBaseURL + gun.img, size: 46)
                                            .frame(maxWidth: .infinity)
                                        Text(gun.name)
                                            .font(.system(size: 9, weight: .medium))
                                            .foregroundColor(AppTheme.gamingTextSecondary)
                                            .lineLimit(1)
                                    }
                                    .padding(4)
                                    .background(Color(hex: 0x060E1F))
                                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(AppTheme.gamingBorder, lineWidth: 0.8))
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                            }
                            Text("Khôi phục mặc định chưa hỗ trợ súng.")
                                .font(.system(size: 11))
                                .foregroundColor(AppTheme.gamingTextSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(AppTheme.gamingText)
                }

                ForgeActionBar(
                    module: .skin,
                    store: store,
                    onGenerate: {
                        let opts: [String: Any] = [
                            "selection": activeSelection,
                            "animation_enabled": animationEnabled,
                            "heal": healStyle,
                            "tire": tireStyle,
                            "window_jump": windowStyle,
                            "fist_enabled": fistEnabled,
                            "fist_id": fistStyle,
                            "guns_enabled": gunsEnabled
                        ]
                        Task { await store.generate(module: .skin, options: opts, auth: authManager) }
                    },
                    onApply: { Task { await store.apply(module: .skin, auth: authManager) } },
                    onRestore: { Task { await store.restore(module: .skin, auth: authManager) } }
                )
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 120)
        }
        .task {
            await store.loadCatalogIfNeeded(auth: authManager)
        }
    }

    private func skinThumb(urlString: String, size: CGFloat) -> some View {
        Group {
            if let url = URL(string: urlString), !urlString.isEmpty {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFit()
                    default:
                        Image(systemName: "tshirt.fill")
                            .font(.system(size: size * 0.42))
                            .foregroundColor(AppTheme.gamingTextSecondary.opacity(0.6))
                    }
                }
            } else {
                Image(systemName: "tshirt.fill")
                    .font(.system(size: size * 0.42))
                    .foregroundColor(AppTheme.gamingTextSecondary.opacity(0.6))
            }
        }
        .frame(width: size, height: size)
        .background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}
