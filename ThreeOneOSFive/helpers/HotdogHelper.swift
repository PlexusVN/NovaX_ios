//
//  HotdogHelper.swift
//  ThreeOneOSFive / NovaX
//
//  Swift wrapper around WQHotdog (hotd0g sandbox escape, GPL-3.0-or-later)
//  used as an automatic on-device direct-access fallback when worse_query is
//  unavailable (missing App Group, iOS 27.3 beta 2+, or iOS 15–18/26.7.3+).
//

import Foundation
import Darwin

public enum HotdogError: LocalizedError {
    case unsupportedPath(String)
    case serviceUnavailable(String)
    case carrierRequired
    case targetNotFound(String)
    case tokenDenied(String)
    case extensionConsumptionFailed
    case mainThreadAccess

    public var errorDescription: String? {
        switch self {
        case .unsupportedPath(let path):
            return "Đường dẫn không nằm trong phạm vi hỗ trợ của hotd0g: \(path)"
        case .serviceUnavailable(let detail):
            return "Không thể kết nối dịch vụ VoiceShortcuts (siriactionsd) cho hotd0g: \(detail)"
        case .carrierRequired:
            return "hotd0g cần một thư mục FileProvider (ví dụ trong 'Trên iPhone') làm carrier trên phiên bản iOS này."
        case .targetNotFound(let path):
            return "Không tìm thấy đường dẫn mục tiêu cho hotd0g: \(path)"
        case .tokenDenied(let detail):
            return "hotd0g không được cấp quyền truy cập: \(detail)"
        case .extensionConsumptionFailed:
            return "hotd0g nhận được token nhưng hệ thống từ chối sử dụng quyền truy cập."
        case .mainThreadAccess:
            return "Đã chặn truy cập hotd0g trên luồng giao diện. Hãy chạy trên tác vụ nền."
        }
    }
}

public enum HotdogHelper {
    /// hotd0g operates on /private/var/... paths.
    public static func canonicalPrivateVarPath(_ path: String) -> String {
        let canonical = ContainerDiscoveryMerger.canonicalPath(path)
        if canonical == "/var" || canonical.hasPrefix("/var/") {
            return "/private" + canonical
        }
        return canonical
    }

    public static func isScopeSupported(for path: String) -> Bool {
        guard WorseQueryHelper.isScopeSupported(for: path) else { return false }
        return wq_hotdog_supports(canonicalPrivateVarPath(path))
    }

    public static var isOSSupported: Bool {
        let version = AppInfo.versionTuple
        return ExploitSupportPolicy.supportsHotdog(
            major: version.major,
            minor: version.minor,
            patch: version.patch,
            build: AppInfo.osBuild
        )
    }

    public static var isAvailable: Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        return isOSSupported && wq_hotdog_available()
        #endif
    }

    public static var hasCarrier: Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        return wq_hotdog_has_carrier()
        #endif
    }

    @discardableResult
    public static func setCarrierURL(_ url: URL) -> Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        return wq_hotdog_set_carrier_url(url)
        #endif
    }

    public static var statusText: String {
        #if targetEnvironment(simulator)
        return "simulator"
        #else
        return wq_hotdog_status()
        #endif
    }

    public static var identityProblem: String? {
        #if targetEnvironment(simulator)
        return nil
        #else
        return wq_hotdog_identity_problem()
        #endif
    }

    public static var serviceRefused: Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        return wq_hotdog_service_refused()
        #endif
    }

    public static func reset() {
        #if !targetEnvironment(simulator)
        wq_hotdog_reset()
        #endif
    }

    /// Actionable Vietnamese diagnostic mirroring WQFiles' main.m checks
    /// (identity mismatch / stuck siriactionsd / missing FileProvider carrier).
    public static var diagnosticMessage: String? {
        if let idProblem = identityProblem, !idProblem.isEmpty {
            return idProblem
        }
        if serviceRefused {
            return "Dịch vụ Siri Shortcuts (siriactionsd) đang từ chối kết nối (EPERM). Hãy khởi động lại iPhone rồi mở lại NovaX."
        }
        let status = statusText
        if status.localizedCaseInsensitiveContains("4097")
            || status.localizedCaseInsensitiveContains("VoiceShortcuts")
            || status.localizedCaseInsensitiveContains("doesn't recognize") {
            return "Dịch vụ Siri Shortcuts (siriactionsd) chưa nhận diện được chữ ký của bản cài đặt này (4097). Hãy khởi động lại iPhone hoặc ký lại bằng chứng chỉ khác (bật Match provisioning identifier)."
        }
        if status.localizedCaseInsensitiveContains("no FileProvider carrier")
            || (!hasCarrier && status.localizedCaseInsensitiveContains("carrier")) {
            return "Cần chọn một thư mục nằm trong mục 'Trên iPhone' (FileProvider carrier) để bật hotd0g trên phiên bản iOS này."
        }
        return nil
    }

    public static func listDirectory(at path: String) -> [String]? {
        #if targetEnvironment(simulator)
        return nil
        #else
        let target = canonicalPrivateVarPath(path)
        guard wq_hotdog_supports(target) else { return nil }
        return wq_hotdog_list_dir(target)
        #endif
    }

    private static func acquireRawToken(for canonical: String, originalTarget: String) throws -> Int64 {
        let handle = wq_hotdog_token(canonical)
        if handle >= 0 {
            return handle
        }
        let rawStatus = wq_hotdog_status()
        let status: String
        if rawStatus.isEmpty || rawStatus.hasPrefix("active (") {
            let name = (canonical as NSString).lastPathComponent
            status = "Không nhận được quyền truy cập cho \(name.isEmpty ? canonical : name) (mã \(handle))."
        } else {
            status = rawStatus
        }
        switch handle {
        case -1:
            throw HotdogError.unsupportedPath(originalTarget)
        case -2:
            throw HotdogError.serviceUnavailable(status)
        case -3:
            throw HotdogError.targetNotFound(canonical)
        case -5:
            throw HotdogError.extensionConsumptionFailed
        default:
            if !wq_hotdog_has_carrier() && rawStatus.localizedCaseInsensitiveContains("carrier") {
                throw HotdogError.carrierRequired
            }
            throw HotdogError.tokenDenied(status)
        }
    }

    public static func acquireAccess(for targetPath: String) throws -> Int64 {
        #if targetEnvironment(simulator)
        throw HotdogError.serviceUnavailable("Simulator không hỗ trợ hotd0g.")
        #else
        if Thread.isMainThread {
            throw HotdogError.mainThreadAccess
        }
        let target = canonicalPrivateVarPath(targetPath)
        guard isScopeSupported(for: target) else {
            throw HotdogError.unsupportedPath(targetPath)
        }
        let effectiveTarget = WorseQueryHelper.containerRoot(for: target) ?? target
        return try acquireRawToken(for: effectiveTarget, originalTarget: targetPath)
        #endif
    }

    /// Cấp quyền trực tiếp trên chính thư mục đích cụ thể (cần thiết trên iOS 27+
    /// vì sandbox extension của container root không tự phủ sâu >= 2 cấp khi ghi).
    public static func acquireExactDirectoryAccess(for directoryPath: String) throws -> Int64 {
        #if targetEnvironment(simulator)
        throw HotdogError.serviceUnavailable("Simulator không hỗ trợ hotd0g.")
        #else
        if Thread.isMainThread {
            throw HotdogError.mainThreadAccess
        }
        let target = canonicalPrivateVarPath(directoryPath)
        guard isScopeSupported(for: target) else {
            throw HotdogError.unsupportedPath(directoryPath)
        }
        return try acquireRawToken(for: target, originalTarget: directoryPath)
        #endif
    }

    public static func releaseAccess(handle: Int64) {
        if handle >= 0 {
            sandbox_extension_release_handle(handle)
        }
    }

    public static func withSandboxAccess<T>(for path: String, createDir: Bool = false, _ operation: () throws -> T) throws -> T {
        let canonical = canonicalPrivateVarPath(path)
        let fm = FileManager.default
        let target: String
        if createDir {
            target = (canonical as NSString).deletingLastPathComponent
        } else if fm.fileExists(atPath: canonical) {
            // Granting the parent folder covers writing/replacing files inside it.
            var isDir: ObjCBool = false
            let exists = fm.fileExists(atPath: canonical, isDirectory: &isDir)
            target = (exists && isDir.boolValue) ? canonical : (canonical as NSString).deletingLastPathComponent
        } else {
            target = (canonical as NSString).deletingLastPathComponent
        }

        let handle = try acquireAccess(for: target)
        defer { releaseAccess(handle: handle) }
        let exactDirHandle: Int64
        if let root = WorseQueryHelper.containerRoot(for: target), target != root, fm.fileExists(atPath: target) {
            exactDirHandle = (try? acquireExactDirectoryAccess(for: target)) ?? -1
        } else {
            exactDirHandle = -1
        }
        defer { releaseAccess(handle: exactDirHandle) }
        return try operation()
    }

    public static func readFile(at path: String) throws -> Data {
        try withSandboxAccess(for: path) {
            try Data(contentsOf: URL(fileURLWithPath: canonicalPrivateVarPath(path)))
        }
    }

    public static func writeFile(data: Data, to path: String) throws {
        let canonical = canonicalPrivateVarPath(path)
        try withSandboxAccess(for: canonical, createDir: true) {
            let url = URL(fileURLWithPath: canonical)
            let parent = url.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: parent.path) {
                try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            }
            let dirHandle: Int64
            if let root = WorseQueryHelper.containerRoot(for: parent.path), parent.path != root {
                dirHandle = (try? acquireExactDirectoryAccess(for: parent.path)) ?? -1
            } else {
                dirHandle = -1
            }
            defer { releaseAccess(handle: dirHandle) }
            try data.write(to: url, options: .atomic)
        }
    }

    public static func fileExists(at path: String) -> Bool {
        let canonical = canonicalPrivateVarPath(path)
        return (try? withSandboxAccess(for: canonical) {
            FileManager.default.fileExists(atPath: canonical)
        }) ?? false
    }
}
