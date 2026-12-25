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
                if state.phase == .failed || state.phase == .interrupted || state.phase == .cancelled || preparationError != nil {
                    PreparationGuideCard(
                        title: "Chưa thể hoàn tất chuẩn bị",
                        guide: PreparationFailureGuide.resolve(
                            rawError: preparationError ?? (state.detail.isEmpty ? nil : state.detail),
                            phase: state.phase,
                            supportsHotdogCarrier: HotdogHelper.isOSSupported
                        )
                    )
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
            || failure.localizedCaseInsensitiveContains("WQ04")
            || failure.localizedCaseInsensitiveContains("App Group")
    }

    private var failureGuide: PreparationFailureGuide {
        PreparationFailureGuide.resolve(
            rawError: carrierError ?? preparation.failure,
            diagnostic: isHotdogRoute ? HotdogHelper.diagnosticMessage : nil,
            hotdogStatus: isHotdogRoute ? HotdogHelper.statusText : nil,
            supportsHotdogCarrier: isHotdogRoute
        )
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
                        PreparationGuideCard(
                            title: "Không thể chuẩn bị \(platformLabel)",
                            guide: failureGuide
                        )
                        .accessibilityElement(children: .contain)
                    }

                    preparationActions
                }
                .frame(maxWidth: 400)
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

// MARK: - Structured Error Classification & Per-Error Troubleshooting Guide

struct PreparationFailureGuide: Equatable {
    let badge: String
    let summary: String
    let steps: [String]

    static func resolve(
        rawError: String?,
        diagnostic: String? = nil,
        hotdogStatus: String? = nil,
        phase: ContainerScanPhase? = nil,
        supportsHotdogCarrier: Bool = false
    ) -> PreparationFailureGuide {
        let raw = (rawError ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let diag = (diagnostic ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let status = (hotdogStatus ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let primary = !diag.isEmpty ? diag : raw
        let combined = [raw, diag, status].filter { !$0.isEmpty }.joined(separator: "\n")

        if raw.localizedCaseInsensitiveContains("không cung cấp FileProvider bookmark") {
            return PreparationFailureGuide(
                badge: "CARRIER KHÔNG HỢP LỆ",
                summary: raw,
                steps: [
                    "Mở ứng dụng Tệp (Files) trên iPhone và chọn mục Trên iPhone (On My iPhone).",
                    "Tạo mới hoặc chọn sẵn một thư mục nằm trực tiếp trong Trên iPhone (không dùng iCloud Drive hoặc Mục gần đây).",
                    "Bấm \"Chọn lại thư mục carrier (Trên iPhone)\" bên dưới và mở đúng thư mục đó."
                ]
            )
        }

        if phase == .cancelled || phase == .interrupted
            || raw.localizedCaseInsensitiveContains("Đã dừng chuẩn bị")
            || raw.localizedCaseInsensitiveContains("bị gián đoạn") {
            return PreparationFailureGuide(
                badge: "BỊ GIÁN ĐOẠN",
                summary: raw.isEmpty ? "Quá trình chuẩn bị đã bị dừng giữa chừng trước khi hoàn tất." : raw,
                steps: [
                    "Giữ nguyên ứng dụng NovaX mở trên màn hình trong suốt lúc quét, không vuốt thoát app hay khóa màn hình.",
                    "Bấm \"Thử lại\" bên dưới để NovaX quét tiếp từ mốc hiện tại."
                ]
            )
        }

        if raw.localizedCaseInsensitiveContains("Thời gian thiết bị") {
            return PreparationFailureGuide(
                badge: "LỆCH GIỜ HỆ THỐNG",
                summary: raw,
                steps: [
                    "Mở Cài đặt iPhone → Cài đặt chung → Ngày & giờ.",
                    "Bật \"Đặt tự động\" để đồng bộ giờ máy chủ.",
                    "Quay lại NovaX và bấm \"Thử lại\"."
                ]
            )
        }

        if raw.localizedCaseInsensitiveContains("Vui lòng đăng nhập")
            || raw.localizedCaseInsensitiveContains("key_invalid") {
            return PreparationFailureGuide(
                badge: "PHIÊN / KEY",
                summary: raw,
                steps: [
                    "Kiểm tra lại trạng thái key bản quyền (chưa hết hạn, chưa bị khóa hoặc đổi thiết bị).",
                    "Đăng nhập lại key ở màn hình khóa nếu cần, rồi bấm \"Thử lại\"."
                ]
            )
        }

        if raw.localizedCaseInsensitiveContains("xác minh kết nối bảo mật")
            || raw.localizedCaseInsensitiveContains("Mất kết nối") {
            return PreparationFailureGuide(
                badge: "MẠNG / KẾT NỐI",
                summary: raw,
                steps: [
                    "Kiểm tra Wi-Fi hoặc 4G/5G đang hoạt động ổn định; tạm tắt VPN hoặc DNS chặn nếu kết nối bị treo.",
                    "Giữ NovaX ở màn hình chính và bấm \"Thử lại\"."
                ]
            )
        }

        if combined.contains("Bản ký bị lệch định danh")
            || combined.localizedCaseInsensitiveContains("application-identifier")
            || combined.localizedCaseInsensitiveContains("chưa ghi nhận đăng ký")
            || combined.localizedCaseInsensitiveContains("doesn't recognize this app's signature") {
            let detail = raw.contains("Bản ký bị lệch định danh")
                ? raw
                : "Định danh Bundle ID của bản NovaX vừa cài không trùng khớp với chứng chỉ ký (application-identifier)."
            return PreparationFailureGuide(
                badge: "LỆCH ĐỊNH DANH",
                summary: detail,
                steps: [
                    "Trong công cụ ký (ESign, GBox, KSign...), kiểm tra lại ô Bundle ID: không thêm khoảng trắng thừa và không giữ mặc định com.apple.mobile.MobileHouseArrest nếu chứng chỉ không cấp đúng ID đó.",
                    "Bật tùy chọn \"Match provisioning identifier\" (hoặc nhập Bundle ID trùng khít với application-identifier trong chứng chỉ).",
                    "Gỡ app NovaX đang cài trên máy, ký lại đúng định danh rồi cài lại."
                ]
            )
        }

        if combined.localizedCaseInsensitiveContains("[siri=0") {
            return PreparationFailureGuide(
                badge: "THIẾU QUYỀN SIRI",
                summary: "Bản ký IPA hiện tại bị thiếu quyền Siri (com.apple.developer.siri) nên iOS từ chối kết nối dịch vụ VoiceShortcuts (4097).",
                steps: [
                    "Đổi sang chứng chỉ hoặc công cụ ký có giữ nguyên đầy đủ entitlement (Siri & App Group).",
                    "Gỡ bản NovaX cũ trên máy rồi ký và cài lại bản mới.",
                    "Sau khi cài xong, khởi động lại iPhone 1 lần rồi mở lại NovaX."
                ]
            )
        }

        if combined.localizedCaseInsensitiveContains("4097")
            || combined.localizedCaseInsensitiveContains("siriactionsd")
            || combined.localizedCaseInsensitiveContains("VoiceShortcuts") {
            if combined.localizedCaseInsensitiveContains("EPERM")
                || combined.localizedCaseInsensitiveContains("từ chối kết nối") {
                return PreparationFailureGuide(
                    badge: "EPERM · SIRI",
                    summary: "Dịch vụ Siri Shortcuts (siriactionsd) trên iPhone đang tạm khóa kết nối từ bản cài đặt này (EPERM).",
                    steps: [
                        "Khởi động lại iPhone hoàn toàn để làm mới tiến trình siriactionsd.",
                        "Sau khi lên nguồn, chờ khoảng 10 giây rồi mở NovaX và bấm \"Thử lại\" (không bấm liên tiếp quá nhanh)."
                    ]
                )
            }
            let missingDev = combined.localizedCaseInsensitiveContains("dev=0")
            return PreparationFailureGuide(
                badge: "MÃ 4097 · SIRI",
                summary: missingDev
                    ? "Dịch vụ Siri Shortcuts (siriactionsd) chưa công nhận đầy đủ quyền/chữ ký của bản cài đặt này (4097)."
                    : "Dịch vụ Siri Shortcuts (siriactionsd) trên iPhone chưa phản hồi kịp hoặc chưa đồng bộ chữ ký app mới cài (4097).",
                steps: [
                    "Khởi động lại iPhone hoàn toàn rồi mở lại NovaX để siriactionsd nhận diện lại ứng dụng.",
                    "Mở thử ứng dụng Phím tắt (Shortcuts) mặc định trên iPhone 1 lần rồi quay lại NovaX bấm \"Thử lại\".",
                    "Nếu khởi động lại vẫn báo lỗi 4097, chứng chỉ/công cụ ký hiện tại không tương thích với siriactionsd — hãy ký lại bằng chứng chỉ khác và bật Match provisioning identifier."
                ]
            )
        }

        if combined.localizedCaseInsensitiveContains("EPERM")
            || combined.localizedCaseInsensitiveContains("từ chối kết nối") {
            return PreparationFailureGuide(
                badge: "EPERM · SIRI",
                summary: "Dịch vụ hệ thống tạm thời từ chối cấp quyền kết nối cho hotd0g (EPERM).",
                steps: [
                    "Khởi động lại iPhone hoàn toàn để giải phóng dịch vụ hệ thống.",
                    "Mở lại NovaX và bấm \"Thử lại\"."
                ]
            )
        }

        if combined.localizedCaseInsensitiveContains("no FileProvider carrier")
            || combined.localizedCaseInsensitiveContains("FileProvider")
            || combined.localizedCaseInsensitiveContains("carrier") {
            return PreparationFailureGuide(
                badge: "CHƯA CÓ CARRIER",
                summary: "Trên phiên bản iOS này, hotd0g cần một thư mục nằm trong \"Trên iPhone\" làm cầu nối FileProvider (carrier).",
                steps: [
                    "Mở app Tệp (Files) → vào mục Trên iPhone (On My iPhone) → tạo mới hoặc chọn sẵn một thư mục bất kỳ.",
                    "Quay lại NovaX, bấm \"Chọn thư mục carrier (Trên iPhone)\" ngay bên dưới.",
                    "Chọn đúng thư mục trong Trên iPhone (không chọn iCloud Drive) để NovaX tự quét lại."
                ]
            )
        }

        if combined.contains("WQ04")
            || combined.localizedCaseInsensitiveContains("App Group")
            || combined.localizedCaseInsensitiveContains("Quyền đọc thư mục container bị từ chối") {
            var steps = [
                "Kiểm tra lại công cụ ký (ESign, GBox, KSign...): không tắt quyền App Group khi ký hoặc hãy dùng chứng chỉ có hỗ trợ App Group.",
                "Gỡ bản NovaX cũ rồi ký và cài lại bản mới có App Group hợp lệ."
            ]
            if supportsHotdogCarrier {
                steps.append("Hoặc bấm \"Chọn thư mục carrier (Trên iPhone)\" bên dưới và chọn một thư mục trong Tệp → Trên iPhone để chạy nhánh hotd0g không cần App Group.")
            }
            return PreparationFailureGuide(
                badge: "WQ04 · APP GROUP",
                summary: "Bản ký NovaX hiện tại không có App Group ghi được (WQ04) nên worse_query chưa tạo được vùng đệm.",
                steps: steps
            )
        }

        if combined.contains("WQ02")
            || combined.localizedCaseInsensitiveContains("Chưa xác minh được thư mục dữ liệu")
            || combined.localizedCaseInsensitiveContains("active (") {
            return PreparationFailureGuide(
                badge: "WQ02 · FREE FIRE",
                summary: "Đã quét được thư mục ứng dụng nhưng chưa tìm thấy dữ liệu của Free Fire VN (com.garena.ffvn) trên máy.",
                steps: [
                    "Kiểm tra trên iPhone đã cài đúng bản Free Fire thường từ App Store Việt Nam (com.garena.ffvn), không phải Free Fire MAX hoặc bản vùng khác.",
                    "Mở game Free Fire chạy ít nhất 1 lần tới màn hình tải/đăng nhập để iOS tạo thư mục dữ liệu game.",
                    "Quay lại NovaX và bấm \"Thử lại\"."
                ]
            )
        }

        if combined.localizedCaseInsensitiveContains("NSCocoaErrorDomain 260")
            || combined.localizedCaseInsensitiveContains("grant failed")
            || combined.localizedCaseInsensitiveContains("không tồn tại trên thiết bị") {
            return PreparationFailureGuide(
                badge: "LỖI ĐƯỜNG DẪN 260",
                summary: "Đường dẫn container vừa thay đổi hoặc chưa sẵn sàng tại thời điểm cấp quyền.",
                steps: [
                    "Đảm bảo Free Fire không đang cập nhật, tải lại hoặc bị gỡ giữa chừng trên App Store.",
                    "Mở Free Fire 1 lần rồi quay lại NovaX bấm \"Thử lại\"."
                ]
            )
        }

        if combined.contains("WQ08")
            || combined.contains("WQ09")
            || combined.localizedCaseInsensitiveContains("đang dò thư mục dữ liệu cho một thao tác khác") {
            return PreparationFailureGuide(
                badge: "XUNG ĐỘT QUÉT",
                summary: primary.isEmpty ? "Tác vụ cấp quyền gặp gián đoạn hoặc đang xung đột luồng quét." : primary,
                steps: [
                    "Vuốt đóng hoàn toàn ứng dụng NovaX từ trình đa nhiệm rồi mở lại.",
                    "Bấm \"Thử lại\" và giữ app ở màn hình chính cho đến khi quét xong."
                ]
            )
        }

        let fallbackSummary: String
        if let firstLine = primary.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: true).first,
           !firstLine.isEmpty {
            fallbackSummary = String(firstLine.prefix(220))
        } else {
            fallbackSummary = "Chưa thể hoàn tất chuẩn bị quyền truy cập trên phiên bản iOS này."
        }
        return PreparationFailureGuide(
            badge: "LỖI CHUẨN BỊ",
            summary: fallbackSummary,
            steps: [
                "Kiểm tra mạng ổn định và Free Fire VN đã được cài đặt, mở sẵn ít nhất 1 lần.",
                "Khởi động lại iPhone nếu lỗi lặp lại nhiều lần rồi bấm \"Thử lại\".",
                "Nếu vẫn không vào được, chụp lại thông báo lỗi này và liên hệ hỗ trợ để kiểm tra log."
            ]
        )
    }
}

private struct PreparationGuideCard: View {
    let title: String
    let guide: PreparationFailureGuide

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Label(title, systemImage: "exclamationmark.circle.fill")
                    .font(.subheadline.bold())
                    .foregroundColor(AppTheme.statusError)
                Spacer(minLength: 6)
                Text(guide.badge)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(AppTheme.statusWarning)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(AppTheme.statusWarning.opacity(0.14))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(AppTheme.statusWarning.opacity(0.35), lineWidth: 0.8))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }

            Text(guide.summary)
                .font(.caption)
                .foregroundColor(AppTheme.gamingText)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 8) {
                Text("HƯỚNG DẪN KHẮC PHỤC")
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(0.8)
                    .foregroundColor(AppTheme.gamingBlueBright)

                ForEach(Array(guide.steps.enumerated()), id: \.offset) { idx, step in
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(idx + 1)")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                            .frame(width: 18, height: 18)
                            .background(AppTheme.gamingBlue.opacity(0.85))
                            .clipShape(Circle())
                            .padding(.top, 1)

                        Text(step)
                            .font(.caption)
                            .foregroundColor(AppTheme.gamingTextSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.gamingBackgroundRaised)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(AppTheme.gamingBorder, lineWidth: 1))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(AppTheme.gamingSurface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .stroke(AppTheme.statusError.opacity(0.35), lineWidth: 1))
    }
}
