import SwiftUI
import UniformTypeIdentifiers

private func userFacingFeatureText(_ raw: String, fallback: String) -> String {
    let hiddenTerms = [".3105", "3105", "patch", "file", "tệp"]
    let cleaned = hiddenTerms.reduce(raw) { value, term in
        value.replacingOccurrences(of: term, with: "", options: .caseInsensitive)
    }
    let normalized = cleaned
        .split(whereSeparator: { $0.isWhitespace })
        .joined(separator: " ")
    return normalized.isEmpty ? fallback : normalized
}

struct FeaturesView: View {
    var showSystemDashboard: Binding<Bool>? = nil
    @EnvironmentObject private var service: FeaturePatchService
    @EnvironmentObject private var authManager: AuthManager
    @ObservedObject private var protectedDownloads = ProtectedDownloadService.shared
    @State private var selectedCategoryID: Int?
    @State private var showCategoryPicker = false
    @State private var activeToast: ToastInfo?
    @State private var contentVisible = false
    @State private var recoveryBusy = false
    @State private var showingRecoveryImport = false
    @State private var backupPassword = ""
    @State private var backupPrompt = false
    @State private var exportTarget: CatalogRecoveryItem?
    @State private var importURL: URL?
    @State private var shareBackup: RecoveryShareRequest?
    @State private var changedRecoveryTarget: CatalogRecoveryItem?
    @State private var showingChangedRecovery = false

    var body: some View {
        NavigationStack {
            ZStack {
                GamingBackdrop()

                ScrollView {
                    VStack(spacing: 20) {
                        categoryPanel
                        recoveryPanel
                        patchPanel
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 120)
                    .opacity(contentVisible ? 1 : 0)
                    .offset(y: contentVisible ? 0 : 16)
                    .animation(.easeOut(duration: 0.42), value: contentVisible)
                }
            }
            .navigationTitle("Chức năng")
            .navigationBarTitleDisplayMode(.inline)
            .tint(AppTheme.gamingBlueBright)
            .toolbar {
                if let showSystemDashboard = showSystemDashboard {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button {
                            Haptics.soft()
                            showSystemDashboard.wrappedValue = true
                        } label: {
                            Image(systemName: "gearshape.fill")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(AppTheme.gamingBlueBright)
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(AppTheme.gamingSurface.opacity(0.8)))
                                .overlay(Circle().stroke(AppTheme.gamingBlueBright.opacity(0.35), lineWidth: 1))
                                .shadow(color: AppTheme.gamingBlueBright.opacity(0.3), radius: 6)
                        }
                    }
                }
            }
            .refreshable { await service.syncFromServer(auth: authManager) }
            .onAppear {
                if !service.categories.contains(where: { $0.id == selectedCategoryID }), let first = service.categories.first {
                    selectedCategoryID = first.id
                }
                service.preloadCategoryImages()
                service.preloadPatchImages()
                withAnimation(.easeOut(duration: 0.42)) {
                    contentVisible = true
                }
            }
            .onChange(of: service.categories, perform: { categories in
                if !categories.contains(where: { $0.id == selectedCategoryID }) {
                    selectedCategoryID = categories.first?.id
                }
                service.preloadCategoryImages()
                service.preloadPatchImages()
            })
            .onChange(of: service.patches, perform: { _ in
                service.preloadPatchImages()
            })
        }
        .glassToast(toast: $activeToast)
        .sheet(item: $shareBackup) { request in RecoveryActivityView(url: request.url) }
        .fileImporter(isPresented: $showingRecoveryImport, allowedContentTypes: [.data]) { result in
            do { importURL = try result.get(); exportTarget = nil; backupPassword = ""; backupPrompt = true }
            catch { activeToast = ToastInfo(title: "Chưa chọn bản sao lưu", message: error.localizedDescription, isSuccess: false) }
        }
        .alert(importURL == nil ? "Mật khẩu bản sao lưu" : "Mở bản sao lưu", isPresented: $backupPrompt) {
            SecureField("Ít nhất 10 ký tự", text: $backupPassword)
            Button("Tiếp tục") { processRecoveryArchive() }
            Button("Hủy", role: .cancel) { importURL = nil; exportTarget = nil; backupPassword = "" }
        } message: {
            Text("Lưu file và nhớ mật khẩu ở ngoài Astra. Sau khi xóa ứng dụng, chỉ bản sao lưu đã xuất mới có thể lấy lại dữ liệu trước khi bật.")
        }
        .confirmationDialog("File game đã thay đổi", isPresented: $showingChangedRecovery) {
            Button("Khôi phục bằng bản sao lưu cũ", role: .destructive) {
                if let item = changedRecoveryTarget { restoreRecovery(item, allowChangedTargets: true) }
            }
            Button("Giữ file hiện tại", role: .cancel) { changedRecoveryTarget = nil }
        } message: {
            Text("Game hoặc công cụ khác có thể đã cập nhật file. Bản sao lưu cũ có thể không phù hợp với phiên bản game hiện tại.")
        }
        .overlay {
            if showCategoryPicker {
                ZStack {
                    Color.black.opacity(0.72)
                        .ignoresSafeArea()
                        .onTapGesture {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                                showCategoryPicker = false
                            }
                        }

                    customCategoryPicker
                        .transition(.scale(scale: 0.95).combined(with: .opacity))
                }
                .zIndex(100)
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Category Panel

    private var recoveryPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Khôi phục & sao lưu").font(.headline)
            Text("Tắt và khôi phục các chức năng trước khi xóa Astra. Sao lưu trong ứng dụng sẽ mất khi gỡ cài đặt; hãy xuất bản sao lưu cần giữ ra Tệp.")
                .font(.caption).foregroundColor(AppTheme.gamingTextSecondary)
            ForEach(service.recoveryItems) { item in
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.name).font(.subheadline)
                    HStack {
                        Button("Khôi phục file") { restoreRecovery(item) }
                        Spacer()
                        Button("Xuất sao lưu") {
                            exportTarget = item; importURL = nil; backupPassword = ""; backupPrompt = true
                        }
                    }.font(.caption)
                }.padding(.vertical, 5)
            }
            Button("Nhập bản sao lưu đã xuất") { showingRecoveryImport = true }
                .font(.subheadline)
        }
        .disabled(recoveryBusy || service.patchOperation != nil)
        .padding(16)
        .foregroundColor(AppTheme.gamingText)
        .background(RoundedRectangle(cornerRadius: 18).fill(AppTheme.gamingSurface.opacity(0.65)))
    }

    private func restoreRecovery(_ item: CatalogRecoveryItem, allowChangedTargets: Bool = false) {
        guard !recoveryBusy else { return }
        recoveryBusy = true
        Task { @MainActor in
            defer { recoveryBusy = false }
            do {
                try await service.restoreRecoveryItem(item, auth: authManager, allowChangedTargets: allowChangedTargets)
                activeToast = ToastInfo(title: "Đã khôi phục", message: "Đã kiểm tra dữ liệu sau khi khôi phục bản sao lưu.", isSuccess: true)
            } catch PatchPackageError.restoreTargetsChanged {
                changedRecoveryTarget = item; showingChangedRecovery = true
            } catch {
                activeToast = ToastInfo(title: "Chưa thể khôi phục", message: error.localizedDescription, isSuccess: false)
            }
        }
    }

    private func processRecoveryArchive() {
        let password = backupPassword
        let selectedImport = importURL
        let selectedExport = exportTarget
        backupPassword = ""; importURL = nil; exportTarget = nil
        guard password.utf8.count >= 10 else {
            activeToast = ToastInfo(title: "Mật khẩu chưa đủ dài", message: "Dùng mật khẩu ít nhất 10 ký tự để bảo vệ bản sao lưu.", isSuccess: false)
            return
        }
        recoveryBusy = true
        Task { @MainActor in
            defer { recoveryBusy = false }
            do {
                if let selectedImport {
                    try await service.importRecovery(from: selectedImport, password: password)
                    activeToast = ToastInfo(title: "Đã nhập bản sao lưu", message: "Chọn Khôi phục file để kiểm tra và áp dụng lại dữ liệu gốc.", isSuccess: true)
                } else if let selectedExport {
                    let url = try await service.exportRecoveryItem(selectedExport, password: password)
                    shareBackup = RecoveryShareRequest(url: url)
                }
            } catch {
                activeToast = ToastInfo(title: "Không mở được bản sao lưu", message: "Kiểm tra mật khẩu, dung lượng và bảo đảm chưa có lịch sử khôi phục cùng mục trên máy. \(error.localizedDescription)", isSuccess: false)
            }
        }
    }

    private var categoryPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "gamecontroller.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(AppTheme.gamingBlueBright)
                    .shadow(color: AppTheme.gamingBlueBright.opacity(0.4), radius: 4)
                Text("Danh mục")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundColor(AppTheme.gamingText)
                Spacer()
            }

            if service.categories.isEmpty {
                HStack {
                    Spacer()
                    VStack(spacing: 8) {
                        if protectedDownloads.accessNotice == nil {
                            ProgressView()
                                .tint(AppTheme.gamingBlueBright)
                        }
                        Text(protectedDownloads.accessNotice ?? "Đang chuẩn bị...")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(AppTheme.gamingText.opacity(protectedDownloads.accessNotice == nil ? 0.3 : 0.8))
                            .multilineTextAlignment(.center)
                    }
                    .padding(.vertical, 16)
                    Spacer()
                }
            } else {
                categorySelect
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(AppTheme.gamingSurface.opacity(0.65))
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.ultraThinMaterial))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(AppTheme.gamingBorderGradient, lineWidth: 1.2)
                )
                .shadow(color: AppTheme.gamingBlueBright.opacity(0.12), radius: 20, y: 8)
        )
    }

    private var categorySelect: some View {
        Button {
            Haptics.soft()
            withAnimation(AppTheme.gamingTabSpring) {
                showCategoryPicker = true
            }
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [AppTheme.gamingBlueBright.opacity(0.2), AppTheme.gamingViolet.opacity(0.2)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )

                    if let cat = selectedCategory, let uiImage = service.categoryImage(for: cat.id) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 36, height: 36)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    } else if let imageURL = selectedCategory?.imageUrl, !imageURL.isEmpty, let url = URL(string: imageURL) {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image.resizable().aspectRatio(contentMode: .fill)
                            default:
                                Image(systemName: selectedCategory?.icon.isEmpty == false ? selectedCategory!.icon : "gamecontroller.fill")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundColor(AppTheme.gamingBlueBright)
                            }
                        }
                        .frame(width: 36, height: 36)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    } else {
                        Image(systemName: selectedCategory?.icon.isEmpty == false ? selectedCategory!.icon : "square.grid.2x2.fill")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(AppTheme.gamingBlueBright)
                    }
                }
                .frame(width: 36, height: 36)

                VStack(alignment: .leading, spacing: 2) {
                    Text(selectedCategory.map { userFacingFeatureText($0.name, fallback: "Danh mục") } ?? "Chọn danh mục")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundColor(selectedCategory != nil ? AppTheme.gamingText : AppTheme.gamingText.opacity(0.4))

                    if selectedCategory != nil {
                        Text("\(filteredPatches.count) chức năng")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(AppTheme.gamingBlueBright.opacity(0.7))
                    }
                }

                Spacer()

                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(AppTheme.gamingBlueBright.opacity(0.7))
                    .rotationEffect(.degrees(showCategoryPicker ? 180 : 0))
                    .animation(.spring(response: 0.3), value: showCategoryPicker)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(AppTheme.gamingBackgroundRaised.opacity(0.6))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(
                                LinearGradient(
                                    colors: [AppTheme.gamingBlueBright.opacity(0.35), AppTheme.gamingViolet.opacity(0.2)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1
                            )
                    )
            )
            .shadow(color: AppTheme.gamingBlueBright.opacity(0.08), radius: 8, y: 2)
        }
        .buttonStyle(GamingPressButtonStyle(scale: 0.98))
    }

    private var selectedCategory: PatchCategory? {
        guard let id = selectedCategoryID else { return nil }
        return service.categories.first { $0.id == id }
    }

    private var customCategoryPicker: some View {
        VStack(spacing: 0) {
            Text("Chọn danh mục")
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundColor(AppTheme.gamingText)
                .padding(.vertical, 18)

            Divider().background(Color.white.opacity(0.1))

            ScrollView {
                VStack(spacing: 12) {
                    ForEach(service.categories) { cat in
                        Button {
                            Haptics.selection()
                            withAnimation(AppTheme.gamingTabSpring) {
                                selectedCategoryID = cat.id
                                showCategoryPicker = false
                            }
                        } label: {
                            HStack(spacing: 14) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: [AppTheme.gamingBlueBright.opacity(0.2), AppTheme.gamingViolet.opacity(0.2)],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )

                                    if let uiImage = service.categoryImage(for: cat.id) {
                                        Image(uiImage: uiImage)
                                            .resizable()
                                            .aspectRatio(contentMode: .fill)
                                            .frame(width: 42, height: 42)
                                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    } else if !cat.imageUrl.isEmpty, let url = URL(string: cat.imageUrl) {
                                        AsyncImage(url: url) { phase in
                                            switch phase {
                                            case .success(let image):
                                                image.resizable().aspectRatio(contentMode: .fill)
                                            default:
                                                Image(systemName: cat.icon.isEmpty ? "gamecontroller.fill" : cat.icon)
                                                    .foregroundColor(AppTheme.gamingBlueBright)
                                            }
                                        }
                                        .frame(width: 42, height: 42)
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    } else {
                                        Image(systemName: cat.icon.isEmpty ? "gamecontroller.fill" : cat.icon)
                                            .font(.system(size: 20, weight: .medium))
                                            .foregroundColor(AppTheme.gamingBlueBright)
                                    }
                                }
                                .frame(width: 42, height: 42)

                                Text(userFacingFeatureText(cat.name, fallback: "Danh mục"))
                                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                                    .foregroundColor(AppTheme.gamingText)

                                Spacer()

                                ZStack {
                                    Circle()
                                        .stroke(selectedCategoryID == cat.id ? AppTheme.gamingBlueBright : Color.white.opacity(0.2), lineWidth: 2)
                                        .frame(width: 22, height: 22)

                                    if selectedCategoryID == cat.id {
                                        Circle()
                                            .fill(AppTheme.gamingBlueBright)
                                            .frame(width: 12, height: 12)
                                            .shadow(color: AppTheme.gamingBlueBright.opacity(0.8), radius: 6)
                                    }
                                }
                            }
                            .padding(12)
                            .background(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(
                                        selectedCategoryID == cat.id
                                            ? LinearGradient(colors: [AppTheme.gamingBlueBright.opacity(0.18), AppTheme.gamingViolet.opacity(0.18)], startPoint: .topLeading, endPoint: .bottomTrailing)
                                            : LinearGradient(colors: [Color.white.opacity(0.03), Color.white.opacity(0.03)], startPoint: .topLeading, endPoint: .bottomTrailing)
                                    )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(
                                        selectedCategoryID == cat.id
                                            ? AppTheme.gamingBorderGradient
                                            : LinearGradient(colors: [Color.white.opacity(0.06), Color.white.opacity(0.02)], startPoint: .topLeading, endPoint: .bottomTrailing),
                                        lineWidth: 1
                                    )
                            )
                        }
                        .buttonStyle(GamingPressButtonStyle(scale: 0.98))
                    }
                }
                .padding(16)
            }
            .frame(maxHeight: 350)

            Divider().background(Color.white.opacity(0.1))

            Button {
                Haptics.soft()
                withAnimation(AppTheme.gamingTabSpring) {
                    showCategoryPicker = false
                }
            } label: {
                Text("Hủy")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(AppTheme.gamingText.opacity(0.6))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(AppTheme.gamingSurface.opacity(0.92))
                .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(.ultraThinMaterial))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(AppTheme.gamingBorderGradient, lineWidth: 1.5)
        )
        .shadow(color: AppTheme.gamingBlueBright.opacity(0.25), radius: 35, x: 0, y: 15)
        .padding(.horizontal, 24)
    }

    // MARK: - Patch Panel

    private var patchPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(AppTheme.gamingBlueBright)
                    .shadow(color: AppTheme.gamingBlueBright.opacity(0.4), radius: 4)
                Text("Chức năng")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundColor(AppTheme.gamingText)
                Spacer()
                Text("\(filteredPatches.count)")
                    .font(.system(size: 12, weight: .heavy, design: .monospaced))
                    .foregroundColor(AppTheme.gamingBlueBright)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [AppTheme.gamingBlueBright.opacity(0.2), AppTheme.gamingViolet.opacity(0.2)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .overlay(
                                Capsule().stroke(AppTheme.gamingBlueBright.opacity(0.4), lineWidth: 1)
                            )
                    )
            }

            if service.isLoading && service.patches.isEmpty {
                HStack {
                    Spacer()
                    VStack(spacing: 12) {
                        ProgressView()
                            .tint(AppTheme.gamingBlueBright)
                        Text("Đang chuẩn bị chức năng...")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(AppTheme.gamingText.opacity(0.3))
                    }
                    .padding(.vertical, 40)
                    Spacer()
                }
            } else if filteredPatches.isEmpty {
                emptyState
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(filteredPatches, id: \.downloadIdentity) { patch in
                        PatchCardView(patch: patch, service: service, auth: authManager, activeToast: $activeToast)
                    }
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(AppTheme.gamingSurface.opacity(0.65))
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.ultraThinMaterial))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(AppTheme.gamingBorderGradient, lineWidth: 1.2)
                )
                .shadow(color: AppTheme.gamingBlueBright.opacity(0.12), radius: 20, y: 8)
        )
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "wand.and.stars")
                .font(.system(size: 36, weight: .medium))
                .foregroundColor(AppTheme.gamingBlueBright.opacity(0.3))
            Text(service.catalogError == nil ? "Chưa có chức năng nào" : "Không thể tải danh sách chức năng")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(AppTheme.gamingText.opacity(0.5))
            Text(service.catalogError ?? "Đang chuẩn bị chức năng...")
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(AppTheme.gamingText.opacity(0.25))
                .multilineTextAlignment(.center)
            if service.catalogError != nil {
                Button("Thử tải lại") {
                    Task { await service.syncFromServer(auth: authManager) }
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(AppTheme.gamingBlueBright)
                .disabled(service.isLoading)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    private var filteredPatches: [PatchItem] {
        if let catID = selectedCategoryID {
            return service.patches.filter { $0.categoryId == catID }
        }
        return service.patches
    }
}

// MARK: - Patch Card View

struct PatchCardView: View {
    let patch: PatchItem
    @ObservedObject var service: FeaturePatchService
    @ObservedObject var auth: AuthManager
    private var applicationState: PatchApplicationState { service.patchApplicationState(patch) }
    private var isApplied: Bool { service.isPatchToggleOn(patch) }
    private var isRecoveryPending: Bool { service.isPatchDisabledPendingRestore(patch) }
    @State private var isSubmitting = false
    @State private var operationTask: Task<Void, Never>?
    private var operationProgress: FeaturePatchOperationProgress? {
        guard service.patchOperation?.identity == patch.downloadIdentity else { return nil }
        return service.patchOperation
    }
    private var isWorking: Bool { isSubmitting || operationProgress != nil }
    @Binding var activeToast: ToastInfo?
    @State private var glowPulse = false
    @State private var showRestoreConfirmation = false

    var body: some View {
        HStack(spacing: 14) {
            patchImage

            VStack(alignment: .leading, spacing: 4) {
                Text(userFacingFeatureText(patch.name, fallback: "Chức năng"))
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundColor(AppTheme.gamingText)
                    .lineLimit(1)

                HStack(spacing: 5) {
                    Circle()
                        .fill(isApplied ? AppTheme.statusSuccess : AppTheme.gamingTextSecondary)
                        .frame(width: 6, height: 6)
                    Text(isRecoveryPending ? "Đã tắt · File chưa khôi phục" : (applicationState == .recoveryRequired ? "Cần khôi phục" : (isApplied ? "Chức năng đang bật" : "Sẵn sàng")))
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                }
                .foregroundColor(isApplied ? AppTheme.statusSuccess : AppTheme.gamingTextSecondary)
                if let progress = operationProgress {
                    Text(progress.message)
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundColor(AppTheme.gamingBlueBright)
                        .fixedSize(horizontal: false, vertical: true)
                    if progress.canCancel || progress.cancellationPending {
                        Button(progress.cancellationPending ? "Đang dừng…" : "Hủy thao tác") {
                            service.cancelPatchOperation(identity: patch.downloadIdentity)
                        }
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundColor(AppTheme.gamingTextSecondary)
                        .disabled(progress.cancellationPending)
                    }
                }
                if isRecoveryPending {
                    Button("Thử khôi phục file") { togglePatch(restoreOnly: true) }
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundColor(AppTheme.gamingBlueBright)
                        .disabled(isWorking || service.patchOperation != nil)
                }
            }

            Spacer()

            toggleButton
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isApplied ? AppTheme.gamingSurface.opacity(0.7) : AppTheme.gamingBackgroundRaised.opacity(0.4))

                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(
                        isApplied
                            ? AppTheme.gamingBorderGradient
                            : LinearGradient(
                                colors: [Color.white.opacity(0.08), Color.white.opacity(0.02)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                              ),
                        lineWidth: isApplied ? 1.5 : 0.5
                    )

                if isApplied {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [AppTheme.gamingBlueBright.opacity(glowPulse ? 0.08 : 0.02), AppTheme.gamingViolet.opacity(glowPulse ? 0.06 : 0.01)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .animation(.easeInOut(duration: 2).repeatForever(autoreverses: true), value: glowPulse)
                }
            }
            .shadow(color: isApplied ? AppTheme.gamingBlueBright.opacity(0.25) : .clear, radius: 16, y: 4)
        )
        .onAppear {
            if isApplied { startGlow() }
        }
        .onChange(of: isApplied) { applied in
            if applied { startGlow() } else { glowPulse = false }
        }
        .onChange(of: operationProgress?.message) { message in
            guard let message, isWorking else { return }
            activeToast = ToastInfo(title: "Đang xử lý chức năng", message: message, isSuccess: true)
        }
        .confirmationDialog("Khôi phục bằng bản sao lưu trước lần bật?", isPresented: $showRestoreConfirmation) {
            Button("Khôi phục bản sao lưu cũ", role: .destructive) {
                togglePatch(restoreOnly: true, allowChangedTargets: true)
            }
            Button("Giữ file hiện tại", role: .cancel) {}
        } message: {
            Text("Nếu game đã cập nhật hoặc file đã bị công cụ khác thay đổi, bản sao lưu cũ có thể không phù hợp. Dữ liệu hiện tại chỉ bị thay khi bạn xác nhận.")
        }
    }

    private func startGlow() {
        glowPulse = true
    }

    // MARK: - Patch Image

    @ViewBuilder
    private var patchImage: some View {
        if let uiImage = service.cachedImage(for: patch) ?? service.categoryImage(for: patch.categoryId) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(isApplied ? AppTheme.gamingBorderGradient : LinearGradient(colors: [Color.white.opacity(0.1), Color.clear], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                )
                .shadow(color: isApplied ? AppTheme.gamingBlueBright.opacity(0.35) : .clear, radius: 8)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [AppTheme.gamingBlueBright.opacity(0.15), AppTheme.gamingViolet.opacity(0.1)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: "puzzlepiece.fill")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundColor(AppTheme.gamingBlueBright.opacity(0.7))
            }
            .frame(width: 52, height: 52)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(AppTheme.gamingBlueBright.opacity(0.25), lineWidth: 0.5)
            )
        }
    }

    // MARK: - Toggle

    @ViewBuilder
    private var toggleButton: some View {
        if isWorking {
            ZStack {
                Capsule()
                    .fill(AppTheme.gamingBlueBright.opacity(0.15))
                    .frame(width: 56, height: 30)
                    .overlay(
                        Capsule()
                            .stroke(AppTheme.gamingBlueBright.opacity(0.4), lineWidth: 1)
                    )
                ProgressView()
                    .tint(AppTheme.gamingBlueBright)
                    .scaleEffect(0.8)
            }
        } else {
            Button(action: { togglePatch() }) {
                ZStack {
                    Capsule()
                        .fill(
                            isApplied
                                ? LinearGradient(colors: [AppTheme.gamingBlueBright.opacity(0.25), AppTheme.gamingViolet.opacity(0.25)], startPoint: .leading, endPoint: .trailing)
                                : LinearGradient(colors: [Color.white.opacity(0.06), Color.white.opacity(0.04)], startPoint: .leading, endPoint: .trailing)
                        )
                        .frame(width: 56, height: 30)
                        .overlay(
                            Capsule()
                                .stroke(
                                    isApplied ? AppTheme.gamingBorderGradient : LinearGradient(colors: [Color.white.opacity(0.1), Color.white.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing),
                                    lineWidth: 1
                                )
                        )

                    Circle()
                        .fill(isApplied ? AppTheme.gamingAccentGradient : LinearGradient(colors: [Color.white, Color(white: 0.9)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 24, height: 24)
                        .offset(x: isApplied ? 13 : -13)
                        .shadow(color: isApplied ? AppTheme.gamingBlueBright.opacity(0.6) : .clear, radius: 6)

                    if isApplied {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .black))
                            .foregroundColor(.white)
                            .offset(x: 13)
                    }
                }
                .animation(.spring(response: 0.35, dampingFraction: 0.65), value: isApplied)
            }
            .buttonStyle(GamingPressButtonStyle(scale: 0.95))
            .disabled(service.patchOperation != nil)
        }
    }

    // MARK: - Actions

    private func togglePatch(restoreOnly: Bool = false, allowChangedTargets: Bool = false) {
        guard !isWorking, service.patchOperation == nil else { return }
        if restoreOnly && !allowChangedTargets { showRestoreConfirmation = true; return }
        Haptics.medium()
        isSubmitting = true
        let targetIsApplied = isApplied || restoreOnly
        activeToast = ToastInfo(
            title: targetIsApplied ? "Chức năng đang tắt" : "Chức năng đang bật",
            message: "Đang chuẩn bị thao tác…", isSuccess: true)

        // The service dispatches native and filesystem work to its existing
        // workers. Keep this UI task observable and await actual completion.
        operationTask = Task { @MainActor in
            defer { isSubmitting = false; operationTask = nil }
            do {
                if targetIsApplied {
                    let outcome = try await service.disablePatch(patch, auth: auth,
                        allowChangedTargets: allowChangedTargets)
                    if outcome == .restored { Haptics.success() } else { Haptics.medium() }
                    activeToast = ToastInfo(
                        title: outcome == .restored ? "Tắt chức năng thành công" : "Đã tắt · File chưa khôi phục",
                        message: outcome == .restored
                            ? "Đã khôi phục dữ liệu đã sao lưu trước lần áp dụng này."
                            : "Công tắc đã tắt trong Astra. File game chưa được khôi phục nên có thể vẫn còn tác dụng. Bản sao lưu được giữ lại; hãy chọn Thử khôi phục file để thử lại.",
                        isSuccess: outcome == .restored)
                } else {
                    try await service.applyPatch(patch, auth: auth)
                    Haptics.success()
                    activeToast = ToastInfo(title: "Bật chức năng thành công", message: "Chức năng đang bật.", isSuccess: true)
                }
            } catch {
                let underlying = (error as? PatchOperationError)?.underlying ?? error
                let wasCancelled = underlying is CancellationError || (underlying as? URLError)?.code == .cancelled
                if wasCancelled { Haptics.soft() } else { Haptics.error() }
                let errorTitle = wasCancelled ? "Đã dừng thao tác" : (targetIsApplied ? "Không thể tắt chức năng" : "Không thể bật chức năng")
                let shortMsg = (error as? LocalizedError)?.errorDescription
                    ?? "Không thể hoàn tất thao tác (mã \((error as NSError).code))."

                var fullLog = """
                Astra Error · \(targetIsApplied ? "Tắt chức năng thất bại" : "Bật chức năng thất bại")
                Chức năng: \(patch.name)
                Target: \(patch.artifactVariant ?? "default")
                ID: \(patch.id)
                Lỗi: \((error as NSError).domain) (\((error as NSError).code))
                Mô tả: \(shortMsg)
                Chi tiết: \(error.localizedDescription)
                Underlying: \(underlying)
                iOS: \(AppInfo.osVersion) (\(AppInfo.osBuild))
                Thời gian: \(ISO8601DateFormatter().string(from: Date()))
                """
                if !ContainerScanProgress.shared.snapshot.logs.isEmpty {
                    fullLog += "\n\n--- Container Diagnostics ---\n" + ContainerScanProgress.shared.shareText
                }

                activeToast = ToastInfo(
                    title: errorTitle,
                    message: shortMsg,
                    isSuccess: false,
                    copyText: wasCancelled ? nil : fullLog)

                if !wasCancelled {
                    ClientErrorReporter.shared.report(
                        key: auth.licenseKey,
                        action: targetIsApplied ? "Tắt chức năng" : "Bật chức năng",
                        message: "\(patch.name): \(shortMsg)",
                        fullLog: fullLog
                    )
                }
            }
        }
    }

}

private struct RecoveryShareRequest: Identifiable {
    let id = UUID()
    let url: URL
}

private struct RecoveryActivityView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in try? FileManager.default.removeItem(at: url) }
        return controller
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
