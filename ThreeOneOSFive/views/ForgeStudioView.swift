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
        case .aim: return "Aim"
        case .shader: return "Shader"
        case .skin: return "Skin"
        case .chams: return "Chams"
        }
    }

    var subtitle: String {
        switch self {
        case .aim: return "Tạo patch Aim trên máy chủ bảo mật"
        case .shader: return "Tùy chỉnh màu Shader súng & bom keo"
        case .skin: return "Trang phục 3D, hoạt ảnh & nắm đấm"
        case .chams: return "Tùy chỉnh màu Chams nhân vật"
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
            // Catalog fallback remains usable even while offline/retrying.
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
            notices[module] = "Đã tạo & giải mã \(downloaded.fileName) (\(ByteCountFormatter.string(fromByteCount: Int64(downloaded.data.count), countStyle: .file)))"
            Haptics.success()
        } catch {
            phases[module] = .idle
            errors[module] = error.localizedDescription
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
            notices[module] = "Đã áp dụng \(pkg.fileName) vào game thành công."
            Haptics.success()
        } catch {
            phases[module] = .ready(pkg)
            errors[module] = error.localizedDescription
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
            notices[module] = "Đã khôi phục file gốc thành công."
            Haptics.success()
        } catch {
            phases[module] = .applied(pkg, receipt)
            errors[module] = error.localizedDescription
            Haptics.error()
        }
    }

    func resetForRegenerate(module: ForgeModule) {
        errors[module] = nil
        notices[module] = nil
        phases[module] = .idle
        Haptics.selection()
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
                .padding(10)
                .background(AppTheme.statusError.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else if let note = store.notices[module] {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(AppTheme.statusSuccess)
                    Text(note)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(AppTheme.gamingText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(10)
                .background(AppTheme.statusSuccess.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            HStack(spacing: 10) {
                switch phase {
                case .idle:
                    Button(action: onGenerate) {
                        HStack(spacing: 8) {
                            Image(systemName: "sparkles")
                            Text("Tạo Patch")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(AppTheme.gamingAccentGradient)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(GamingPressButtonStyle(scale: 0.98))

                case .generating:
                    HStack(spacing: 10) {
                        ProgressView().tint(.white)
                        Text("Đang tạo & mã hóa trên server...")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundColor(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(AppTheme.gamingSurface)
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AppTheme.gamingBorderGradient, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                case .ready:
                    Button(action: onApply) {
                        HStack(spacing: 8) {
                            Image(systemName: "bolt.fill")
                            Text("Apply")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(AppTheme.gamingAccentGradient)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(GamingPressButtonStyle(scale: 0.98))

                    regenerateCircleButton

                case .applying:
                    HStack(spacing: 10) {
                        ProgressView().tint(.white)
                        Text("Đang Apply vào game...")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundColor(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(AppTheme.gamingBlue.opacity(0.6))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                case .applied:
                    Button(action: onRestore) {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.uturn.backward.circle.fill")
                            Text("Restore")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(
                            LinearGradient(colors: [Color(hex: 0xFB7185), Color(hex: 0xE11D48)], startPoint: .leading, endPoint: .trailing)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(GamingPressButtonStyle(scale: 0.98))

                    regenerateCircleButton

                case .restoring:
                    HStack(spacing: 10) {
                        ProgressView().tint(.white)
                        Text("Đang khôi phục file gốc...")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundColor(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(AppTheme.statusError.opacity(0.6))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
    }

    private var regenerateCircleButton: some View {
        Button {
            onGenerate()
        } label: {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(AppTheme.gamingBlueBright)
                .frame(width: 50, height: 50)
                .background(AppTheme.gamingSurface)
                .overlay(
                    Circle()
                        .stroke(AppTheme.gamingBorderGradient, lineWidth: 1.2)
                )
                .clipShape(Circle())
        }
        .accessibilityLabel("Tạo lại patch")
        .buttonStyle(GamingPressButtonStyle(scale: 0.94))
    }
}

// MARK: - Shared Header

private struct ForgeTabHeader: View {
    let module: ForgeModule
    @Binding var showSettings: Bool

    var body: some View {
        HStack {
            HStack(spacing: 10) {
                Image(systemName: module.icon)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(AppTheme.gamingBlueBright)
                    .frame(width: 38, height: 38)
                    .background(AppTheme.gamingBlue.opacity(0.16))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(module.title)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundColor(AppTheme.gamingText)
                    Text(module.subtitle)
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.gamingTextSecondary)
                }
            }
            Spacer()
            Button {
                Haptics.light()
                showSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(AppTheme.gamingBlueBright)
                    .frame(width: 38, height: 38)
                    .background(AppTheme.gamingSurface)
                    .overlay(Circle().stroke(AppTheme.gamingBlueBright.opacity(0.35), lineWidth: 1))
                    .clipShape(Circle())
            }
        }
    }
}

// MARK: - Color Hex Helper

private extension Color {
    func toHexString() -> String {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(round(r * 255)), Int(round(g * 255)), Int(round(b * 255)))
    }
}

// MARK: - 1. Aim Tab

struct AimForgeTabView: View {
    @EnvironmentObject private var authManager: AuthManager
    @ObservedObject var store: ForgeStudioStore
    @Binding var showSettings: Bool
    @State private var selectedPreset = "drag"

    private let presets: [(id: String, title: String, desc: String)] = [
        ("drag", "Drag", "Kéo tâm mượt, tự nhiên"),
        ("check", "Cân Check", "Ổn định, cân bằng"),
        ("aimlock", "Aimlock", "Bám mục tiêu chặt"),
        ("belly", "Belly", "Khóa thân trên"),
        ("magic", "Magic", "Hỗ trợ đường đạn"),
        ("goc", "Gốc", "File mặc định của game")
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ForgeTabHeader(module: .aim, showSettings: $showSettings)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(presets, id: \.id) { item in
                        let selected = selectedPreset == item.id
                        Button {
                            Haptics.selection()
                            selectedPreset = item.id
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(item.title)
                                        .font(.system(size: 15, weight: .bold, design: .rounded))
                                        .foregroundColor(selected ? .white : AppTheme.gamingText)
                                    Spacer()
                                    if selected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundColor(AppTheme.gamingBlueBright)
                                    }
                                }
                                Text(item.desc)
                                    .font(.system(size: 11.5))
                                    .foregroundColor(AppTheme.gamingTextSecondary)
                                    .lineLimit(2)
                            }
                            .padding(13)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(selected ? AppTheme.gamingBlue.opacity(0.22) : AppTheme.gamingSurface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(selected ? AppTheme.gamingBlueBright : AppTheme.gamingBorder, lineWidth: selected ? 1.4 : 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(GamingPressButtonStyle(scale: 0.97))
                    }
                }

                ForgeActionBar(
                    module: .aim,
                    store: store,
                    onGenerate: {
                        Task { await store.generate(module: .aim, options: ["preset": selectedPreset], auth: authManager) }
                    },
                    onApply: {
                        Task { await store.apply(module: .aim, auth: authManager) }
                    },
                    onRestore: {
                        Task { await store.restore(module: .aim) }
                    }
                )
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 120)
        }
    }
}

// MARK: - 2. Shader Tab

struct ShaderForgeTabView: View {
    @EnvironmentObject private var authManager: AuthManager
    @ObservedObject var store: ForgeStudioStore
    @Binding var showSettings: Bool
    @State private var mode = "single"
    @State private var xrayColor = Color(hex: 0x38BDF8)
    @State private var outlineColor = Color(hex: 0xEC4899)
    @State private var decalColor = Color(hex: 0x147DFF)
    @State private var outlineWidth: Double = 4.0
    @State private var decalAlpha: Double = 0.85

    private let modes: [(id: String, label: String)] = [
        ("single", "1 Màu"),
        ("seven", "7 Màu"),
        ("scan", "Scan"),
        ("restore", "Gốc")
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ForgeTabHeader(module: .shader, showSettings: $showSettings)

                Picker("Chế độ Shader", selection: $mode) {
                    ForEach(modes, id: \.id) { m in
                        Text(m.label).tag(m.id)
                    }
                }
                .pickerStyle(.segmented)

                if mode == "single" {
                    VStack(spacing: 14) {
                        ColorPicker("Màu X-Ray ruột súng", selection: $xrayColor, supportsOpacity: false)
                        Divider().background(AppTheme.gamingBorder)
                        ColorPicker("Màu viền súng", selection: $outlineColor, supportsOpacity: false)
                        Divider().background(AppTheme.gamingBorder)
                        ColorPicker("Màu bom keo (Decal)", selection: $decalColor, supportsOpacity: false)
                        Divider().background(AppTheme.gamingBorder)
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Độ dày viền")
                                Spacer()
                                Text(String(format: "%.1f", outlineWidth)).foregroundColor(AppTheme.gamingBlueBright)
                            }
                            Slider(value: $outlineWidth, in: 1.0...10.0, step: 0.5)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Độ đậm bom keo")
                                Spacer()
                                Text("\(Int(decalAlpha * 100))%").foregroundColor(AppTheme.gamingBlueBright)
                            }
                            Slider(value: $decalAlpha, in: 0.1...1.0, step: 0.05)
                        }
                    }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(AppTheme.gamingText)
                    .padding(16)
                    .background(AppTheme.gamingSurface)
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AppTheme.gamingBorder, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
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
                    onApply: {
                        Task { await store.apply(module: .shader, auth: authManager) }
                    },
                    onRestore: {
                        Task { await store.restore(module: .shader) }
                    }
                )
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 120)
        }
    }
}

// MARK: - 3. Chams Tab

struct ChamsForgeTabView: View {
    @EnvironmentObject private var authManager: AuthManager
    @ObservedObject var store: ForgeStudioStore
    @Binding var showSettings: Bool
    @State private var mode = "single"
    @State private var chamsColor = Color(hex: 0xFF2A5F)

    private let modes: [(id: String, label: String)] = [
        ("single", "1 Màu"),
        ("scan", "Scan"),
        ("restore", "Gốc")
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ForgeTabHeader(module: .chams, showSettings: $showSettings)

                Picker("Chế độ Chams", selection: $mode) {
                    ForEach(modes, id: \.id) { m in
                        Text(m.label).tag(m.id)
                    }
                }
                .pickerStyle(.segmented)

                if mode == "single" {
                    VStack(spacing: 12) {
                        ColorPicker("Màu Chams nhân vật (_MaskColor)", selection: $chamsColor, supportsOpacity: false)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(AppTheme.gamingText)
                    }
                    .padding(16)
                    .background(AppTheme.gamingSurface)
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AppTheme.gamingBorder, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }

                ForgeActionBar(
                    module: .chams,
                    store: store,
                    onGenerate: {
                        let opts: [String: Any] = ["mode": mode, "color": chamsColor.toHexString()]
                        Task { await store.generate(module: .chams, options: opts, auth: authManager) }
                    },
                    onApply: {
                        Task { await store.apply(module: .chams, auth: authManager) }
                    },
                    onRestore: {
                        Task { await store.restore(module: .chams) }
                    }
                )
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 120)
        }
    }
}

// MARK: - 4. Skin Tab (Embedded 3D WKWebView + Outfits + Hoạt ảnh + Nắm đấm)

private struct ForgeSkin3DWebView: UIViewRepresentable {
    let urlString: String

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let view = WKWebView(frame: .zero, configuration: config)
        view.isOpaque = false
        view.backgroundColor = UIColor(AppTheme.gamingSurface)
        view.scrollView.isScrollEnabled = false
        if let url = URL(string: urlString) {
            view.load(URLRequest(url: url))
        }
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if let url = URL(string: urlString), uiView.url?.absoluteString != url.absoluteString {
            uiView.load(URLRequest(url: url))
        }
    }
}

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

    private var previewURLWithSelection: String {
        var comps = URLComponents(string: store.previewBaseURL)
        if !selection.isEmpty {
            comps?.queryItems = selection.sorted(by: { $0.key < $1.key }).map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        return comps?.url?.absoluteString ?? store.previewBaseURL
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                ForgeTabHeader(module: .skin, showSettings: $showSettings)

                // Embedded 3D Preview WebView
                ForgeSkin3DWebView(urlString: previewURLWithSelection)
                    .frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(AppTheme.gamingBorderGradient, lineWidth: 1)
                    )

                // Outfit Categories from Server Catalog
                if !store.skinFields.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(store.skinFields) { field in
                                let active = field.key == selectedFieldKey
                                Button {
                                    Haptics.selection()
                                    selectedFieldKey = field.key
                                } label: {
                                    Text(field.label)
                                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                        .foregroundColor(active ? .white : AppTheme.gamingTextSecondary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(active ? AppTheme.gamingBlue : AppTheme.gamingSurface)
                                        .clipShape(Capsule())
                                }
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
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundColor(isPicked ? .white : AppTheme.gamingText)
                                            .lineLimit(1)
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 8)
                                            .background(isPicked ? AppTheme.gamingViolet.opacity(0.45) : AppTheme.gamingSurface)
                                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(isPicked ? AppTheme.gamingBlueBright : AppTheme.gamingBorder, lineWidth: 1))
                                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    }
                                }
                            }
                        }
                    }
                }

                // Independent Hoạt ảnh & Nắm đấm toggles
                VStack(spacing: 12) {
                    Toggle("Bật Hoạt ảnh (Bơm máu / Lốp / Cửa sổ)", isOn: $animationEnabled)
                        .tint(AppTheme.gamingBlue)
                    if animationEnabled {
                        Picker("Bơm máu", selection: $healStyle) {
                            ForEach(0..<animNames.count, id: \.self) { Text(animNames[$0]).tag($0) }
                        }
                        Picker("Nhảy lốp xe", selection: $tireStyle) {
                            ForEach(0..<animNames.count, id: \.self) { Text(animNames[$0]).tag($0) }
                        }
                        Picker("Nhảy cửa sổ", selection: $windowStyle) {
                            ForEach(0..<animNames.count, id: \.self) { Text(animNames[$0]).tag($0) }
                        }
                    }
                    Divider().background(AppTheme.gamingBorder)
                    Toggle("Bật Nắm đấm", isOn: $fistEnabled)
                        .tint(AppTheme.gamingPink)
                    if fistEnabled {
                        Picker("Kiểu nắm đấm", selection: $fistStyle) {
                            ForEach(1..<fistNames.count, id: \.self) { Text(fistNames[$0]).tag($0) }
                        }
                        .pickerStyle(.menu)
                    }
                }
                .font(.system(size: 13.5, weight: .medium))
                .foregroundColor(AppTheme.gamingText)
                .padding(14)
                .background(AppTheme.gamingSurface)
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppTheme.gamingBorder, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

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
                    onApply: {
                        Task { await store.apply(module: .skin, auth: authManager) }
                    },
                    onRestore: {
                        Task { await store.restore(module: .skin) }
                    }
                )
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 120)
        }
        .task {
            await store.loadCatalogIfNeeded(auth: authManager)
        }
    }
}
