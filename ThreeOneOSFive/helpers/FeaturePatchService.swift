import Foundation
import UIKit
import CryptoKit
import Combine

// MARK: - Feature Patch Models

struct PatchCategory: Identifiable, Codable, Equatable {
    let id: Int
    let name: String
    let icon: String
    let imageUrl: String
    let sortOrder: Int

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        icon = try container.decodeIfPresent(String.self, forKey: .icon) ?? ""
        imageUrl = try container.decodeIfPresent(String.self, forKey: .imageUrl) ?? ""
        sortOrder = try container.decodeIfPresent(Int.self, forKey: .sortOrder) ?? 0
    }

    enum CodingKeys: String, CodingKey {
        case id, name, icon
        case imageUrl = "image_url"
        case sortOrder = "sort_order"
    }
}

struct PatchItem: Identifiable, Codable, Equatable {
    let id: Int
    let categoryId: Int
    let name: String
    let slug: String
    let description: String
    let imageUrl: String
    let fileUrl: String
    let fileHash: String
    let fileSize: Int
    let version: Int
    let password: String?
    let artifactID: String?
    let manifestDigest: String?
    let artifactVariant: String?
    // A catalog entry may publish separate game artifacts under one patch ID.
    var downloadIdentity: String { "\(id):\(artifactVariant ?? "legacy")" }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        categoryId = try container.decode(Int.self, forKey: .categoryId)
        name = try container.decode(String.self, forKey: .name)
        slug = try container.decode(String.self, forKey: .slug)
        description = try container.decodeIfPresent(String.self, forKey: .description) ?? ""
        imageUrl = try container.decodeIfPresent(String.self, forKey: .imageUrl) ?? ""
        fileUrl = try container.decodeIfPresent(String.self, forKey: .fileUrl) ?? ""
        fileHash = try container.decodeIfPresent(String.self, forKey: .fileHash) ?? ""
        fileSize = try container.decodeIfPresent(Int.self, forKey: .fileSize) ?? 0
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        password = try container.decodeIfPresent(String.self, forKey: .password)
        artifactID = try container.decodeIfPresent(String.self, forKey: .artifactID)
        manifestDigest = try container.decodeIfPresent(String.self, forKey: .manifestDigest)
        artifactVariant = try container.decodeIfPresent(String.self, forKey: .artifactVariant)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(categoryId, forKey: .categoryId)
        try container.encode(name, forKey: .name)
        try container.encode(slug, forKey: .slug)
        try container.encode(description, forKey: .description)
        try container.encode(imageUrl, forKey: .imageUrl)
        try container.encode(fileUrl, forKey: .fileUrl)
        try container.encode(fileHash, forKey: .fileHash)
        try container.encode(fileSize, forKey: .fileSize)
        try container.encode(version, forKey: .version)
        // Protected catalog metadata never persists a shared password.
        try container.encodeIfPresent(artifactID, forKey: .artifactID)
        try container.encodeIfPresent(manifestDigest, forKey: .manifestDigest)
        try container.encodeIfPresent(artifactVariant, forKey: .artifactVariant)
    }

    enum CodingKeys: String, CodingKey {
        case id, name, slug, description, version, password
        case categoryId = "category_id"
        case imageUrl = "image_url"
        case fileUrl = "file_url"
        case fileHash = "file_hash"
        case fileSize = "file_size"
        case artifactID = "artifact_id"
        case manifestDigest = "manifest_digest"
        case artifactVariant = "artifact_variant"
    }
}

struct PatchSyncResponse: Codable {
    let success: Bool
    let hmac: String?
    let categories: [PatchCategory]
    let patches: [PatchItem]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        success = try container.decode(Bool.self, forKey: .success)
        hmac = try container.decodeIfPresent(String.self, forKey: .hmac)
        categories = try container.decodeIfPresent([PatchCategory].self, forKey: .categories) ?? []
        patches = try container.decodeIfPresent([PatchItem].self, forKey: .patches) ?? []
    }

    enum CodingKeys: String, CodingKey {
        case success, hmac, categories, patches
    }
}

struct CatalogRecoveryItem: Identifiable, Sendable {
    let id: UUID
    let name: String
    let state: PatchApplicationState
}

struct PatchCategoriesResponse: Codable {
    let success: Bool
    let data: [PatchCategory]
}

struct PatchListResponse: Codable {
    let success: Bool
    let data: [PatchItem]
}

// MARK: - NovaX Native Patch Menu Models

enum GamePatchVariant: String, CaseIterable, Identifiable, Codable {
    case ffth
    case ffmax

    var id: String { rawValue }
    var title: String { self == .ffth ? "Free Fire TH" : "Free Fire MAX" }
    var shortTitle: String { self == .ffth ? "FFTH" : "FFMAX" }
}

struct NovaXFeatureOption: Codable, Identifiable, Equatable {
    let value: Int
    let title: String
    var id: Int { value }
}

struct NovaXFeatureDefinition: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let section: String
    let type: String
    let min: Int
    let max: Int
    let `default`: Int
    let options: [NovaXFeatureOption]

    init(
        id: String,
        title: String,
        section: String,
        type: String = "toggle",
        min: Int = 0,
        max: Int = 1,
        default: Int = 0,
        options: [NovaXFeatureOption] = []
    ) {
        self.id = id
        self.title = title
        self.section = section
        self.type = type
        self.min = min
        self.max = max
        self.default = `default`
        self.options = options
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? id
        section = try container.decodeIfPresent(String.self, forKey: .section) ?? "Khác"
        type = try container.decodeIfPresent(String.self, forKey: .type) ?? "toggle"
        min = try container.decodeIfPresent(Int.self, forKey: .min) ?? 0
        max = try container.decodeIfPresent(Int.self, forKey: .max) ?? 1
        `default` = try container.decodeIfPresent(Int.self, forKey: .default) ?? 0
        options = try container.decodeIfPresent([NovaXFeatureOption].self, forKey: .options) ?? []
    }

    enum CodingKeys: String, CodingKey {
        case id, title, section, type, min, max, `default`, options
    }
}

struct NovaXPatchRelease: Codable, Identifiable, Equatable {
    let id: Int
    let version: Int
    let gameBuild: String
    let packageId: String
    let fileSHA256: String
    let fileSize: Int
    let changelog: String
    let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id, version, changelog
        case gameBuild = "game_build"
        case packageId = "package_id"
        case fileSHA256 = "file_sha256"
        case fileSize = "file_size"
        case createdAt = "created_at"
    }
}

struct NovaXRemoteFeatureState: Codable, Equatable {
    let enabled: Bool
    let value: Int
    let revision: Int64?
}

struct NovaXMenuResponse: Codable {
    let success: Bool
    let variant: String
    let release: NovaXPatchRelease?
    let desiredState: [String: NovaXRemoteFeatureState]
    let actualState: [String: NovaXRemoteFeatureState]
    let desiredRevision: Int64
    let appliedRevision: Int64
    let assemblyOnline: Bool
    let assemblyLastSeenAt: String?

    enum CodingKeys: String, CodingKey {
        case success, variant, release
        case desiredState = "desired_state"
        case actualState = "actual_state"
        case desiredRevision = "desired_revision"
        case appliedRevision = "applied_revision"
        case assemblyOnline = "assembly_online"
        case assemblyLastSeenAt = "assembly_last_seen_at"
    }
}

struct NovaXCommandResponse: Codable {
    let success: Bool
    let code: String
    let revision: Int64?
    let assemblyOnline: Bool?

    enum CodingKeys: String, CodingKey {
        case success, code, revision
        case assemblyOnline = "assembly_online"
    }
}

// MARK: - Feature Patch Service

// BEGIN CATALOG OPERATION PROGRESS — retained until the underlying work ends.
struct FeaturePatchOperationProgress: Equatable, Sendable {
    enum Stage: Equatable, Sendable {
        case waiting, download, decode, target, access, write, restore
        var message: String {
            switch self {
            case .waiting: return "Đang chờ thao tác trước hoàn tất…"
            case .download: return "Đang chuẩn bị chức năng…"
            case .decode: return "Đang kiểm tra dữ liệu chức năng…"
            case .target: return "Đang kiểm tra chức năng…"
            case .access: return "Đang kiểm tra kết nối và quyền truy cập…"
            case .write: return "Đang hoàn tất. Vui lòng giữ NovaX hoạt động."
            case .restore: return "Đang tắt chức năng. Vui lòng giữ NovaX hoạt động."
            }
        }
        var canCancel: Bool { self != .write && self != .restore }
    }
    let id: UUID
    let identity: String
    var stage: Stage
    var cancellationPending = false
    var message: String {
        cancellationPending ? "Đang dừng, chờ thao tác hiện tại kết thúc…" : stage.message
    }
    var canCancel: Bool { stage.canCancel && !cancellationPending }
}
// END CATALOG OPERATION PROGRESS

@MainActor
final class FeaturePatchService: ObservableObject {
    @Published var categories: [PatchCategory] = []
    @Published var patchStepMessage: String = ""
    @Published var patches: [PatchItem] = []
    @Published var isLoading = false
    @Published private(set) var patchOperation: FeaturePatchOperationProgress?
    private var cancelCatalogOperation: (() -> Void)?

    static let colorOptions: [NovaXFeatureOption] = [
        NovaXFeatureOption(value: 0, title: "Cầu vồng"),
        NovaXFeatureOption(value: 1, title: "Mặc định"),
        NovaXFeatureOption(value: 2, title: "Đỏ"),
        NovaXFeatureOption(value: 3, title: "Xanh lá"),
        NovaXFeatureOption(value: 4, title: "Xanh dương"),
        NovaXFeatureOption(value: 5, title: "Vàng"),
        NovaXFeatureOption(value: 6, title: "Xanh ngọc"),
        NovaXFeatureOption(value: 7, title: "Hồng"),
        NovaXFeatureOption(value: 8, title: "Cam"),
        NovaXFeatureOption(value: 9, title: "Tím"),
        NovaXFeatureOption(value: 10, title: "Trắng")
    ]

    static let defaultFeatures: [NovaXFeatureDefinition] = [
        // ESP (12)
        NovaXFeatureDefinition(id: "esp.master", title: "ESP tổng", section: "ESP", type: "toggle"),
        NovaXFeatureDefinition(id: "esp.box", title: "Khung ESP", section: "ESP", type: "toggle"),
        NovaXFeatureDefinition(id: "esp.tracer", title: "Đường kẻ", section: "ESP", type: "toggle"),
        NovaXFeatureDefinition(id: "esp.health", title: "Máu", section: "ESP", type: "toggle"),
        NovaXFeatureDefinition(id: "esp.name", title: "Tên", section: "ESP", type: "toggle"),
        NovaXFeatureDefinition(id: "esp.distance", title: "Khoảng cách", section: "ESP", type: "toggle"),
        NovaXFeatureDefinition(id: "esp.fov", title: "Vòng FOV", section: "ESP", type: "toggle"),
        NovaXFeatureDefinition(id: "esp.skeleton", title: "Skeleton", section: "ESP", type: "toggle"),
        NovaXFeatureDefinition(id: "esp.enemy", title: "Đếm địch", section: "ESP", type: "toggle"),
        NovaXFeatureDefinition(id: "esp.arrows", title: "Mũi tên 360°", section: "ESP", type: "toggle"),
        NovaXFeatureDefinition(id: "esp.fovRadius", title: "Bán kính FOV", section: "ESP", type: "range", min: 0, max: 31, default: 0),
        NovaXFeatureDefinition(id: "esp.lineOrigin", title: "Gốc đường kẻ", section: "ESP", type: "select", min: 0, max: 2, default: 0, options: [
            NovaXFeatureOption(value: 0, title: "Trên"),
            NovaXFeatureOption(value: 1, title: "Giữa"),
            NovaXFeatureOption(value: 2, title: "Dưới")
        ]),

        // Aim (7)
        NovaXFeatureDefinition(id: "aim.silent", title: "Silent Aim", section: "Aim", type: "toggle"),
        NovaXFeatureDefinition(id: "aim.system", title: "Aim System", section: "Aim", type: "toggle"),
        NovaXFeatureDefinition(id: "aim.systemHead", title: "Vị trí Aim System", section: "Aim", type: "select", min: 0, max: 1, default: 0, options: [
            NovaXFeatureOption(value: 0, title: "Ngực"),
            NovaXFeatureOption(value: 1, title: "Đầu")
        ]),
        NovaXFeatureDefinition(id: "aim.target", title: "Vị trí Silent Aim", section: "Aim", type: "select", min: 0, max: 2, default: 0, options: [
            NovaXFeatureOption(value: 0, title: "Bụng"),
            NovaXFeatureOption(value: 1, title: "Đầu"),
            NovaXFeatureOption(value: 2, title: "Hỗn hợp")
        ]),
        NovaXFeatureDefinition(id: "aim.headRate", title: "Tỉ lệ Head", section: "Aim", type: "select", min: 0, max: 4, default: 0, options: [
            NovaXFeatureOption(value: 0, title: "0%"),
            NovaXFeatureOption(value: 1, title: "25%"),
            NovaXFeatureOption(value: 2, title: "50%"),
            NovaXFeatureOption(value: 3, title: "75%"),
            NovaXFeatureOption(value: 4, title: "100%")
        ]),
        NovaXFeatureDefinition(id: "aim.legit", title: "Legit Aim", section: "Aim", type: "toggle"),
        NovaXFeatureDefinition(id: "aim.sniper", title: "Sniper Scope", section: "Aim", type: "toggle"),

        // Khác (14)
        NovaXFeatureDefinition(id: "misc.backJump", title: "Back Jump", section: "Khác", type: "toggle"),
        NovaXFeatureDefinition(id: "misc.fastSwitch", title: "Đổi súng nhanh", section: "Khác", type: "toggle"),
        NovaXFeatureDefinition(id: "misc.speed", title: "Tốc độ", section: "Khác", type: "toggle"),
        NovaXFeatureDefinition(id: "misc.speedLevel", title: "Mức tốc độ", section: "Khác", type: "range", min: 0, max: 19, default: 5),
        NovaXFeatureDefinition(id: "misc.vision", title: "Tầm nhìn", section: "Khác", type: "toggle"),
        NovaXFeatureDefinition(id: "misc.visionLevel", title: "Mức tầm nhìn", section: "Khác", type: "range", min: 1, max: 20, default: 10),
        NovaXFeatureDefinition(id: "misc.spin", title: "Xoay nhân vật", section: "Khác", type: "toggle"),
        NovaXFeatureDefinition(id: "misc.spinLevel", title: "Tốc độ xoay", section: "Khác", type: "range", min: 1, max: 15, default: 5),
        NovaXFeatureDefinition(id: "misc.buff", title: "Buff Damage", section: "Khác", type: "toggle"),
        NovaXFeatureDefinition(id: "misc.sensitivity", title: "Độ nhạy cao", section: "Khác", type: "toggle"),
        NovaXFeatureDefinition(id: "misc.fps", title: "Mở khóa FPS", section: "Khác", type: "toggle"),
        NovaXFeatureDefinition(id: "misc.skill", title: "Không hồi chiêu", section: "Khác", type: "toggle"),
        NovaXFeatureDefinition(id: "misc.ammo", title: "Tăng đạn", section: "Khác", type: "toggle"),
        NovaXFeatureDefinition(id: "misc.damage", title: "Màu sát thương", section: "Khác", type: "toggle"),

        // Màu sắc (7)
        NovaXFeatureDefinition(id: "damage.criticalColor", title: "Màu damage chí mạng", section: "Màu sắc", type: "color", min: 0, max: 10, default: 2, options: colorOptions),
        NovaXFeatureDefinition(id: "damage.normalColor", title: "Màu damage thường", section: "Màu sắc", type: "color", min: 0, max: 10, default: 10, options: colorOptions),
        NovaXFeatureDefinition(id: "damage.iconColor", title: "Màu icon damage", section: "Màu sắc", type: "color", min: 0, max: 10, default: 6, options: colorOptions),
        NovaXFeatureDefinition(id: "colors.fov", title: "Màu FOV", section: "Màu sắc", type: "color", min: 0, max: 10, default: 1, options: colorOptions),
        NovaXFeatureDefinition(id: "colors.line", title: "Màu đường kẻ", section: "Màu sắc", type: "color", min: 0, max: 10, default: 1, options: colorOptions),
        NovaXFeatureDefinition(id: "colors.box", title: "Màu khung", section: "Màu sắc", type: "color", min: 0, max: 10, default: 1, options: colorOptions),
        NovaXFeatureDefinition(id: "colors.skeleton", title: "Màu skeleton", section: "Màu sắc", type: "color", min: 0, max: 10, default: 1, options: colorOptions),

        // Hệ thống (1)
        NovaXFeatureDefinition(id: "settings.restore", title: "Khôi phục tất cả", section: "Hệ thống", type: "toggle")
    ]

    @Published private(set) var nativeRelease: NovaXPatchRelease?
    @Published private(set) var nativeFeatures: [NovaXFeatureDefinition] = FeaturePatchService.defaultFeatures
    @Published private(set) var nativeDesiredState: [String: NovaXRemoteFeatureState] = [:]
    @Published private(set) var nativeActualState: [String: NovaXRemoteFeatureState] = [:]
    @Published private(set) var nativeAssemblyOnline = false
    @Published private(set) var nativeStatusMessage = "Cheat đã sẵn sàng"
    @Published private(set) var catalogError: String?
    @Published private(set) var isNativeLoading = false
    @Published private(set) var isNativeInjecting = false

    /// Per-variant (cả 2 game: ffth và ffmax)
    @Published private(set) var nativeReleaseByVariant: [GamePatchVariant: NovaXPatchRelease] = [:]
    @Published private(set) var nativeDesiredStateByVariant: [GamePatchVariant: [String: NovaXRemoteFeatureState]] = [:]
    @Published private(set) var nativeActualStateByVariant: [GamePatchVariant: [String: NovaXRemoteFeatureState]] = [:]
    @Published private(set) var nativeAssemblyOnlineByVariant: [GamePatchVariant: Bool] = [:]
    @Published private(set) var codepatchModAvailable: [GamePatchVariant: Bool] = [:]
    @Published private(set) var codepatchOriginalAvailable: [GamePatchVariant: Bool] = [:]

    private let baseURL = AppSecurityConfiguration.apiOrigin

    private let cacheDir: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("FeaturePatches", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private let patchProjectsDir: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("PatchProjects", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private let defaults = UserDefaults.standard
    private var catalogApplications: CatalogPatchApplicationRegistry {
        CatalogPatchApplicationRegistry(defaults: .standard, directory: try? PatchProjectLibrary.backupRootURL())
    }
    @Published private(set) var applicationRevision: UInt64 = 0 {
        didSet {
            displayRefreshRevision &+= 1
            displayStates = [:]
        }
    }
    private struct DisplayState: Sendable {
        let state: PatchApplicationState
        let pendingRestore: Bool
    }
    @Published private var displayStates: [String: DisplayState] = [:]
    private var displayRefreshRevision: UInt64 = 0
    private var catalogSyncRevision: UInt64 = 0
    private var catalogAuthenticationRevision: UInt64?
    private var catalogSyncTask: (id: UUID, authenticationRevision: UInt64, task: Task<Void, Never>)?
    private var categoryImageTask: Task<Void, Never>?
    private var nativeSessionToken = ""
    private var nativeSessionExpiresAt: Date?
    private var nativeSessionKey = ""
    private var loadedNativeVariant: GamePatchVariant?

    // MARK: - Patch & Category Image Memory & Disk Cache
    @Published private(set) var categoryImageCache: [Int: UIImage] = [:]
    @Published private(set) var patchImageCache: [Int: UIImage] = [:]

    private let patchImagesDir: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("PatchImages", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private let categoryImagesDir: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("CategoryImages", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private let metadataCacheURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("FeaturePatches_metadata.json")
    }()

    init() {
        // Old unsigned metadata contains passwords/URLs and must not become a
        // fallback when the authenticated protected catalog is unavailable.
        if let oldData = try? Data(contentsOf: metadataCacheURL),
           let old = try? JSONSerialization.jsonObject(with: oldData) as? [String: Any],
           let oldPatches = old["patches"] as? [[String: Any]] {
            for item in oldPatches {
                guard let slug = item["slug"] as? String,
                      slug.range(of: #"^[A-Za-z0-9_-]{1,160}$"#, options: .regularExpression) != nil else { continue }
                // Only files named by the previous catalog are removed; personal
                // projects and rollback originals are not part of this cleanup.
                try? FileManager.default.removeItem(at: cacheDir.appendingPathComponent(slug).appendingPathComponent("patch.3105"))
                try? FileManager.default.removeItem(at: patchProjectsDir.appendingPathComponent(slug + ".3105"))
            }
        }
        try? FileManager.default.removeItem(at: metadataCacheURL)
        let staging = FileManager.default.temporaryDirectory.appendingPathComponent("NovaXProtectedStaging", isDirectory: true)
        try? FileManager.default.removeItem(at: staging)
    }

    private func loadCachedMetadata() {
        guard FileManager.default.fileExists(atPath: metadataCacheURL.path),
              let data = try? Data(contentsOf: metadataCacheURL) else { return }
        do {
            struct CachedPayload: Codable {
                let categories: [PatchCategory]
                let patches: [PatchItem]
            }
            let payload = try JSONDecoder().decode(CachedPayload.self, from: data)
            self.categories = payload.categories
            self.patches = payload.patches
            preloadCategoryImages()
        } catch {
            print("[FeaturePatch] error loading cached metadata: \(error)")
        }
    }

    private func saveCachedMetadata() {
        struct CachedPayload: Codable {
            let categories: [PatchCategory]
            let patches: [PatchItem]
        }
        let payload = CachedPayload(categories: categories, patches: patches)
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: metadataCacheURL)
        }
    }

    // MARK: - Auth Headers

    private func authHeaders(_ auth: AuthManager) -> [String: String] {
        [
            "X-Auth-Key": auth.licenseKey,
            "X-Auth-HWID": auth.hwid
        ]
    }

    private func authorizedRequest(_ url: URL, auth: AuthManager) throws -> URLRequest {
        try SecureAPIClient.validateURL(url)
        var request = URLRequest(url: url)
        for (key, value) in authHeaders(auth) {
            request.setValue(value, forHTTPHeaderField: key)
        }
        return request
    }

    private func requireSecureControlNetwork() async throws {
        do {
            try await NetworkSecurityGuard.shared.requireSafeConnection()
        } catch let securityError as NetworkSecurityError {
            throw NovaXControlError.message(
                securityError.errorDescription ?? "Lỗi hệ thống mạng. Hãy tắt proxy VPN rồi thử lại."
            )
        }
    }

    // MARK: - Slug Safety

    private func safeSlug(_ slug: String) -> String {
        slug.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
            .replacingOccurrences(of: "..", with: "_")
            .replacingOccurrences(of: "\n", with: "_")
            .replacingOccurrences(of: "\r", with: "_")
            .replacingOccurrences(of: "\0", with: "_")
    }

    // MARK: - Sync

    func syncFromServer(auth: AuthManager) async {
        guard auth.authState == .verified else {
            print("[FeaturePatch] sync blocked: not authenticated")
            return
        }

        let authenticationRevision = auth.authenticationRevision
        if let current = catalogSyncTask, current.authenticationRevision == authenticationRevision {
            await current.task.value
            return
        }
        catalogSyncTask?.task.cancel()
        let id = UUID()
        let task = Task { @MainActor in
            guard !Task.isCancelled, auth.authState == .verified,
                  auth.authenticationRevision == authenticationRevision else { return }
            await self.performCatalogSync(auth: auth)
        }
        catalogSyncTask = (id, authenticationRevision, task)
        await task.value
        if catalogSyncTask?.id == id { catalogSyncTask = nil }
    }

    /// Clear only in-memory catalog context. Transaction associations and the
    /// backups needed to restore a previously applied patch remain untouched.
    func invalidateCatalog() {
        catalogSyncRevision &+= 1
        catalogSyncTask?.task.cancel()
        catalogSyncTask = nil
        categoryImageTask?.cancel()
        categoryImageTask = nil
        catalogAuthenticationRevision = nil
        categories = []; patches = []
        categoryImageCache = [:]
        patchImageCache = [:]
        displayRefreshRevision &+= 1
        displayStates = [:]
        catalogError = nil
        isLoading = false
    }

    /// Preparation is scoped to targets from this license's successful catalog.
    /// Empty and unavailable catalogs have different meanings at the access gate.
    func preparationTargets(auth: AuthManager) async throws -> [String] {
        guard auth.authState == .verified else { throw FeaturePatchError.notAuthenticated }
        let revision = auth.authenticationRevision
        if let catalog = try? await ProtectedDownloadService.shared.fetchForgeCatalog(auth: auth),
           let bundleID = catalog["bundle_id"] as? String,
           AppSecurityConfiguration.isValidProtectedBundleID(bundleID) {
            try Task.checkCancellation()
            guard auth.authState == .verified, auth.authenticationRevision == revision else {
                throw FeaturePatchError.notAuthenticated
            }
            return [bundleID]
        }
        if catalogAuthenticationRevision != revision || catalogError != nil {
            await syncFromServer(auth: auth)
        }
        try Task.checkCancellation()
        guard auth.authState == .verified, auth.authenticationRevision == revision else {
            throw FeaturePatchError.notAuthenticated
        }
        guard catalogAuthenticationRevision == revision, catalogError == nil else {
            throw NovaXControlError.message(catalogError
                ?? "Chưa tải được danh mục đã xác thực để chuẩn bị ứng dụng đích. Hãy kiểm tra kết nối rồi thử lại.")
        }
        return Array(Set(try patches.map { patch in
            guard let variant = patch.artifactVariant,
                  let bundleID = AppSecurityConfiguration.protectedBundleID(forVariant: variant) else {
                throw ProtectedDownloadError.invalidResponse
            }
            return bundleID
        })).sorted()
    }

    private func performCatalogSync(auth: AuthManager) async {

        let authRevision = auth.authenticationRevision
        catalogSyncRevision &+= 1
        let syncRevision = catalogSyncRevision
        isLoading = true
        catalogError = nil
        defer { if catalogSyncRevision == syncRevision { isLoading = false } }

        do {
            let data = try await ProtectedDownloadService.shared.sync(auth: auth)
            guard !Task.isCancelled, auth.authState == .verified, auth.authenticationRevision == authRevision,
                  catalogSyncRevision == syncRevision else {
                throw FeaturePatchError.notAuthenticated
            }
            let response = try JSONDecoder().decode(PatchSyncResponse.self, from: data)
            guard response.success else {
                throw ProtectedDownloadError.invalidResponse
            }

            guard response.patches.allSatisfy({
                $0.artifactID != nil && $0.password == nil && $0.fileUrl.isEmpty
                    && AppSecurityConfiguration.protectedBundleID(forVariant: $0.artifactVariant ?? "") != nil
            }) else {
                throw ProtectedDownloadError.invalidResponse
            }

            // Preserve old slug associations before adopting renamed metadata.
            for previous in patches { _ = patchStorageSlug(previous) }
            for incoming in response.patches { _ = patchStorageSlug(incoming) }
            categories = response.categories
            patches = response.patches
            catalogAuthenticationRevision = authRevision
            // Publish the catalog before scheduling its snapshot. A view task
            // started during login must never replace new states with an old
            // or empty catalog snapshot and leave the controls waiting forever.
            applicationRevision &+= 1
            await refreshDisplayStates(for: response.patches)
            guard !Task.isCancelled, auth.authState == .verified,
                  auth.authenticationRevision == authRevision, catalogSyncRevision == syncRevision else { return }
            print("[FeaturePatch] sync OK: \(categories.count) categories, \(patches.count) patches")

            // Images are decorative and must not delay authenticated target
            // preparation. Their work is canceled when this catalog is replaced.
            categoryImageTask?.cancel()
            categoryImageTask = Task { @MainActor [weak self, weak auth] in
                for category in response.categories {
                    guard let self, let auth, !Task.isCancelled,
                          auth.authState == .verified, auth.authenticationRevision == authRevision,
                          self.catalogSyncRevision == syncRevision else { return }
                    await self.downloadCategoryImageIfNeeded(category)
                }
                for patch in response.patches {
                    guard let self, let auth, !Task.isCancelled,
                          auth.authState == .verified, auth.authenticationRevision == authRevision,
                          self.catalogSyncRevision == syncRevision else { return }
                    await self.downloadPatchImageIfNeeded(patch)
                }
            }
        } catch {
            guard !Task.isCancelled, auth.authenticationRevision == authRevision, catalogSyncRevision == syncRevision else { return }
            categories = []; patches = []
            catalogAuthenticationRevision = nil
            catalogError = error.localizedDescription
            nativeStatusMessage = error.localizedDescription
            print("[FeaturePatch] protected catalog unavailable")
        }
    }

    // MARK: - Download

    func downloadPatch(_ patch: PatchItem, auth: AuthManager) async throws -> URL {
        guard auth.authState == .verified else {
            throw FeaturePatchError.notAuthenticated
        }

        let data = try await ProtectedDownloadService.shared.download(patch, auth: auth)
        do {
            var dir = FileManager.default.temporaryDirectory.appendingPathComponent("NovaXProtectedStaging", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.complete])
            var values = URLResourceValues(); values.isExcludedFromBackup = true
            try dir.setResourceValues(values)
            let file = dir.appendingPathComponent(UUID().uuidString + ".3105")
            try data.write(to: file, options: [.atomic, .completeFileProtection])
            return file
        } catch { throw PatchOperationError.wrap(error, at: .staging) }
    }

    // MARK: - Apply / Restore

    /// Cancel only before a file commit is admitted. Keeping this task alive
    /// until the awaited worker actually returns also keeps its staging and gate.
    func cancelPatchOperation(identity: String) {
        guard var progress = patchOperation, progress.identity == identity, progress.canCancel else { return }
        progress.cancellationPending = true
        patchOperation = progress
        cancelCatalogOperation?()
    }

    private func updatePatchOperation(_ stage: FeaturePatchOperationProgress.Stage) {
        guard var progress = patchOperation else { return }
        progress.stage = stage
        patchOperation = progress
    }

    private func withCatalogOperation<T: Sendable>(
        _ patch: PatchItem, operation: @escaping @MainActor () async throws -> T
    ) async throws -> T {
        guard patchOperation == nil else { throw FeaturePatchError.operationInProgress }
        try Task.checkCancellation()
        let id = UUID()
        patchOperation = FeaturePatchOperationProgress(id: id, identity: patch.downloadIdentity, stage: .waiting)
        let task = Task { @MainActor in try await operation() }
        cancelCatalogOperation = { task.cancel() }
        defer {
            if patchOperation?.id == id {
                patchOperation = nil
                cancelCatalogOperation = nil
            }
        }
        return try await withTaskCancellationHandler(operation: { try await task.value },
                                                    onCancel: { task.cancel() })
    }

    func applyPatch(_ patch: PatchItem, auth: AuthManager) async throws {
        try await withCatalogOperation(patch) {
            try await withExclusivePatchOperation { operationID in
                try await self.applyPatchInOperation(patch, auth: auth, operationID: operationID)
            }
        }
    }

    private func applyPatchInOperation(_ patch: PatchItem, auth: AuthManager, operationID: UUID) async throws {
        try await PatchFilesystemGate.shared.validate(operationID)
        guard auth.authState == .verified else {
            throw FeaturePatchError.notAuthenticated
        }

        try requirePatchEnableAllowed(patch)
        let authRevision = auth.authenticationRevision
        defer { applicationRevision &+= 1 }
        var stage = PatchOperationStage.download
        updatePatchOperation(.download)
        do {
            print("[FeaturePatch] applying patch: \(patch.name) (slug: \(patch.slug))")
            // Remove only this catalog item's old reusable download from pre-v2.
            try? FileManager.default.removeItem(at: localPatchURL(patch))
            let cachedURL = try await downloadPatch(patch, auth: auth)
            defer { try? FileManager.default.removeItem(at: cachedURL) }
            guard auth.authState == .verified, auth.authenticationRevision == authRevision else { throw FeaturePatchError.notAuthenticated }
            let slug = patchStorageSlug(patch)
            stage = .decode
            updatePatchOperation(.decode)
            let data = try Data(contentsOf: cachedURL)
            let decoded = try PatchPackageCodec.decode(data, password: nil)
            var project = decoded.project
            project.isPrivate = true
            stage = .target
            updatePatchOperation(.target)
            guard AppSecurityConfiguration.permitsProtectedPackage(
                variant: patch.artifactVariant ?? "", bundleIDs: project.allBundleIdentifiers) else {
                throw ProtectedDownloadError.invalidResponse
            }
            stage = .access
            updatePatchOperation(.access)
            log("patch engine: iOS=\(AppInfo.versionTuple) build=\(AppInfo.osBuild) worseQueryOS=\(WorseQueryHelper.isOSSupported) worseQueryReady=\(WorseQueryHelper.isAvailable) storage=\(ExploitSupportPolicy.currentStorageMode)")
            guard ExploitSupportPolicy.currentStorageMode != .unsupported else {
                throw WorseQueryError.unsupportedOS(AppInfo.osBuild)
            }
            try Task.checkCancellation()
            guard auth.authState == .verified, auth.authenticationRevision == authRevision else { throw FeaturePatchError.notAuthenticated }
            let useAirLift = StorageEngineCoordinator.shared.isAirLiftActive
            let roots: [String: URL]?
            if useAirLift {
                roots = nil
            } else {
                stage = .target
                updatePatchOperation(.target)
                // MainActor service calls hop back to MainActor even when the
                // View used Task.detached. Discover before entering the commit.
                roots = try await DevicePatchService.prepareContainers(bundleIDs: project.allBundleIdentifiers)
                stage = .access
                updatePatchOperation(.access)
                try Task.checkCancellation()
                guard auth.authState == .verified, auth.authenticationRevision == authRevision else {
                    throw FeaturePatchError.notAuthenticated
                }
            }
            // Container discovery may be slow; acquire a fresh network lease
            // only after it completes, immediately before admitting writes.
            let networkGeneration = try await NetworkAccessGate.shared.requireAllowed()
            try await AppIntegrityRuntime.shared.requireAllowed(force:true)
            try Task.checkCancellation()
            try NetworkAccessGate.shared.validateGeneration(networkGeneration)
            guard auth.authState == .verified, auth.authenticationRevision == authRevision else { throw FeaturePatchError.notAuthenticated }
            stage = .write
            updatePatchOperation(.write)
            // Store the verified project association before writing so an app
            // interruption cannot leave a journal that the OFF switch ignores.
            try catalogApplications.associateDurably(project.id, with: slug)
            try retainRecoveryDescriptor(patch, projectID: project.id)
            if useAirLift {
                try await StorageEngineCoordinator.shared.applyPatchProjectInOperation(project, operationID: operationID,
                    validateAuthorization: {
                        guard auth.authState == .verified, auth.authenticationRevision == authRevision else {
                            throw FeaturePatchError.notAuthenticated
                        }
                    })
            } else {
                let receipt = DevicePatchService.latestReceipt(projectID: project.id)
                if receipt != nil { catalogApplications.markRecoveryRequired(slug) }
                let commitProject = project
                try await DirectPatchExecutor.run(validation: {
                    try NetworkAccessGate.shared.validateGeneration(networkGeneration)
                    guard auth.authState == .verified, auth.authenticationRevision == authRevision else { throw FeaturePatchError.notAuthenticated }
                }) {
                    if let receipt {
                        guard try DevicePatchService.inspectExistingApplication(receipt: receipt, project: commitProject, preparedContainers: roots) == .applied else {
                            throw PatchRestoreError.recoveryRequired
                        }
                    } else {
                        _ = try IntegrityCommitBarrier.withCommit { try DevicePatchService.apply(project: commitProject, preparedContainers: roots, allowOverlap: true) }
                    }
                }
                guard auth.authState == .verified, auth.authenticationRevision == authRevision else { throw FeaturePatchError.notAuthenticated }
            }
            guard auth.authState == .verified, auth.authenticationRevision == authRevision else { throw FeaturePatchError.notAuthenticated }
            catalogApplications.markApplied(slug)
            print("[FeaturePatch] protected patch applied successfully")
        } catch {
            let failure = PatchOperationError.wrap(error, at: stage)
            log("feature apply failed stage=\(failure.stage.rawValue), error=\(String(reflecting: type(of: failure.underlying)))")
            throw failure
        }
    }

    func restorePatch(_ patch: PatchItem, auth: AuthManager) async throws {
        try await withCatalogOperation(patch) {
            try await withExclusivePatchOperation { operationID in
                try await self.restorePatchInOperation(patch, auth: auth, operationID: operationID)
            }
        }
    }

    /// Keep the restore API strict. An explicit OFF request can instead retain
    /// recovery evidence and persist only the user's catalog toggle choice.
    func disablePatch(_ patch: PatchItem, auth: AuthManager,
                      allowChangedTargets: Bool = false) async throws -> PatchDisableOutcome {
        try await withCatalogOperation(patch) {
          try await withExclusivePatchOperation { operationID in
            guard auth.authState == .verified else { throw FeaturePatchError.notAuthenticated }
            let authRevision = auth.authenticationRevision
            do {
                try await self.restorePatchInOperation(patch, auth: auth, operationID: operationID,
                    allowChangedTargets: allowChangedTargets)
                return .restored
            } catch {
                try Task.checkCancellation()
                if error is CancellationError || (error as? URLError)?.code == .cancelled { throw error }
                guard auth.authState == .verified, auth.authenticationRevision == authRevision else {
                    throw FeaturePatchError.notAuthenticated
                }
                if case FeaturePatchError.notAuthenticated = error { throw error }
                let failure = error as NSError
                log("feature disable pending recovery: type=\(String(reflecting: type(of: error))) domain=\(failure.domain) code=\(failure.code)")
                let slug = self.patchStorageSlug(patch)
                self.catalogApplications.markDisabledWithoutRestore(slug, binding: self.patchDisableBinding(for: slug))
                self.applicationRevision &+= 1
                return .disabledWithoutRestore
            }
          }
        }
    }

    private func patchDisableBinding(for slug: String) -> String {
        guard let projectID = catalogApplications.projectID(for: slug) else { return "unresolved" }
        // A known journal is the stable direct-transaction identity. Repairing
        // its auxiliary sidecar must not undo the user's explicit OFF choice.
        if let receipt = DevicePatchService.latestReceipt(projectID: projectID) {
            return projectID.uuidString + ":journal:" + receipt.id.uuidString
        }
        let record = try? StorageEngineCoordinator.shared.applicationStore().read(projectID)
        if let journalID = record?.journalID {
            return projectID.uuidString + ":journal:" + journalID.uuidString
        }
        let operationID = record?.operationID.uuidString ?? "unknown-operation"
        return projectID.uuidString + ":operation:" + operationID
    }

    func isPatchDisabledPendingRestore(_ patch: PatchItem) -> Bool {
        let slug = patchStorageSlug(patch)
        return catalogApplications.isDisabledWithoutRestore(slug, binding: patchDisableBinding(for: slug))
            && patchApplicationState(patch).requiresRestore
    }

    func isPatchToggleOn(_ patch: PatchItem) -> Bool {
        patchApplicationState(patch).requiresRestore && !isPatchDisabledPendingRestore(patch)
    }

    private func requirePatchEnableAllowed(_ patch: PatchItem) throws {
        // Check before downloading/associating a new release. The old journal
        // remains the owner of its backup until file recovery actually succeeds.
        if catalogApplications.hasPendingDisable(patchStorageSlug(patch)),
           patchApplicationState(patch).requiresRestore {
            throw PatchRestoreError.disabledPendingRestore
        }
    }

    private func restorePatchInOperation(_ patch: PatchItem, auth: AuthManager, operationID: UUID,
                                         allowChangedTargets: Bool = false) async throws {
        try await PatchFilesystemGate.shared.validate(operationID)
        guard auth.authState == .verified else { throw FeaturePatchError.notAuthenticated }
        updatePatchOperation(.access)
        let authRevision = auth.authenticationRevision
        defer { applicationRevision &+= 1 }
        let slug = patchStorageSlug(patch)
        let destURL = patchProjectsDir.appendingPathComponent("\(slug).3105")
        var projectID = catalogApplications.projectID(for: slug)
        if projectID == nil && FileManager.default.fileExists(atPath: destURL.path),
           let data = try? Data(contentsOf: destURL),
           let summary = try? PatchPackageCodec.inspect(data) {
            projectID = summary.packageID
        }

        guard let validProjectID = projectID else { throw PatchRestoreError.missingReceipt }
        let receipt = DevicePatchService.latestReceipt(projectID: validProjectID)
        let record = try StorageEngineCoordinator.shared.applicationStore().read(validProjectID)
        let journalState = DevicePatchService.recordedApplicationState(projectID: validProjectID)
        try PatchEngineApplicationStore.requireDirectRestore(record: record, receiptID: receipt?.id,
            journal: journalState,
            legacyAirLift: defaults.bool(forKey: "airlift.applied.\(validProjectID.uuidString)"))
        // Provenance chooses the restore mechanism. The current provider still
        // must be able to execute that mechanism; no raw fallback is permitted.
        guard !StorageEngineCoordinator.shared.isAirLiftActive else {
            throw PatchEngineStateError.restoreProviderUnavailable
        }
        // Restoring a verified local backup does not fetch protected content.
        // Keep logout/license-change revocation, but allow recovery offline.
        try Task.checkCancellation()
        guard auth.authState == .verified, auth.authenticationRevision == authRevision else { throw FeaturePatchError.notAuthenticated }
        if let receipt {
            try await AppIntegrityRuntime.shared.requireAllowed(force:true)
            updatePatchOperation(.target)
            let roots = try await DevicePatchService.prepareContainers(receipt: receipt)
            try Task.checkCancellation()
            guard auth.authState == .verified, auth.authenticationRevision == authRevision else {
                throw FeaturePatchError.notAuthenticated
            }
            updatePatchOperation(.restore)
            try await DirectPatchExecutor.run(requiresNetwork: false, validation: {
                guard auth.authState == .verified, auth.authenticationRevision == authRevision else { throw FeaturePatchError.notAuthenticated }
            }) {
                try IntegrityCommitBarrier.withCommit {
                    try DevicePatchService.restore(receipt: receipt, allowChangedTargets: allowChangedTargets, preparedContainers: roots)
                }
            }
        } else if DevicePatchService.recordedApplicationState(projectID: validProjectID) != .off {
            throw PatchRestoreError.missingReceipt
        }
        if ExploitSupportPolicy.currentEffectiveAccessProvider == .hotdog && HotdogHelper.isScopeSupported(for: destURL.path) {
            try? HotdogHelper.withSandboxAccess(for: destURL.path) {
                try FileManager.default.removeItem(at: destURL)
            }
        } else if WorseQueryHelper.isAvailable && WorseQueryHelper.isScopeSupported(for: destURL.path) {
            try? WorseQueryHelper.removeItem(at: destURL.path)
        } else {
            try? FileManager.default.removeItem(at: destURL)
        }
        catalogApplications.clear(slug)
        print("[FeaturePatch] restored via DevicePatchService")
    }

    func isPatchApplied(_ patch: PatchItem) -> Bool {
        patchApplicationState(patch).requiresRestore
    }

    private func retainRecoveryDescriptor(_ patch: PatchItem, projectID: UUID) throws {
        let root = try PatchProjectLibrary.backupRootURL().appendingPathComponent(".catalog-recovery", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try JSONEncoder().encode(patch).write(to: root.appendingPathComponent(projectID.uuidString + ".json"),
            options: [.atomic, .completeFileProtection])
    }

    /// Disk journals own recovery even after a catalog item is hidden, retargeted
    /// or its preference association disappears. This never authorizes a new ON.
    var recoveryItems: [CatalogRecoveryItem] {
        _ = applicationRevision
        guard let root = try? PatchProjectLibrary.backupRootURL(),
              let urls = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return [] }
        var ids = Set(urls.compactMap { UUID(uuidString: $0.lastPathComponent) })
        if let records = try? FileManager.default.contentsOfDirectory(at: root.appendingPathComponent(".engine-applications"), includingPropertiesForKeys: nil) {
            ids.formUnion(records.compactMap { UUID(uuidString: $0.deletingPathExtension().lastPathComponent) })
        }
        return ids.compactMap { id in
            guard let state = StorageEngineCoordinator.shared.projectApplicationState(id), state.requiresRestore else { return nil }
            let descriptor = root.appendingPathComponent(".catalog-recovery/" + id.uuidString + ".json")
            let patch = (try? Data(contentsOf: descriptor)).flatMap { try? JSONDecoder().decode(PatchItem.self, from: $0) }
            return CatalogRecoveryItem(id: id, name: patch?.name ?? "Bản sao lưu \(id.uuidString.prefix(8))", state: state)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func restoreRecoveryItem(_ item: CatalogRecoveryItem, auth: AuthManager,
                             allowChangedTargets: Bool = false) async throws {
        try await withExclusivePatchOperation { operationID in
            guard auth.authState == .verified else { throw FeaturePatchError.notAuthenticated }
            let revision = auth.authenticationRevision
            let record = try StorageEngineCoordinator.shared.applicationStore().read(item.id)
            let receipt = DevicePatchService.latestReceipt(projectID: item.id)
            try PatchEngineApplicationStore.requireDirectRestore(record: record, receiptID: receipt?.id,
                journal: DevicePatchService.recordedApplicationState(projectID: item.id),
                legacyAirLift: self.defaults.bool(forKey: "airlift.applied.\(item.id.uuidString)"))
            guard !StorageEngineCoordinator.shared.isAirLiftActive, let receipt else {
                throw PatchEngineStateError.restoreProviderUnavailable
            }
            let roots = try await DevicePatchService.prepareContainers(receipt: receipt)
            try await PatchFilesystemGate.shared.validate(operationID)
            try await DirectPatchExecutor.run(requiresNetwork: false, validation: {
                guard auth.authState == .verified, auth.authenticationRevision == revision else {
                    throw FeaturePatchError.notAuthenticated
                }
            }) {
                try DevicePatchService.restore(receipt: receipt, allowChangedTargets: allowChangedTargets,
                    preparedContainers: roots)
            }
            self.applicationRevision &+= 1
        }
    }

    func exportRecoveryItem(_ item: CatalogRecoveryItem, password: String) async throws -> URL {
        try await withExclusivePatchOperation { _ in
            try await Task.detached(priority: .userInitiated) {
                try PatchProjectLibrary.exportRecovery(projectID: item.id, password: password)
            }.value
        }
    }

    func importRecovery(from url: URL, password: String) async throws {
        try await withExclusivePatchOperation { _ in
            try await Task.detached(priority: .userInitiated) {
                try PatchProjectLibrary.importRecovery(from: url, password: password)
            }.value
            self.applicationRevision &+= 1
        }
    }

    func patchApplicationState(_ patch: PatchItem) -> PatchApplicationState {
        catalogApplications.state(for: patchStorageSlug(patch)) { projectID in
            StorageEngineCoordinator.shared.projectApplicationState(projectID)
        }
    }

    // SwiftUI reads memory only. Journal discovery/decoding is performed once
    // on a worker after catalog changes or a completed operation.
    func displayApplicationState(_ patch: PatchItem) -> PatchApplicationState {
        displayStates[Self.catalogStorageIdentity(patchID: patch.id, variant: patch.artifactVariant)]?.state ?? .off
    }

    func isDisplayPendingRestore(_ patch: PatchItem) -> Bool {
        displayStates[Self.catalogStorageIdentity(patchID: patch.id, variant: patch.artifactVariant)]?.pendingRestore ?? false
    }

    func isDisplayToggleOn(_ patch: PatchItem) -> Bool {
        displayApplicationState(patch).requiresRestore && !isDisplayPendingRestore(patch)
    }

    func isDisplayStateReady(_ patch: PatchItem) -> Bool {
        displayStates[Self.catalogStorageIdentity(patchID: patch.id, variant: patch.artifactVariant)] != nil
    }

    func refreshDisplayStates() async {
        await refreshDisplayStates(for: patches)
    }

    private func refreshDisplayStates(for items: [PatchItem]) async {
        displayRefreshRevision &+= 1
        let revision = displayRefreshRevision
        let states = await Task.detached(priority: .userInitiated) {
            var result: [String: DisplayState] = [:]
            let defaults = UserDefaults.standard
            let root = try? PatchProjectLibrary.backupRootURL()
            let registry = CatalogPatchApplicationRegistry(defaults: defaults, directory: root)
            for patch in items {
                if Task.isCancelled { return result }
                let identity = Self.catalogStorageIdentity(patchID: patch.id, variant: patch.artifactVariant)
                let projectID = registry.projectID(for: identity)
                let state = registry.state(for: identity) { id in
                    guard let root else { return .recoveryRequired }
                    do {
                        return PatchEngineApplicationStore.reconcile(
                            record: try PatchEngineApplicationStore(backupRoot: root).read(id),
                            journal: PatchTransaction.latestRecordedApplicationState(projectID: id, backupRoot: root),
                            legacyAirLift: defaults.bool(forKey: "airlift.applied.\(id.uuidString)"))
                    } catch { return .recoveryRequired }
                }
                let binding: String
                if let projectID, let root {
                    if let receipt = PatchTransaction.latestReceipt(projectID: projectID, backupRoot: root) {
                        binding = projectID.uuidString + ":journal:" + receipt.id.uuidString
                    } else {
                        let record = try? PatchEngineApplicationStore(backupRoot: root).read(projectID)
                        if let journalID = record?.journalID {
                            binding = projectID.uuidString + ":journal:" + journalID.uuidString
                        } else {
                            binding = projectID.uuidString + ":operation:" + (record?.operationID.uuidString ?? "unknown-operation")
                        }
                    }
                } else { binding = "unresolved" }
                result[identity] = DisplayState(state: state,
                    pendingRestore: state.requiresRestore && registry.isDisabledWithoutRestore(identity, binding: binding))
            }
            return result
        }.value
        guard revision == displayRefreshRevision, !Task.isCancelled else { return }
        displayStates = states
    }

    func isPatchDownloaded(_ patch: PatchItem) -> Bool {
        false // protected plaintext is never retained as a reusable download
    }

    // MARK: - Cache Paths

    nonisolated static func catalogStorageIdentity(patchID: Int, variant: String?) -> String {
        let value = variant ?? "legacy"
        let target: String
        if value.hasPrefix("bundle:") {
            // A valid 255-byte Bundle ID plus catalog prefix/extension exceeds
            // common filesystem component limits. Keep exact, case-sensitive
            // target binding in a fixed-size digest instead of truncating it.
            target = "bundle_" + SHA256.hash(data: Data(value.utf8))
                .map { String(format: "%02x", $0) }.joined()
        } else {
            target = value
        }
        return "catalog_\(patchID)_" + target
    }

    private func patchStorageSlug(_ patch: PatchItem) -> String {
        let stable = safeSlug(Self.catalogStorageIdentity(patchID: patch.id, variant: patch.artifactVariant))
        let previousStable = safeSlug("catalog_\(patch.id)_" + (patch.artifactVariant ?? "legacy"))
        let legacy = safeSlug(patch.slug + "_" + (patch.artifactVariant ?? "legacy"))
        catalogApplications.migrateIdentity(from: legacy, to: stable)
        catalogApplications.migrateIdentity(from: previousStable, to: stable)
        return stable
    }

    private func cachePath(for patch: PatchItem) -> URL {
        cacheDir.appendingPathComponent(patchStorageSlug(patch), isDirectory: true)
    }

    private func localPatchURL(_ patch: PatchItem) -> URL {
        cachePath(for: patch).appendingPathComponent("patch.3105")
    }

    private func localPatchImageURL(for patchId: Int) -> URL {
        patchImagesDir.appendingPathComponent("patch_\(patchId).jpg")
    }

    private func localImageURL(_ patch: PatchItem) -> URL {
        localPatchImageURL(for: patch.id)
    }

    // MARK: - Category Image Caching & Retrieval

    private func fullImageURL(for urlString: String) -> URL? {
        guard !urlString.isEmpty else { return nil }
        if urlString.hasPrefix("http://") || urlString.hasPrefix("https://") {
            return URL(string: urlString)
        }
        let cleanBase = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let cleanPath = urlString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return URL(string: "\(cleanBase)/\(cleanPath)")
    }

    private func localCategoryImageURL(for categoryId: Int) -> URL {
        categoryImagesDir.appendingPathComponent("cat_\(categoryId).jpg")
    }

    func categoryImage(for categoryId: Int) -> UIImage? {
        categoryImageCache[categoryId]
    }

    func preloadCategoryImages() {
        // Decorative loading is owned by the single catalog image task.
    }

    func preloadPatchImages() {
        // Rendering never performs disk I/O or starts duplicate image tasks.
    }

    nonisolated private static func preparedThumbnail(_ image: UIImage) -> UIImage {
        let longest = max(image.size.width, image.size.height)
        guard longest > 0 else { return image }
        let ratio = min(1, 160 / longest)
        let size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    /// Revoking access tears down this download's own socket/session. Register
    /// before the final generation check so a concurrent revocation either
    /// fails that check or permanently invalidates this session before dispatch.
    private func downloadCatalogImage(_ remoteURL: URL) async throws -> (Data, URLResponse) {
        try await AppIntegrityRuntime.shared.requireAllowed(force: true)
        try NetworkSecurityGuard.requireNoSystemProxy()
        let generation = try await NetworkAccessGate.shared.requireAllowed()
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        let session = URLSession(configuration: config,
                                 delegate: CertPinningDelegate.shared, delegateQueue: nil)
        let notifications = NotificationCenter.default
        let observer = notifications.addObserver(forName: .novaxNetworkAccessInvalidated,
            object: nil, queue: nil) { _ in session.invalidateAndCancel() }
        defer {
            notifications.removeObserver(observer)
            session.invalidateAndCancel()
        }
        try Task.checkCancellation()
        try NetworkAccessGate.shared.validateGeneration(generation)
        try NetworkSecurityGuard.requireNoSystemProxy()
        let result = try await withTaskCancellationHandler(operation: {
            try await session.data(from: remoteURL)
        }, onCancel: { session.invalidateAndCancel() })
        try Task.checkCancellation()
        try await AppIntegrityRuntime.shared.requireAllowed(force: true)
        try NetworkSecurityGuard.requireNoSystemProxy()
        try NetworkAccessGate.shared.validateGeneration(generation)
        return result
    }

    func downloadCategoryImageIfNeeded(_ category: PatchCategory, force: Bool = false) async {
        guard !category.imageUrl.isEmpty else { return }
        let localURL = localCategoryImageURL(for: category.id)
        let lastURL = defaults.string(forKey: "cat_img_url_\(category.id)")

        if !force && lastURL == category.imageUrl {
            if categoryImageCache[category.id] != nil {
                return
            }
            let diskImage = await Task.detached(priority: .utility) {
                UIImage(contentsOfFile: localURL.path).map(Self.preparedThumbnail)
            }.value
            if !Task.isCancelled, let diskImage {
                categoryImageCache[category.id] = diskImage
                return
            }
        }

        guard let remoteURL = fullImageURL(for: category.imageUrl) else { return }
        do {
            let (data, response) = try await downloadCatalogImage(remoteURL)
            guard !Task.isCancelled, let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode), data.count <= 8 * 1024 * 1024 else { return }
            let decoded = await Task.detached(priority: .utility) { () -> UIImage? in
                guard let image = UIImage(data: data) else { return nil }
                let thumbnail = Self.preparedThumbnail(image)
                try? data.write(to: localURL, options: .atomic)
                return thumbnail
            }.value
            if !Task.isCancelled, let image = decoded {
                defaults.set(category.imageUrl, forKey: "cat_img_url_\(category.id)")
                categoryImageCache[category.id] = image
                print("[FeaturePatch] category image downloaded & cached: \(category.name) (ID: \(category.id))")
            }
        } catch {
            print("[FeaturePatch] category image unavailable (IM01)")
        }
    }

    func downloadPatchImageIfNeeded(_ patch: PatchItem, force: Bool = false) async {
        guard !patch.imageUrl.isEmpty else { return }
        let localURL = localImageURL(patch)
        let lastURL = defaults.string(forKey: "patch_img_url_\(patch.id)")

        if !force && lastURL == patch.imageUrl {
            if patchImageCache[patch.id] != nil {
                return
            }
            let diskImage = await Task.detached(priority: .utility) {
                UIImage(contentsOfFile: localURL.path).map(Self.preparedThumbnail)
            }.value
            if !Task.isCancelled, let diskImage {
                patchImageCache[patch.id] = diskImage
                return
            }
        }

        guard let remoteURL = fullImageURL(for: patch.imageUrl) else { return }
        do {
            let (data, response) = try await downloadCatalogImage(remoteURL)
            guard !Task.isCancelled, let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode), data.count <= 8 * 1024 * 1024 else { return }
            let decoded = await Task.detached(priority: .utility) { () -> UIImage? in
                guard let image = UIImage(data: data) else { return nil }
                let thumbnail = Self.preparedThumbnail(image)
                try? data.write(to: localURL, options: .atomic)
                return thumbnail
            }.value
            if !Task.isCancelled, let image = decoded {
                defaults.set(patch.imageUrl, forKey: "patch_img_url_\(patch.id)")
                patchImageCache[patch.id] = image
                print("[FeaturePatch] patch image downloaded & cached: \(patch.name) (ID: \(patch.id))")
            }
        } catch {
            print("[FeaturePatch] patch image unavailable (IM02)")
        }
    }

    // MARK: - Patch Image Retrieval

    func cachedImage(for patch: PatchItem) -> UIImage? {
        patchImageCache[patch.id] ?? categoryImage(for: patch.categoryId)
    }

    // MARK: - NovaX Native Patch Menu

    private var novaProductSecret: String {
        AppSecurityConfiguration.productSecret
    }

    private func parseISODate(_ value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }

    private func serverMessage(from data: Data, fallback: String) -> String {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return fallback }
        if let message = object["message"] as? String, !message.isEmpty {
            let lower = message.lowercased()
            if lower.contains("/") || lower.contains("\\") || lower.contains("assembly") ||
               lower.contains("patch") || lower.contains("file") || lower.contains("dir") ||
               lower.contains("container") || Self.containsSensitiveCodePatchPath(in: lower) {
                return fallback
            }
            return message
        }
        if let code = object["code"] as? String, !code.isEmpty {
            let lower = code.lowercased()
            if lower.contains("/") || lower.contains("\\") || lower.contains("assembly") ||
               lower.contains("patch") || lower.contains("file") || lower.contains("dir") ||
               lower.contains("container") || Self.containsSensitiveCodePatchPath(in: lower) {
                return fallback
            }
            return code
        }
        return fallback
    }

    private func ensureNativeSession(auth: AuthManager, force: Bool = false) async throws {
        guard auth.authState == .verified, !auth.licenseKey.isEmpty else {
            throw NovaXControlError.message("Vui lòng đăng nhập NovaX trước")
        }
        if !force,
           !nativeSessionToken.isEmpty,
           nativeSessionKey.caseInsensitiveCompare(auth.licenseKey) == .orderedSame,
           let expires = nativeSessionExpiresAt,
           expires.timeIntervalSinceNow > 30 {
            return
        }

        guard let url = URL(string: "\(baseURL)/api/novax/login") else {
            throw NovaXControlError.message("URL máy chủ không hợp lệ")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "key": auth.licenseKey,
            "product": novaProductSecret,
            "hwid": auth.hwid
        ])

        let (data, response) = try await SecureAPIClient.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NovaXControlError.message("Phản hồi đăng nhập phiên không hợp lệ")
        }
        guard (200..<300).contains(http.statusCode), json["success"] as? Bool == true else {
            throw NovaXControlError.message(serverMessage(from: data, fallback: "Không thể tạo phiên NovaX"))
        }

        let code = json["code"] as? String ?? ""
        let responseKey = json["key"] as? String ?? ""
        let type = json["type"] as? String ?? ""
        let expiresAt = json["expires_at"] as? String ?? ""
        let sessionToken = json["app_session_token"] as? String ?? ""
        let sessionExpires = json["session_expires_at"] as? String ?? ""
        let serverTime = json["server_time"] as? String ?? ""
        let receivedHMAC = json["hmac"] as? String ?? ""
        let message = "true|\(code)|\(responseKey)|\(type)|\(expiresAt)|\(sessionToken)|\(sessionExpires)|\(serverTime)"
        let expectedHMAC = HMACUtils.compute(key: novaProductSecret, message: message)
        guard !sessionToken.isEmpty, !receivedHMAC.isEmpty, receivedHMAC == expectedHMAC else {
            throw NovaXControlError.message("Chữ ký phiên NovaX không hợp lệ")
        }

        nativeSessionToken = sessionToken
        nativeSessionExpiresAt = parseISODate(sessionExpires)
        nativeSessionKey = auth.licenseKey
    }

    private func nativeRequest(_ url: URL, auth: AuthManager, method: String = "GET") -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("Bearer \(nativeSessionToken)", forHTTPHeaderField: "Authorization")
        request.setValue(auth.licenseKey, forHTTPHeaderField: "X-Auth-Key")
        request.setValue(auth.hwid, forHTTPHeaderField: "X-Auth-HWID")
        return request
    }

    func loadNativeMenu(variant: GamePatchVariant, auth: AuthManager, showLoading: Bool = true) async throws {
        if loadedNativeVariant != variant {
            loadedNativeVariant = variant
            nativeRelease = nil
            nativeFeatures = FeaturePatchService.defaultFeatures
            nativeDesiredState = [:]
            nativeActualState = [:]
            nativeAssemblyOnline = false
            nativeStatusMessage = "Đang tải \(variant.shortTitle)..."
        }
        if showLoading { isNativeLoading = true }
        defer { if showLoading { isNativeLoading = false } }
        try await ensureNativeSession(auth: auth)
        guard let url = URL(string: "\(baseURL)/api/novax/menu/\(variant.rawValue)") else {
            throw NovaXControlError.message("URL menu không hợp lệ")
        }
        var request = nativeRequest(url, auth: auth)
        var (data, response) = try await SecureAPIClient.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode == 401 {
            try await ensureNativeSession(auth: auth, force: true)
            request = nativeRequest(url, auth: auth)
            (data, response) = try await SecureAPIClient.shared.data(for: request)
        }
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw NovaXControlError.message(serverMessage(from: data, fallback: "Không thể đồng bộ trạng thái máy chủ"))
        }
        let menu = try JSONDecoder().decode(NovaXMenuResponse.self, from: data)
        guard menu.success else { throw NovaXControlError.message("Máy chủ từ chối yêu cầu") }
        nativeRelease = menu.release
        nativeFeatures = FeaturePatchService.defaultFeatures
        nativeDesiredState = menu.desiredState
        nativeActualState = menu.actualState
        nativeAssemblyOnline = menu.assemblyOnline
        nativeStatusMessage = menu.assemblyOnline ? "Cheat đang hoạt động trong game" : "Chưa vào game"
    }

    func refreshNativeState(variant: GamePatchVariant, auth: AuthManager) async {
        guard loadedNativeVariant == variant,
              let url = URL(string: "\(baseURL)/api/novax/state/\(variant.rawValue)") else { return }
        do {
            try await ensureNativeSession(auth: auth)
            var (data, response) = try await SecureAPIClient.shared.data(for: nativeRequest(url, auth: auth))
            if let http = response as? HTTPURLResponse, http.statusCode == 401 {
                try await ensureNativeSession(auth: auth, force: true)
                (data, response) = try await SecureAPIClient.shared.data(for: nativeRequest(url, auth: auth))
            }
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return }
            let state = try JSONDecoder().decode(NovaXMenuResponse.self, from: data)
            nativeDesiredState = state.desiredState
            nativeActualState = state.actualState
            nativeAssemblyOnline = state.assemblyOnline
            nativeStatusMessage = state.assemblyOnline ? "Cheat đang hoạt động trong game" : "Chưa vào game"
        } catch {
            nativeStatusMessage = "Mất kết nối trạng thái"
        }
    }

    // MARK: - Cả 2 variant cùng lúc (FeaturesView dùng)
    func loadNativeMenuForBothVariants(auth: AuthManager, showLoading: Bool = true) async throws {
        if showLoading { isNativeLoading = true }
        defer { if showLoading { isNativeLoading = false } }
        try await ensureNativeSession(auth: auth)
        // Load song song cả 2 variant
        let variants: [GamePatchVariant] = [.ffth, .ffmax]
        var firstError: Error?
        for v in variants {
            do {
                let menu = try await fetchNativeMenu(variant: v, auth: auth)
                nativeReleaseByVariant[v] = menu.release
                nativeDesiredStateByVariant[v] = menu.desiredState
                nativeActualStateByVariant[v] = menu.actualState
                nativeAssemblyOnlineByVariant[v] = menu.assemblyOnline
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        // Trạng thái server của Assembly đang online là nguồn hiển thị chính.
        // Nếu chưa có Assembly, dùng release đầu tiên chỉ để hiển thị metadata.
        let displayedVariant = variants.first(where: { nativeAssemblyOnlineByVariant[$0] == true })
            ?? variants.first(where: { nativeReleaseByVariant[$0] != nil })
        if let displayedVariant {
            nativeRelease = nativeReleaseByVariant[displayedVariant]
            nativeFeatures = FeaturePatchService.defaultFeatures
            nativeDesiredState = nativeDesiredStateByVariant[displayedVariant] ?? [:]
            nativeActualState = nativeActualStateByVariant[displayedVariant] ?? [:]
            nativeAssemblyOnline = nativeAssemblyOnlineByVariant[displayedVariant] ?? false
            nativeStatusMessage = nativeAssemblyOnline ? "Cheat đang hoạt động trong game" : "Chưa vào game"
        } else {
            nativeFeatures = FeaturePatchService.defaultFeatures
        }
        // Check codepatch availability
        await loadCodePatchAvailability(auth: auth)
        if let firstError = firstError, nativeReleaseByVariant.isEmpty { throw firstError }
    }

    func refreshNativeStateForBothVariants(auth: AuthManager) async {
        try? await ensureNativeSession(auth: auth)
        for v in [GamePatchVariant.ffth, .ffmax] {
            guard let url = URL(string: "\(baseURL)/api/novax/state/\(v.rawValue)") else { continue }
            do {
                var (data, response) = try await SecureAPIClient.shared.data(for: nativeRequest(url, auth: auth))
                if let http = response as? HTTPURLResponse, http.statusCode == 401 {
                    try await ensureNativeSession(auth: auth, force: true)
                    (data, response) = try await SecureAPIClient.shared.data(for: nativeRequest(url, auth: auth))
                }
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { continue }
                let state = try JSONDecoder().decode(NovaXMenuResponse.self, from: data)
                nativeDesiredStateByVariant[v] = state.desiredState
                nativeActualStateByVariant[v] = state.actualState
                nativeAssemblyOnlineByVariant[v] = state.assemblyOnline
            } catch {}
        }
        let activeVariant: GamePatchVariant = [GamePatchVariant.ffth, .ffmax].first(where: { nativeAssemblyOnlineByVariant[$0] == true })
            ?? (nativeActualStateByVariant[.ffmax]?.isEmpty == false ? .ffmax : .ffth)
        self.nativeActualState = nativeActualStateByVariant[activeVariant] ?? [:]
        self.nativeDesiredState = nativeDesiredStateByVariant[activeVariant] ?? [:]
        self.nativeAssemblyOnline = nativeAssemblyOnlineByVariant.values.contains(true)
        self.nativeStatusMessage = self.nativeAssemblyOnline ? "Cheat đang hoạt động trong game" : "Chưa vào game"
    }

    func loadCodePatchAvailability(auth: AuthManager) async {
        for variant in [GamePatchVariant.ffth, .ffmax] {
            for kind in [CodePatchKind.mod, .original] {
                let available: Bool
                do {
                    available = try await ProtectedDownloadService.shared.isCodePatchAvailable(
                        variant: variant, kind: kind, auth: auth)
                } catch { available = false }
                // Availability is a fresh signed resolve result; stale defaults
                // from HEAD-based legacy endpoints never authorize a download.
                defaults.removeObject(forKey: "codepatch_avail_\(variant.rawValue)_\(kind.rawValue)")
                if kind == .mod { codepatchModAvailable[variant] = available }
                else { codepatchOriginalAvailable[variant] = available }
            }
        }
    }

    private func fetchNativeMenu(variant: GamePatchVariant, auth: AuthManager) async throws -> NovaXMenuResponse {
        guard let url = URL(string: "\(baseURL)/api/novax/menu/\(variant.rawValue)") else {
            throw NovaXControlError.message("URL menu không hợp lệ")
        }
        var (data, response) = try await SecureAPIClient.shared.data(for: nativeRequest(url, auth: auth))
        if let http = response as? HTTPURLResponse, http.statusCode == 401 {
            try await ensureNativeSession(auth: auth, force: true)
            (data, response) = try await SecureAPIClient.shared.data(for: nativeRequest(url, auth: auth))
        }
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw NovaXControlError.message(serverMessage(from: data, fallback: "Không thể tải Patch Menu \(variant.title)"))
        }
        return try JSONDecoder().decode(NovaXMenuResponse.self, from: data)
    }

    func sendNativeCommand(
        feature: NovaXFeatureDefinition,
        enabled: Bool,
        value: Int,
        auth: AuthManager
    ) async throws {
        if enabled {
            try await requireSecureControlNetwork()
        }
        var acceptedCount = 0
        var lastError: Error?
        let releasedVariants = [GamePatchVariant.ffth, .ffmax].filter { nativeReleaseByVariant[$0] != nil }
        let targetVariants = releasedVariants.isEmpty ? [GamePatchVariant.ffth, .ffmax] : releasedVariants
        for v in targetVariants {
            do {
                try await sendNativeCommand(
                    feature: feature,
                    enabled: enabled,
                    value: value,
                    variant: v,
                    auth: auth
                )
                acceptedCount += 1
            } catch {
                lastError = error
            }
        }
        guard acceptedCount > 0 else {
            throw lastError ?? NovaXControlError.message("Máy chủ không lưu được trạng thái chức năng")
        }
        // Re-read the authoritative snapshot. Nothing is persisted locally.
        await refreshNativeStateForBothVariants(auth: auth)
        if let lastError { throw lastError }
    }

    func sendNativeCommand(
        feature: NovaXFeatureDefinition,
        enabled: Bool,
        value: Int,
        variant: GamePatchVariant,
        auth: AuthManager
    ) async throws {
        try await ensureNativeSession(auth: auth)
        guard let url = URL(string: "\(baseURL)/api/novax/commands") else {
            throw NovaXControlError.message("URL gửi lệnh không hợp lệ")
        }
        var request = nativeRequest(url, auth: auth, method: "POST")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "variant": variant.rawValue,
            "feature": feature.id,
            "enabled": enabled,
            "value": value,
            "client_command_id": UUID().uuidString
        ])
        let (data, response) = try await SecureAPIClient.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw NovaXControlError.message(serverMessage(from: data, fallback: "Không thể gửi lệnh"))
        }
        let result = try JSONDecoder().decode(NovaXCommandResponse.self, from: data)
        guard result.success else { throw NovaXControlError.message(result.code) }
        nativeAssemblyOnline = result.assemblyOnline ?? false
        nativeAssemblyOnlineByVariant[variant] = result.assemblyOnline ?? false
        nativeStatusMessage = nativeAssemblyOnline ? "Đã áp dụng cheat vào game" : "Đã lưu cài đặt (chờ vào game)"
    }

    func injectNativePatch(variant: GamePatchVariant, auth: AuthManager) async throws {
        try await withExclusivePatchOperation { operationID in
            try await self.injectNativePatchInOperation(variant: variant, auth: auth, operationID: operationID)
        }
    }

    private func injectNativePatchInOperation(variant: GamePatchVariant, auth: AuthManager, operationID: UUID) async throws {
        try await PatchFilesystemGate.shared.validate(operationID)
        guard auth.authState == .verified else { throw FeaturePatchError.notAuthenticated }
        let authRevision = auth.authenticationRevision
        try await requireSecureControlNetwork()
        guard let release = nativeReleaseByVariant[variant] else {
            throw NovaXControlError.message("Chưa có cheat \(variant.shortTitle) đang phát hành")
        }
        try await ensureNativeSession(auth: auth)
        guard let url = URL(string: "\(baseURL)/api/novax/patches/\(release.id)/download") else {
            throw NovaXControlError.message("URL tải cheat không hợp lệ")
        }
        isNativeInjecting = true
        defer { isNativeInjecting = false }

        let (temporaryURL, response) = try await SecureAPIClient.shared.download(for: nativeRequest(url, auth: auth))
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let body = (try? Data(contentsOf: temporaryURL)) ?? Data()
            throw NovaXControlError.message(serverMessage(from: body, fallback: "Tải cheat thất bại"))
        }
        let downloadedHash = sha256File(at: temporaryURL)
        guard downloadedHash.caseInsensitiveCompare(release.fileSHA256) == .orderedSame else {
            throw FeaturePatchError.hashMismatch(expected: release.fileSHA256, got: downloadedHash)
        }

        let destination = patchProjectsDir.appendingPathComponent("native-\(variant.rawValue)-v\(release.version).3105")
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: temporaryURL, to: destination)
        let data = try Data(contentsOf: destination)
        let summary = try PatchPackageCodec.inspect(data)
        let decoded: DecodedPatchPackage
        if let contentKey = try? PatchKeyStore.load(for: summary),
           let cached = try? PatchPackageCodec.decode(data, contentKey: contentKey) {
            decoded = cached
        } else {
            decoded = try PatchPackageCodec.decode(data, password: nil)
        }

        if StorageEngineCoordinator.shared.isAirLiftActive {
            try await StorageEngineCoordinator.shared.applyPatchProjectInOperation(decoded.project, operationID: operationID,
                validateAuthorization: {
                    guard auth.authState == .verified, auth.authenticationRevision == authRevision else {
                        throw FeaturePatchError.notAuthenticated
                    }
                })
        } else {
            let revision = auth.authenticationRevision
            let roots = try await DevicePatchService.prepareContainers(bundleIDs: decoded.project.allBundleIdentifiers)
            let generation = try await NetworkAccessGate.shared.requireAllowed()
            try NetworkAccessGate.shared.validateGeneration(generation)
            guard auth.authState == .verified, auth.authenticationRevision == revision else { throw FeaturePatchError.notAuthenticated }
            _ = try await DirectPatchExecutor.run(validation: {
                try NetworkAccessGate.shared.validateGeneration(generation)
                guard auth.authState == .verified, auth.authenticationRevision == revision else { throw FeaturePatchError.notAuthenticated }
            }) {
                try IntegrityCommitBarrier.withCommit { try DevicePatchService.apply(project: decoded.project, preparedContainers: roots, allowOverlap: true) }
            }
        }
        guard auth.authState == .verified, auth.authenticationRevision == authRevision else { throw FeaturePatchError.notAuthenticated }
        defaults.set(release.id, forKey: "native_patch_release_\(variant.rawValue)")
        defaults.set(decoded.project.id.uuidString, forKey: "native_patch_project_\(variant.rawValue)")
        nativeStatusMessage = "Đã kích hoạt cheat \(variant.shortTitle) v\(release.version)"
    }

    func isNativePatchInjected(variant: GamePatchVariant) -> Bool {
        guard let release = nativeReleaseByVariant[variant] else { return false }
        return defaults.integer(forKey: "native_patch_release_\(variant.rawValue)") == release.id
    }

    // MARK: - CodePatch
    // Fixed route/path values are decoded only at the point of use. This hides
    // plaintext from ordinary static string extraction; it is not a secret key.
    private static var codePatchDirectoryPath: String {
        Obf.s([227, 200, 196, 210, 202, 194, 201, 211, 212, 136, 196, 200, 201, 211, 194, 201, 211, 196, 198, 196, 207, 194, 136, 228, 200, 202, 215, 210, 203, 212, 200, 213, 222, 136, 206, 200, 212, 136, 192, 198, 202, 194, 198, 212, 212, 194, 211, 197, 210, 201, 195, 203, 194, 212, 136, 196, 200, 195, 194, 215, 198, 211, 196, 207], 0xA7)
    }

    private static var legacyCodePatchFileName: String {
        Obf.s([178, 160, 160, 182, 190, 177, 191, 170, 254, 176, 160, 187, 178, 161, 163, 254, 163, 178, 167, 176, 187, 253, 162, 224, 130, 169, 158, 159, 186, 190, 154, 189, 167, 190, 157, 155, 148, 228, 173, 225, 145, 177, 178, 181, 186, 189, 132, 130, 226, 190, 134, 173, 224, 151], 0xD3)
    }

    private static func codePatchBundleID(for variant: GamePatchVariant) -> String {
        switch variant {
        case .ffth: return "com.dts.freefireth"
        case .ffmax: return "com.dts.freefiremax"
        }
    }

    /// AirLift resolves the game container through the paired device service.
    /// Do not require a local sandbox/container grant before invoking it.
    private static func airLiftCodePatchDirectory(variant: GamePatchVariant) async throws -> URL {
        let container = try await AirTrafficProtocolClient.shared.resolveAppContainer(
            bundleID: codePatchBundleID(for: variant)
        )
        let directory = (container as NSString).appendingPathComponent(codePatchDirectoryPath)
        return URL(fileURLWithPath: directory, isDirectory: true)
    }

    static func containsSensitiveCodePatchPath(in lowercasedText: String) -> Bool {
        let components = codePatchDirectoryPath.lowercased().split(separator: "/")
        let sensitiveIndices = [0, 1, 2, 4, 5]
        if sensitiveIndices.contains(where: { index in
            index < components.count && lowercasedText.contains(String(components[index]))
        }) {
            return true
        }
        return legacyCodePatchFileName.lowercased()
            .split(separator: ".")
            .contains { $0.count > 3 && lowercasedText.contains(String($0)) }
    }

    private struct DownloadedCodePatch {
        let temporaryURL: URL
        let fileName: String
    }

    private static func validCodePatchFileName(_ value: String?) -> String? {
        guard let value, !value.isEmpty,
              value.utf8.count <= 255,
              value != ".", value != "..",
              !value.contains("/"), !value.contains("\\"),
              value.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value != 0x7F }) else {
            return nil
        }
        return value
    }

    /// Đường dẫn tuyệt đối tới file codepatch trong container Free Fire
    static func codePatchURL(variant: GamePatchVariant) -> URL? {
        let baseDir: String
        let bundleID = codePatchBundleID(for: variant)
        // Ưu tiên container path từ ContainerStore (hỗ trợ cả AirLift và direct)
        if let container = ContainerStore.resolveAppContainerPath(bundleID: bundleID, allowMetadataScan: false) {
            baseDir = container
        } else {
            #if targetEnvironment(simulator)
            baseDir = NSHomeDirectory()
            #else
            return nil
            #endif
        }
        let dirPath = (baseDir as NSString)
            .appendingPathComponent(codePatchDirectoryPath)
        let storedName = UserDefaults.standard.string(forKey: "codepatch_file_name_\(variant.rawValue)")
        let fileName = validCodePatchFileName(storedName) ?? legacyCodePatchFileName
        return URL(fileURLWithPath: (dirPath as NSString).appendingPathComponent(fileName))
    }

    /// Trả về thư mục chứa file codepatch (tạo nếu chưa có)
    static func codePatchDirectory(variant: GamePatchVariant) -> URL? {
        let bundleID = codePatchBundleID(for: variant)
        let baseDir: String
        if let container = ContainerStore.resolveAppContainerPath(bundleID: bundleID) {
            baseDir = container
        } else {
            #if targetEnvironment(simulator)
            baseDir = NSHomeDirectory()
            #else
            return nil
            #endif
        }
        let dirPath = (baseDir as NSString)
            .appendingPathComponent(codePatchDirectoryPath)
        let dirURL = URL(fileURLWithPath: dirPath, isDirectory: true)
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        return dirURL
    }

    /// Kiểm tra file codepatch hiện tại trong thiết bị đã được ghi chưa
    static func isCodePatchWritten(variant: GamePatchVariant) -> Bool {
        guard let url = codePatchURL(variant: variant) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    enum CodePatchKind: String {
        case mod
        case original
    }

    /// Resolve, obtain a one-use grant, verify the device envelope, then stage
    /// the plaintext only for the filesystem writer. No legacy download fallback.
    private func downloadCodePatchFile(
        variant: GamePatchVariant,
        kind: CodePatchKind,
        auth: AuthManager
    ) async throws -> DownloadedCodePatch {
        let artifact = try await ProtectedDownloadService.shared.downloadCodePatch(
            variant: variant, kind: kind, auth: auth)
        guard let fileName = Self.validCodePatchFileName(artifact.fileName) else {
            throw ProtectedDownloadError.invalidResponse
        }
        var directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("NovaXProtectedStaging", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        let stagedFile = directory.appendingPathComponent(UUID().uuidString + ".codepatch")
        do {
            try artifact.data.write(to: stagedFile, options: [.atomic, .completeFileProtection])
            return DownloadedCodePatch(temporaryURL: stagedFile, fileName: fileName)
        } catch {
            try? FileManager.default.removeItem(at: stagedFile)
            throw error
        }
    }

    func injectCodePatch(variant: GamePatchVariant, auth: AuthManager) async throws {
        try await installProtectedCodePatch(variant: variant, kind: .mod, auth: auth)
    }

    /// Original restore files receive exactly the same grant and device binding
    /// as mods. A previous bearer/session capture cannot decrypt either artifact.
    func unjectCodePatch(variant: GamePatchVariant, auth: AuthManager) async throws {
        try await installProtectedCodePatch(variant: variant, kind: .original, auth: auth)
    }

    private func installProtectedCodePatch(variant: GamePatchVariant, kind: CodePatchKind,
                                           auth: AuthManager) async throws {
        try await withExclusivePatchOperation { operationID in
            try await self.installProtectedCodePatchInOperation(variant: variant, kind: kind, auth: auth, operationID: operationID)
        }
    }

    private func installProtectedCodePatchInOperation(variant: GamePatchVariant, kind: CodePatchKind,
                                           auth: AuthManager, operationID: UUID) async throws {
        try await PatchFilesystemGate.shared.validate(operationID)
        guard !isNativeInjecting else { throw NovaXControlError.message("Đang có thao tác ghi dữ liệu. Vui lòng chờ.") }
        guard auth.authState == .verified else { throw FeaturePatchError.notAuthenticated }
        guard ExploitSupportPolicy.currentStorageMode != .unsupported else {
            throw NovaXControlError.message("Phiên bản iOS này không nằm trong danh sách hỗ trợ ghi file của NovaX.")
        }
        let authRevision = auth.authenticationRevision
        isNativeInjecting = true
        patchStepMessage = "Đang kiểm tra kết nối bảo mật..."
        defer { isNativeInjecting = false; patchStepMessage = "" }
        try await requireSecureControlNetwork()

        let effectiveProvider = ExploitSupportPolicy.currentEffectiveAccessProvider
        let useAirLift = ExploitSupportPolicy.currentEffectiveStorageMode == .airLift
        let destinationDirectory: URL
        if useAirLift {
            patchStepMessage = "Đang xác định thư mục \(variant.shortTitle)..."
            destinationDirectory = try await Self.airLiftCodePatchDirectory(variant: variant)
        } else if effectiveProvider == .worseQuery || effectiveProvider == .hotdog {
            if effectiveProvider == .worseQuery {
                guard WorseQueryHelper.isAvailable else { throw WorseQueryError.appGroupUnavailable }
            }
            patchStepMessage = "Đang xác định thư mục \(variant.shortTitle)..."
            let bundleID = Self.codePatchBundleID(for: variant)
            let roots = try await DevicePatchService.prepareContainers(bundleIDs: [bundleID])
            guard let root = roots[bundleID] else { throw WorseQueryError.containerDiscoveryFailed(bundleID) }
            destinationDirectory = root.appendingPathComponent(Self.codePatchDirectoryPath, isDirectory: true)
        } else if effectiveProvider == .legacy3105,
                  let directDirectory = Self.codePatchDirectory(variant: variant) {
            destinationDirectory = directDirectory
        } else {
            throw NovaXControlError.message("Không thể truy cập trực tiếp dữ liệu game \(variant.shortTitle). Hãy kiểm tra quyền rồi thử lại.")
        }

        patchStepMessage = kind == .mod ? "Đang tải dữ liệu từ máy chủ..." : "Đang tải dữ liệu gốc từ máy chủ..."
        guard auth.authState == .verified, auth.authenticationRevision == authRevision else { throw FeaturePatchError.notAuthenticated }
        let downloaded = try await downloadCodePatchFile(variant: variant, kind: kind, auth: auth)
        defer { try? FileManager.default.removeItem(at: downloaded.temporaryURL) }
        if defaults.bool(forKey: "codepatch_mod_written_\(variant.rawValue)"),
           let previousName = defaults.string(forKey: "codepatch_file_name_\(variant.rawValue)"),
           previousName != downloaded.fileName {
            throw NovaXControlError.message("Tên file máy chủ không khớp dữ liệu đang bật. NovaX giữ nguyên file hiện tại; cần bản khôi phục đúng tên và đúng phiên bản trước khi thay gói khác.")
        }
        let destination = destinationDirectory.appendingPathComponent(downloaded.fileName)
        let fileData = try Data(contentsOf: downloaded.temporaryURL)
        guard auth.authState == .verified, auth.authenticationRevision == authRevision else { throw FeaturePatchError.notAuthenticated }
        let networkGeneration = try await NetworkAccessGate.shared.requireAllowed()
        try Task.checkCancellation()
        try NetworkAccessGate.shared.validateGeneration(networkGeneration)
        guard auth.authState == .verified, auth.authenticationRevision == authRevision else { throw FeaturePatchError.notAuthenticated }
        patchStepMessage = kind == .mod ? "Đang ghi dữ liệu vào game..." : "Đang khôi phục dữ liệu gốc..."
        do {
            try await StorageEngineCoordinator.shared.writeFileInOperation(data: fileData, toPath: destination.path,
                operationID: operationID, validateAuthorization: {
                    guard auth.authState == .verified, auth.authenticationRevision == authRevision else {
                        throw FeaturePatchError.notAuthenticated
                    }
                })
        } catch let error as AirLiftError {
            if error.requiresRePairing {
                AirLiftGatekeeperManager.shared.triggerRePair(reason: error.localizedDescription)
            }
            throw NovaXControlError.message(error.localizedDescription)
        }
        guard auth.authState == .verified, auth.authenticationRevision == authRevision else { throw FeaturePatchError.notAuthenticated }
        defaults.set(downloaded.fileName, forKey: "codepatch_file_name_\(variant.rawValue)")
        defaults.set(kind == .mod, forKey: "codepatch_mod_written_\(variant.rawValue)")
        defaults.set(Date().timeIntervalSince1970,
            forKey: "codepatch_\(kind == .mod ? "mod" : "original")_time_\(variant.rawValue)")
        nativeStatusMessage = kind == .mod ? "Đã kích hoạt \(variant.shortTitle)" : "Đã khôi phục gốc \(variant.shortTitle)"
    }

    func isCodePatchInjected(variant: GamePatchVariant) -> Bool {
        return defaults.bool(forKey: "codepatch_mod_written_\(variant.rawValue)")
    }

    // MARK: - Hash

    private func sha256File(at url: URL) -> String {
        guard let data = try? Data(contentsOf: url) else { return "" }
        let hash = SHA256.hash(data: data)
        return hash.map { String(format: "%02x", $0) }.joined()
    }
}

enum PatchRestoreError: LocalizedError {
    case airLiftRestoreUnsupported
    case missingReceipt
    case recoveryRequired
    case disabledPendingRestore
    var errorDescription: String? {
        switch self {
        case .airLiftRestoreUnsupported:
            return "Chưa thể khôi phục file gốc qua AirLift. Chức năng vẫn được đánh dấu đang bật. Để trở về bản gốc, hãy cài lại game hoặc dùng bản khôi phục chính thức phù hợp."
        case .missingReceipt:
            return "Không tìm thấy bản sao lưu để khôi phục. Trạng thái đang bật được giữ nguyên; hãy kiểm tra dữ liệu hoặc liên hệ hỗ trợ."
        case .recoveryRequired:
            return "Có giao dịch cũ hoặc dữ liệu đã thay đổi. Chức năng được đánh dấu cần khôi phục; hãy tắt để khôi phục bản gốc trước khi bật lại."
        case .disabledPendingRestore:
            return "Công tắc đã tắt nhưng file game chưa được khôi phục. Hãy chọn Thử khôi phục file trước khi bật lại."
        }
    }
}

enum NovaXControlError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

enum FeaturePatchError: LocalizedError {
    case invalidURL
    case downloadFailed
    case httpError(statusCode: Int)
    case hashMismatch(expected: String, got: String)
    case notAuthenticated
    case operationInProgress

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Liên kết không hợp lệ"
        case .downloadFailed: return "Tải dữ liệu thất bại từ máy chủ"
        case .httpError(let code): return "Máy chủ phản hồi mã lỗi \(code)"
        case .hashMismatch: return "Dữ liệu không toàn vẹn. Vui lòng thử lại"
        case .notAuthenticated: return "Vui lòng đăng nhập để sử dụng chức năng này"
        case .operationInProgress: return "Đang có thao tác dữ liệu chưa kết thúc. Hãy chờ hoặc hủy bước chuẩn bị đang chạy."
        }
    }
}
