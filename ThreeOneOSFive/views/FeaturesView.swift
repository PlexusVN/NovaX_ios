import SwiftUI

private let featureFileNamePattern = try! NSRegularExpression(
    pattern: #"(?i)\.(?:3105|bin|dat|bytes|plist|json|zip|ipa|dylib|txt|xml|db|sqlite|pak|obb|assetbundle)\b"#)
private let featureTechnicalWordsPattern = try! NSRegularExpression(
    pattern: #"(?i)(?:\b3105\b|\bpatch\b|\bfile\b|\btệp\b)"#)

private func userFacingFeatureText(_ raw: String, fallback: String) -> String {
    // Catalog labels are presentation data. Technical paths/URLs and names of
    // internal storage formats never belong in the customer interface.
    guard !raw.contains("/"), !raw.contains("\\"), !raw.contains("://") else { return fallback }
    let range = NSRange(raw.startIndex..<raw.endIndex, in: raw)
    guard featureFileNamePattern.firstMatch(in: raw, range: range) == nil else { return fallback }
    let cleaned = featureTechnicalWordsPattern.stringByReplacingMatches(in: raw, range: range, withTemplate: "")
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

    var body: some View {
        NavigationStack {
            ZStack {
                GamingBackdrop()

                ScrollView {
                    LazyVStack(spacing: 20) {
                        categoryPanel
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
                withAnimation(.easeOut(duration: 0.42)) {
                    contentVisible = true
                }
            }
            .onChange(of: service.categories, perform: { categories in
                if !categories.contains(where: { $0.id == selectedCategoryID }) {
                    selectedCategoryID = categories.first?.id
                }
            })
            .task(id: service.applicationRevision) { await service.refreshDisplayStates() }
        }
        .glassToast(toast: $activeToast)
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
                        Text(protectedDownloads.accessNotice == nil ? "Đang chuẩn bị..." : "Chưa thể tải danh mục. Hãy thử lại sau.")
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
                LazyVStack(spacing: 12) {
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
            Text(service.catalogError == nil ? "Đang chuẩn bị chức năng..." : "Hãy kiểm tra kết nối rồi thử tải lại.")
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
    private var applicationState: PatchApplicationState { service.displayApplicationState(patch) }
    private var isApplied: Bool { service.isDisplayToggleOn(patch) }
    private var isRecoveryPending: Bool { service.isDisplayPendingRestore(patch) }
    private var isStateReady: Bool { service.isDisplayStateReady(patch) }
    @State private var isSubmitting = false
    @State private var operationTask: Task<Void, Never>?
    private var operationProgress: FeaturePatchOperationProgress? {
        guard service.patchOperation?.identity == patch.downloadIdentity else { return nil }
        return service.patchOperation
    }
    private var isWorking: Bool { isSubmitting || operationProgress != nil }
    @Binding var activeToast: ToastInfo?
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
                    Text(!isStateReady ? "Đang kiểm tra..." : (isRecoveryPending ? "Đã tắt · Cần kiểm tra" : (applicationState == .recoveryRequired ? "Cần kiểm tra" : (isApplied ? "Chức năng đang bật" : "Sẵn sàng"))))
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
                    Button("Thử hoàn tất") { togglePatch(restoreOnly: true) }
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
                                colors: [AppTheme.gamingBlueBright.opacity(0.05), AppTheme.gamingViolet.opacity(0.03)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
            }
            .shadow(color: isApplied ? AppTheme.gamingBlueBright.opacity(0.25) : .clear, radius: 16, y: 4)
        )
        .onChange(of: operationProgress?.message) { message in
            guard let message, isWorking else { return }
            activeToast = ToastInfo(title: "Đang xử lý chức năng", message: message, isSuccess: true)
        }
        .confirmationDialog("Hoàn tất tắt chức năng?", isPresented: $showRestoreConfirmation) {
            Button("Tiếp tục tắt", role: .destructive) {
                togglePatch(restoreOnly: true, allowChangedTargets: true)
            }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text("Ứng dụng đích có thể đã cập nhật. Tiếp tục có thể khiến ứng dụng đó cần kiểm tra lại trước khi sử dụng.")
        }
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
            .disabled(service.patchOperation != nil || !isStateReady)
        }
    }

    // MARK: - Actions

    private func togglePatch(restoreOnly: Bool = false, allowChangedTargets: Bool = false) {
        guard !isWorking, isStateReady, service.patchOperation == nil else { return }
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
                        title: outcome == .restored ? "Tắt chức năng thành công" : "Đã tắt · Cần kiểm tra",
                        message: outcome == .restored
                            ? "Chức năng đã tắt."
                            : "Công tắc đã tắt nhưng thao tác chưa hoàn tất nên chức năng có thể vẫn còn tác dụng. Chọn Thử hoàn tất để thử lại.",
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
                let diagnosticMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                let supportCode = (error as? PatchOperationError)?.stage.rawValue
                let shortMsg = wasCancelled ? "Thao tác đã dừng."
                    : "Chưa thể hoàn tất thao tác. Hãy giữ Astra hoạt động rồi thử lại."
                        + (supportCode.map { " Mã hỗ trợ: \($0)." } ?? "")

                var fullLog = """
                Astra Error · \(targetIsApplied ? "Tắt chức năng thất bại" : "Bật chức năng thất bại")
                Chức năng: \(patch.name)
                Target: \(patch.artifactVariant ?? "default")
                ID: \(patch.id)
                Lỗi: \((error as NSError).domain) (\((error as NSError).code))
                Mô tả: \(diagnosticMessage)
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
                    isSuccess: false)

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

