import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ContainerScanProgressView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var progress: ContainerScanProgress
    var isPreparation = false
    var isPreparing = false
    var preparationReady = false
    var preparationError: String?
    var onRetry: (() -> Void)?
    var onContinue: (() -> Void)?
    private var state: ContainerScanSnapshot { progress.snapshot }

    var body: some View {
        ZStack {
            AppTheme.gamingBackground.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    Image(systemName: state.phase == .scanning ? "gearshape.2" : "sparkles")
                        .font(.system(size: 30))
                        .foregroundColor(AppTheme.gamingBlueBright)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.title3.bold())
                        Text("NovaX · Chuẩn bị chức năng")
                            .font(.caption).foregroundColor(AppTheme.gamingTextSecondary)
                    }
                    Spacer()
                    if state.phase == .scanning || isPreparing { ProgressView().tint(AppTheme.gamingBlueBright) }
                }
                Text(preparationError != nil || state.phase == .failed
                     ? "Chưa thể hoàn tất. Hãy thử lại sau giây lát."
                     : preparationReady || state.phase == .resolved
                     ? "NovaX đã sẵn sàng. Bạn có thể tiếp tục."
                     : "Vui lòng giữ NovaX ở màn hình này trong lúc chuẩn bị.")
                    .font(.subheadline).foregroundColor(AppTheme.gamingTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if state.total > 0 {
                    ProgressView(value: state.fraction).tint(AppTheme.gamingBlueBright)
                    HStack {
                        Text("Tiến trình: \(Int(state.fraction * 100))%")
                        Spacer()
                    }.font(.caption).foregroundColor(AppTheme.gamingTextSecondary)
                    Text("Thời gian hoàn tất có thể khác nhau tùy thiết bị.")
                        .font(.caption2).foregroundColor(AppTheme.gamingTextSecondary)
                }
                if state.phase == .failed || preparationError != nil {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .foregroundColor(AppTheme.statusError)
                            Text("Chưa thể hoàn tất chuẩn bị")
                                .font(.subheadline.bold())
                                .foregroundColor(AppTheme.statusError)
                        }
                        Text("Kiểm tra kết nối và thử lại. Nếu tình trạng tiếp diễn, hãy liên hệ hỗ trợ.")
                            .font(.caption)
                            .foregroundColor(AppTheme.gamingTextSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(AppTheme.gamingSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(AppTheme.statusError.opacity(0.35), lineWidth: 1))
                } else if state.phase == .resolved || preparationReady {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(AppTheme.gamingBlueBright)
                        Text("Đã chuẩn bị thành công.")
                            .font(.subheadline)
                            .foregroundColor(AppTheme.gamingText)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.gamingSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                if isPreparation && !isPreparing {
                    Button(preparationReady ? "Vào ứng dụng" : "Thử lại") {
                        if preparationReady { onContinue?() } else { onRetry?() }
                    }
                    .buttonStyle(.borderedProminent).tint(AppTheme.gamingBlue)
                    .frame(maxWidth: .infinity)
                } else {
                Button(state.phase == .scanning || isPreparing ? (progress.cancelPending ? "Đang dừng…" : "Dừng chuẩn bị") : "Đóng") {
                    if state.phase == .scanning { progress.requestCancellation() } else { progress.dismiss(); dismiss() }
                }
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.gamingBlue)
                .frame(maxWidth: .infinity)
                .disabled(progress.cancelPending)
                }
            }
            .padding(22)
            .frame(maxWidth: 620)
            .foregroundColor(AppTheme.gamingText)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .interactiveDismissDisabled(state.phase == .scanning)
    }

    private var title: String {
        if isPreparation {
            if preparationReady { return "Đã chuẩn bị xong iOS \(AppInfo.versionTuple.major)" }
            if isPreparing { return progress.cancelPending ? "Đang dừng chuẩn bị" : "Đang chuẩn bị NovaX" }
            if preparationError != nil { return "Chưa chuẩn bị xong" }
            return "Chuẩn bị NovaX"
        }
        switch state.phase {
        case .idle: return "Chuẩn bị NovaX"
        case .scanning: return progress.cancelPending ? "Đang dừng chuẩn bị" : "Đang chuẩn bị chức năng"
        case .resolved: return "Đã sẵn sàng"
        case .failed: return "Chưa hoàn tất chuẩn bị"
        case .cancelled: return "Đã dừng chuẩn bị"
        case .interrupted: return "Lần chuẩn bị trước bị gián đoạn"
        }
    }
}

struct IOS27PreparationView: View {
    @ObservedObject var preparation: IOS27ContainerPreparation
    @ObservedObject var auth: AuthManager
    @ObservedObject private var progress = ContainerScanProgress.shared
    @State private var showCarrierPicker = false
    @State private var carrierError: String?

    private var isPreparing: Bool { preparation.state == .idle || preparation.state == .preparing }
    private var isReady: Bool { preparation.state == .ready }
    private var platformLabel: String { "iOS \(AppInfo.versionTuple.major)" }
    private var isHotdogRoute: Bool {
        if ExploitSupportPolicy.currentEffectiveAccessProvider == .hotdog { return true }
        guard HotdogHelper.isOSSupported, let failure = preparation.failure else { return false }
        return failure.localizedCaseInsensitiveContains("hotd0g")
            || failure.localizedCaseInsensitiveContains("carrier")
            || failure.localizedCaseInsensitiveContains("4097")
            || failure.localizedCaseInsensitiveContains("siriactionsd")
    }

    private var failureDetailText: String {
        if let carrierError, !carrierError.isEmpty { return carrierError }
        if isHotdogRoute, let diag = HotdogHelper.diagnosticMessage, !diag.isEmpty {
            return diag
        }
        if let failure = preparation.failure, !failure.isEmpty {
            return Self.friendlyFailureMessage(failure)
        }
        return "Hãy thử lại sau giây lát. Nếu tình trạng tiếp diễn, hãy liên hệ hỗ trợ."
    }

    private static func friendlyFailureMessage(_ raw: String) -> String {
        if raw.localizedCaseInsensitiveContains("no FileProvider carrier")
            || raw.localizedCaseInsensitiveContains("FileProvider carrier")
            || raw.localizedCaseInsensitiveContains("carrier") {
            return "Cần chọn một thư mục nằm trong mục 'Trên iPhone' (FileProvider carrier). Bấm 'Chọn thư mục carrier (Trên iPhone)' bên dưới và chọn một thư mục bất kỳ trong Tệp → Trên iPhone."
        }
        if raw.localizedCaseInsensitiveContains("4097")
            || raw.localizedCaseInsensitiveContains("siriactionsd")
            || raw.localizedCaseInsensitiveContains("VoiceShortcuts")
            || raw.localizedCaseInsensitiveContains("doesn't recognize") {
            return "Dịch vụ Siri Shortcuts (siriactionsd) chưa nhận diện được chữ ký của bản cài đặt này (4097). Hãy khởi động lại iPhone hoặc ký lại bằng chứng chỉ khác (bật Match provisioning identifier)."
        }
        if raw.contains("Bản ký bị lệch định danh")
            || raw.contains("application-identifier")
            || raw.contains("chưa ghi nhận đăng ký") {
            return raw
        }
        if raw.contains("WQ02")
            || raw.contains("Chưa xác minh được thư mục dữ liệu")
            || raw.contains("active (") {
            return "Chưa tìm thấy dữ liệu Free Fire (com.garena.ffvn) trên thiết bị. Hãy kiểm tra bạn đã cài đúng bản Free Fire chưa rồi bấm Thử lại."
        }
        if raw.contains("WQ04")
            || raw.contains("App Group") {
            return "Bản ký hiện tại chưa có quyền App Group hợp lệ (WQ04). Hãy ký lại bằng chứng chỉ hỗ trợ App Group hoặc dùng tùy chọn chọn thư mục carrier bên dưới."
        }
        if let firstLine = raw.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: true).first,
           !firstLine.isEmpty {
            return String(firstLine.prefix(240))
        }
        return "Hãy thử lại sau giây lát. Nếu tình trạng tiếp diễn, hãy liên hệ hỗ trợ."
    }

    var body: some View {
        ZStack {
            GamingBackdrop()
            ScrollView {
                VStack(spacing: 32) {
                    VStack(spacing: 20) {
                        AppLogo(size: 96)
                            .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous)
                                .stroke(AppTheme.gamingBorderGradient, lineWidth: 1))
                            .shadow(color: AppTheme.gamingBlue.opacity(0.20), radius: 28, y: 8)
                            .accessibilityLabel("NovaX")
                        Text("NOVAX")
                            .font(.system(size: 13, weight: .semibold)).tracking(5)
                            .foregroundColor(AppTheme.gamingTextSecondary)
                    }

                    VStack(spacing: 12) {
                        Text(isReady ? "Đã sẵn sàng cho \(platformLabel)" : isPreparing ? "Đang chuẩn bị cho \(platformLabel)" : "Chưa thể hoàn tất chuẩn bị")
                            .font(.system(size: 24, weight: .bold))
                            .multilineTextAlignment(.center)
                        Text(isReady ? "NovaX đã sẵn sàng. Bạn có thể tiếp tục." : isPreparing ? "Vui lòng giữ NovaX ở màn hình này." : "Hãy thử lại hoặc gửi thông tin lỗi để được hỗ trợ.")
                            .font(.subheadline)
                            .foregroundColor(AppTheme.gamingTextSecondary)
                            .multilineTextAlignment(.center)
                    }

                    preparationProgress

                    if preparation.failure != nil || carrierError != nil {
                        VStack(alignment: .leading, spacing: 12) {
                            Label("Không thể chuẩn bị \(platformLabel)", systemImage: "exclamationmark.circle.fill")
                                .font(.subheadline.bold())
                                .foregroundColor(AppTheme.statusError)
                            Text(failureDetailText)
                                .font(.caption)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(18)
                        .background(AppTheme.gamingSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(AppTheme.statusError.opacity(0.35), lineWidth: 1))
                        .accessibilityElement(children: .contain)
                    }

                    preparationActions
                }
                .frame(maxWidth: 360)
                .padding(.horizontal, 28)
                .padding(.vertical, 40)
                .frame(maxWidth: .infinity)
                .frame(minHeight: UIScreen.main.bounds.height * 0.78)
            }
        }
        .foregroundColor(AppTheme.gamingText)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .interactiveDismissDisabled(isPreparing)
        .task {
            // Let SwiftUI draw the gate before any private native API runs.
            do { try await Task.sleep(nanoseconds: 200_000_000) } catch { return }
            await preparation.prepareIfNeeded()
        }
        .onChange(of: preparation.failure) { failure in
            guard let failure, !failure.isEmpty else { return }
            let fullLog = "NovaX · Chuẩn bị \(platformLabel)\n\(failure)\n\n\(progress.shareText)"
            ClientErrorReporter.shared.report(
                key: auth.licenseKey,
                action: "Chuẩn bị \(platformLabel)",
                message: failure,
                fullLog: fullLog
            )
        }
        .sheet(isPresented: $showCarrierPicker) {
            HotdogCarrierFolderPicker { url in
                guard let url else { return }
                if HotdogHelper.setCarrierURL(url) {
                    carrierError = nil
                    Task { await preparation.prepareIfNeeded(force: true) }
                } else {
                    carrierError = "Thư mục vừa chọn không cung cấp FileProvider bookmark. Hãy chọn một thư mục nằm trong mục 'Trên iPhone' rồi thử lại."
                }
            }
        }
    }

    @ViewBuilder
    private var preparationProgress: some View {
        if isPreparing && progress.snapshot.total == 0 {
            ProgressView().progressViewStyle(.linear)
                .tint(AppTheme.gamingBlueBright)
                .accessibilityLabel("Đang chuẩn bị cho \(platformLabel)")
        } else {
            ProgressView(value: isReady ? 1 : progress.snapshot.fraction)
                .progressViewStyle(.linear)
                .tint(AppTheme.gamingBlueBright)
                .accessibilityLabel(isReady ? "Đã chuẩn bị xong" : "Tiến trình chuẩn bị \(platformLabel)")
        }
    }

    @ViewBuilder
    private var preparationActions: some View {
        if isPreparing {
            Button(progress.cancelPending ? "Đang dừng…" : "Hủy chuẩn bị") {
                preparation.cancel()
            }
            .font(.subheadline)
            .foregroundColor(AppTheme.gamingTextSecondary)
            .disabled(progress.cancelPending)
        } else {
            Button {
                if isReady { preparation.enterApplication() }
                else {
                    Task { await preparation.prepareIfNeeded(force: true) }
                }
            } label: {
                Text(isReady ? "Vào ứng dụng" : "Thử lại")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 16)
                    .background(AppTheme.gamingAccentGradient)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(GamingPressButtonStyle())

            if !isReady && isHotdogRoute {
                Button(HotdogHelper.hasCarrier ? "Chọn lại thư mục carrier (Trên iPhone)" : "Chọn thư mục carrier (Trên iPhone)") {
                    carrierError = nil
                    showCarrierPicker = true
                }
                .font(.subheadline.weight(.medium))
                .foregroundColor(AppTheme.gamingBlueBright)

            }
        }
    }
}

private struct HotdogCarrierFolderPicker: UIViewControllerRepresentable {
    let onPick: (URL?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL?) -> Void
        init(onPick: @escaping (URL?) -> Void) { self.onPick = onPick }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls.first)
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onPick(nil)
        }
    }
}
