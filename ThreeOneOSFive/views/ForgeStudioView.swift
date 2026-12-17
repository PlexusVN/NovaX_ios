import SwiftUI
import WebKit
import UIKit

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
        case .chams: return "Chams nhân vật 3D (_MaskColor)"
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
}

enum ForgeModulePhase {
    case idle
    case generating
    case ready(ForgeGeneratedPackage)
    case applying(ForgeGeneratedPackage)
    case applied(ForgeGeneratedPackage, PatchTransactionReceipt)
    case restoring(ForgeGeneratedPackage, PatchTransactionReceipt)

    var isBusy: Bool {
        switch self {
        case .generating, .applying, .restoring: return true
        default: return false
        }
    }

    var generatedPackage: ForgeGeneratedPackage? {
        switch self {
        case .ready(let pkg), .applying(let pkg), .applied(let pkg, _), .restoring(let pkg, _):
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
    let items: [ForgeSkinOption]
    var id: String { key }
}

@MainActor
final class ForgeStudioStore: ObservableObject {
    @Published var phases: [ForgeModule: ForgeModulePhase] = [
        .aim: .idle, .shader: .idle, .skin: .idle, .chams: .idle
    ]
    @Published var errors: [ForgeModule: String] = [:]
    @Published var notices: [ForgeModule: String] = [:]
    @Published var skinFields: [ForgeSkinField] = []
    @Published var previewBaseURL: String = AppSecurityConfiguration.apiOrigin + "/forge-preview/"
    @Published var isLoadingCatalog = false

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
            if let skin = catalog["skin"] as? [String: Any],
               let rawFields = skin["fields"] as? [[String: Any]] {
                skinFields = rawFields.compactMap { entry in
                    guard let key = entry["key"] as? String,
                          let label = entry["label"] as? String else { return nil }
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
                    return ForgeSkinField(key: key, label: label, items: items)
                }
            }
        } catch {
            // Keep studio usable even if catalog fetch retries later.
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
                generatedAt: Date()
            )
            phases[module] = .ready(pkg)
            notices[module] = "Cấu hình đã sẵn sàng để kích hoạt."
            Haptics.success()
        } catch {
            phases[module] = .idle
            errors[module] = sanitizeMessage(error)
            Haptics.error()
        }
    }

    func apply(module: ForgeModule, auth: AuthManager) async {
        guard let pkg = phase(for: module).generatedPackage else { return }
        errors[module] = nil
        notices[module] = nil
        phases[module] = .applying(pkg)
        Haptics.light()
        do {
            try await AppIntegrityRuntime.shared.requireAllowed(force: true)
            _ = try await NetworkAccessGate.shared.requireAllowed()
            let decoded = try PatchPackageCodec.decode(pkg.data, password: nil)
            let receipt = try await Task.detached(priority: .userInitiated) {
                try IntegrityCommitBarrier.withCommit {
                    try DevicePatchService.apply(project: decoded.project)
                }
            }.value
            phases[module] = .applied(pkg, receipt)
            notices[module] = "Đã kích hoạt cấu hình thành công."
            Haptics.success()
        } catch {
            phases[module] = .ready(pkg)
            errors[module] = sanitizeMessage(error)
            Haptics.error()
        }
    }

    func restore(module: ForgeModule) async {
        guard let pkg = phase(for: module).generatedPackage,
              let receipt = phase(for: module).appliedReceipt else { return }
        errors[module] = nil
        notices[module] = nil
        phases[module] = .restoring(pkg, receipt)
        Haptics.light()
        do {
            try await AppIntegrityRuntime.shared.requireAllowed(force: true)
            try await Task.detached(priority: .userInitiated) {
                try IntegrityCommitBarrier.withCommit {
                    try DevicePatchService.restore(receipt: receipt)
                }
            }.value
            phases[module] = .ready(pkg)
            notices[module] = "Đã đưa về trạng thái mặc định."
            Haptics.success()
        } catch {
            phases[module] = .applied(pkg, receipt)
            errors[module] = sanitizeMessage(error)
            Haptics.error()
        }
    }

    private func sanitizeMessage(_ error: Error) -> String {
        let raw = error.localizedDescription
        let lower = raw.lowercased()
        if lower.contains("patch") || lower.contains(".3105") || lower.contains("restore") || lower.contains("file") || lower.contains("plist") {
            return "Không thể hoàn tất thiết lập lúc này. Vui lòng thử lại."
        }
        return raw
    }
}

// MARK: - Live 60 FPS Three.js 3D Preview WebView (Shader / Chams / Skin)

private struct Forge3DPreviewWebView: UIViewRepresentable {
    let baseURL: String
    let viewKind: String
    let payloadJSON: String

    final class Coordinator: NSObject, WKNavigationDelegate {
        var loaded = false
        var lastPayload = ""

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            loaded = true
            if !lastPayload.isEmpty {
                webView.evaluateJavaScript("window.updateForgePreview && window.updateForgePreview(\(lastPayload));", completionHandler: nil)
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = UIColor(Color(hex: 0x071022))
        view.scrollView.isScrollEnabled = false
        context.coordinator.lastPayload = payloadJSON
        let separator = baseURL.contains("?") ? "&" : "?"
        if let url = URL(string: "\(baseURL)\(separator)view=\(viewKind)&v=2") {
            view.load(URLRequest(url: url))
        }
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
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

                        HStack(spacing: 12) {
                            // Left: Silhouette + active variant name
                            VStack(spacing: 8) {
                                AimCharacterFigure(
                                    variant: currentVariant.id,
                                    antenEnabled: antenEnabled,
                                    antenLevel: antenLevel
                                )
                                .frame(width: 118, height: 196)

                                Text(currentVariant.label)
                                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                                    .foregroundColor(.white)
                            }
                            .frame(width: 124)

                            // Middle: Vertical Track Slider + Right: 6 Step Labels
                            HStack(spacing: 10) {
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
                                                if idx != selectedIndex {
                                                    selectedIndex = idx
                                                    Haptics.selection()
                                                }
                                            }
                                    )
                                }
                                .frame(width: 22, height: 210)

                                VStack(spacing: 4) {
                                    ForEach(Array(variants.enumerated()), id: \.offset) { idx, item in
                                        let active = idx == selectedIndex
                                        Button {
                                            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                                selectedIndex = idx
                                            }
                                            Haptics.selection()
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
                                Text(antenEnabled ? "đang bật" : "đang tắt")
                                    .font(.system(size: 12.5))
                                    .foregroundColor(AppTheme.gamingTextSecondary)
                            }
                        }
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
                            "anten": antenEnabled,
                            "anten_level": antenLevel
                        ]
                        Task { await store.generate(module: .aim, options: opts, auth: authManager) }
                    },
                    onApply: { Task { await store.apply(module: .aim, auth: authManager) } },
                    onRestore: { Task { await store.restore(module: .aim) } }
                )
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 120)
        }
    }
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

    private let modes: [(id: String, label: String)] = [
        ("single", "1 MÀU (XRAY)"),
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
        let m = mode
        let x = xrayColor.toHexString()
        let o = outlineColor.toHexString()
        let d = decalColor.toHexString()
        return "{\"mode\":\"\(m)\",\"xray\":\"\(x)\",\"outline\":\"\(o)\",\"decal\":\"\(d)\",\"alpha\":\(String(format: "%.2f", decalAlpha)),\"width\":\(String(format: "%.1f", outlineWidth))}"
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
                                .font(.system(size: 11, weight: .bold, design: .rounded))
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
                    .frame(height: 215)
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
                                        Image(systemName: "dice.fill")
                                            .font(.system(size: 12))
                                        Text("NGẪU NHIÊN")
                                            .font(.system(size: 11.5, weight: .bold))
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
                            colorRow(title: "Màu ruột súng", color: $xrayColor)
                            Divider().background(AppTheme.gamingBorder)
                            colorRow(title: "Màu viền", color: $outlineColor)
                            Divider().background(AppTheme.gamingBorder)
                            colorRow(title: "Màu decal (bom keo)", color: $decalColor)
                            Divider().background(AppTheme.gamingBorder)

                            VStack(spacing: 6) {
                                HStack {
                                    Text("Độ đậm (bom keo)").font(.system(size: 13)).foregroundColor(AppTheme.gamingTextSecondary)
                                    Spacer()
                                    Text(String(format: "%.2f", decalAlpha)).font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundColor(AppTheme.gamingBlueBright)
                                }
                                Slider(value: $decalAlpha, in: 0.1...1.0, step: 0.05).tint(AppTheme.gamingBlueBright)
                            }

                            VStack(spacing: 6) {
                                HStack {
                                    Text("Độ dày viền").font(.system(size: 13)).foregroundColor(AppTheme.gamingTextSecondary)
                                    Spacer()
                                    Text(String(format: "%.1f", outlineWidth)).font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundColor(AppTheme.gamingBlueBright)
                                }
                                Slider(value: $outlineWidth, in: 1.0...10.0, step: 0.5).tint(AppTheme.gamingBlueBright)
                            }
                        }
                    }
                }

                ForgeActionBar(
                    module: .shader,
                    store: store,
                    onGenerate: {
                        let opts: [String: Any] = [
                            "mode": mode,
                            "xray_color": xrayColor.toHexString(),
                            "outline_color": outlineColor.toHexString(),
                            "decal_color": decalColor.toHexString(),
                            "outline_width": outlineWidth,
                            "decal_alpha": decalAlpha
                        ]
                        Task { await store.generate(module: .shader, options: opts, auth: authManager) }
                    },
                    onApply: { Task { await store.apply(module: .shader, auth: authManager) } },
                    onRestore: { Task { await store.restore(module: .shader) } }
                )
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 120)
        }
    }

    private func colorRow(title: String, color: Binding<Color>) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundColor(AppTheme.gamingText)
            Spacer()
            Text(color.wrappedValue.toHexString())
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundColor(AppTheme.gamingTextSecondary)
            ColorPicker("", selection: color, supportsOpacity: false)
                .labelsHidden()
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

    private let modes: [(id: String, label: String)] = [
        ("single", "1 MÀU"),
        ("scan", "SCAN"),
        ("seven", "7 MÀU"),
        ("restore", "GỐC")
    ]

    private let presets: [(id: String, label: String, hex: UInt32)] = [
        ("do", "ĐỎ", 0xFF4015),
        ("vang", "VÀNG", 0xF5EC00),
        ("xanh-la", "XANH LÁ", 0x76BB40),
        ("cyan", "CYAN", 0x00E5FF)
    ]

    private var previewPayloadJSON: String {
        "{\"mode\":\"\(mode)\",\"color\":\"\(chamsColor.toHexString())\"}"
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
                    .frame(height: 220)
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
                            }

                            Divider().background(AppTheme.gamingBorder)

                            HStack {
                                Text("Màu tùy chỉnh (_MaskColor)")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundColor(AppTheme.gamingText)
                                Spacer()
                                Text(chamsColor.toHexString())
                                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                                    .foregroundColor(AppTheme.gamingTextSecondary)
                                ColorPicker("", selection: $chamsColor, supportsOpacity: false)
                                    .labelsHidden()
                            }
                        }
                    }
                }

                ForgeActionBar(
                    module: .chams,
                    store: store,
                    onGenerate: {
                        let opts: [String: Any] = ["mode": mode == "seven" ? "single" : mode, "color": chamsColor.toHexString()]
                        Task { await store.generate(module: .chams, options: opts, auth: authManager) }
                    },
                    onApply: { Task { await store.apply(module: .chams, auth: authManager) } },
                    onRestore: { Task { await store.restore(module: .chams) } }
                )
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 120)
        }
    }
}

// MARK: - 4. SkinForge Tab (3D Character + Outfit Selector + Hoạt ảnh & Nắm đấm)

struct SkinForgeTabView: View {
    @EnvironmentObject private var authManager: AuthManager
    @ObservedObject var store: ForgeStudioStore
    @Binding var showSettings: Bool

    @State private var selectedFieldKey = "hair"
    @State private var selection: [String: String] = [:]
    @State private var animationEnabled = false
    @State private var healStyle = 1
    @State private var tireStyle = 1
    @State private var windowStyle = 1
    @State private var fistEnabled = false
    @State private var fistStyle = 1

    private let animNames = ["Mặc định", "Mộng Cảnh", "Thần Ma", "Hỏa Băng", "Hừng Đông"]
    private let fistNames = ["Tắt", "Chidori", "Long Trảo Quyền", "Kính Đình Quyền", "Nhất Quyền"]

    private var previewPayloadJSON: String {
        let count = selection.count
        return "{\"mode\":\"skin\",\"items\":\(count)}"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                ForgeTabHeader(module: .skin, showSettings: $showSettings)

                Forge3DPreviewWebView(baseURL: store.previewBaseURL, viewKind: "skin", payloadJSON: previewPayloadJSON)
                    .frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(AppTheme.gamingBorderGradient, lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.4), radius: 18, x: 0, y: 8)

                if !store.skinFields.isEmpty {
                    forgeGlassCard {
                        VStack(alignment: .leading, spacing: 10) {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(store.skinFields) { field in
                                        let active = field.key == selectedFieldKey
                                        Button {
                                            Haptics.selection()
                                            selectedFieldKey = field.key
                                        } label: {
                                            Text(field.label)
                                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                                .foregroundColor(active ? Color(hex: 0x030712) : AppTheme.gamingTextSecondary)
                                                .padding(.horizontal, 13)
                                                .padding(.vertical, 7)
                                                .background(active ? Color.white : Color(hex: 0x071122))
                                                .clipShape(Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }

                            if let currentField = store.skinFields.first(where: { $0.key == selectedFieldKey }) ?? store.skinFields.first {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(currentField.items.prefix(40)) { item in
                                            let isPicked = selection[currentField.key] == item.id
                                            Button {
                                                Haptics.selection()
                                                if isPicked { selection.removeValue(forKey: currentField.key) }
                                                else { selection[currentField.key] = item.id }
                                            } label: {
                                                Text(item.name)
                                                    .font(.system(size: 12, weight: isPicked ? .bold : .medium))
                                                    .foregroundColor(isPicked ? .white : AppTheme.gamingText)
                                                    .lineLimit(1)
                                                    .padding(.horizontal, 12)
                                                    .padding(.vertical, 9)
                                                    .background(isPicked ? AppTheme.gamingBlue.opacity(0.32) : Color(hex: 0x071122))
                                                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(isPicked ? AppTheme.gamingBlueBright : AppTheme.gamingBorder, lineWidth: 1))
                                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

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
                                    ForEach(0..<animNames.count, id: \.self) { Text(animNames[$0]).tag($0) }
                                }
                                .pickerStyle(.menu)
                                .tint(AppTheme.gamingBlueBright)
                            }
                        }

                        Divider().background(AppTheme.gamingBorder)

                        Toggle(isOn: $fistEnabled.animation(.spring(response: 0.25, dampingFraction: 0.85))) {
                            HStack(spacing: 8) {
                                Circle().fill(fistEnabled ? AppTheme.statusSuccess : AppTheme.statusError).frame(width: 8, height: 8)
                                Text("Nắm đấm").font(.system(size: 13.5, weight: .semibold)).foregroundColor(.white)
                            }
                        }
                        .tint(AppTheme.gamingPink)

                        if fistEnabled {
                            HStack {
                                Text("Kiểu nắm đấm").foregroundColor(AppTheme.gamingTextSecondary)
                                Spacer()
                                Picker("Kiểu nắm đấm", selection: $fistStyle) {
                                    ForEach(1..<fistNames.count, id: \.self) { Text(fistNames[$0]).tag($0) }
                                }
                                .pickerStyle(.menu)
                                .tint(AppTheme.gamingPink)
                            }
                        }
                    }
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundColor(AppTheme.gamingText)
                }

                ForgeActionBar(
                    module: .skin,
                    store: store,
                    onGenerate: {
                        let opts: [String: Any] = [
                            "selection": selection,
                            "animation_enabled": animationEnabled,
                            "heal": healStyle,
                            "tire": tireStyle,
                            "window_jump": windowStyle,
                            "fist_enabled": fistEnabled,
                            "fist_id": fistStyle
                        ]
                        Task { await store.generate(module: .skin, options: opts, auth: authManager) }
                    },
                    onApply: { Task { await store.apply(module: .skin, auth: authManager) } },
                    onRestore: { Task { await store.restore(module: .skin) } }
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
}
