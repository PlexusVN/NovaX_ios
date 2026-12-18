//
//  SplashLoginView.swift
//  ThreeOneOSFive
//
//  GỘP Splash + Login thành 1 màn hình duy nhất (liền mạch, không có 2 màn hình tách biệt).
//  Logo morph từ vị trí chính giữa màn hình (112x112) sang vị trí đầu màn hình đăng nhập (92x92)
//  thông qua matchedGeometryEffect, hiển thị liên tục, sắc nét và cố định vĩnh viễn trên đỉnh form đăng nhập.
//

import SwiftUI
import UIKit

private struct LoginLogoFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

private struct SplashCenterKey: PreferenceKey {
    static var defaultValue: CGPoint = .zero
    static func reduce(value: inout CGPoint, nextValue: () -> CGPoint) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

struct SplashLoginView: View {
    @ObservedObject var auth: AuthManager
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var updateManager: UpdateManager

    enum Phase: Equatable {
        case loading          // Splash: Logo 112 ở giữa + progress bar chạy mượt mà bên dưới
        case transitioning    // Logo morph trong khi splash và login cùng tồn tại
        case ready            // Login: Logo morph 92 cố định ở trên đầu + form hiển thị đầy đủ
    }

    @State private var phase: Phase
    @State private var loadProgress: CGFloat = 0.05
    @State private var statusText: String = "Đang khởi tạo"
    @State private var pulseOpacity: Double = 0.35
    @State private var sheenOffset: CGFloat = -160
    @State private var orbitRotationCW: Double = 0
    @State private var orbitRotationCCW: Double = 360

    // Gradual entrance cho màn hình splash
    @State private var splashLogoOpacity: Double = 0.0
    @State private var splashLogoScale: CGFloat = 0.90
    @State private var splashIdentityOpacity: Double = 0.0
    @State private var splashBottomOpacity: Double = 0.0
    @State private var splashLayerOpacity: Double = 1.0

    // Reveal animation cho form đăng nhập
    @State private var formOpacity: Double = 0.0
    @State private var formOffset: CGFloat = 18

    // Smooth GPU logo morph (98 -> 68) without ScrollView insertion lag
    @State private var splashLogoCenter: CGPoint = .zero
    @State private var loginLogoRect: CGRect = .zero
    @State private var morphStarted: Bool = false

    @State private var showKey: Bool = false
    @State private var showCommunityAlert: Bool = false
    private static var hasCompletedInitialSplash = false

    init(auth: AuthManager) {
        self.auth = auth
        if Self.hasCompletedInitialSplash {
            _phase = State(initialValue: .ready)
            _formOpacity = State(initialValue: 1.0)
            _formOffset = State(initialValue: 0.0)
        } else {
            _phase = State(initialValue: .loading)
        }
    }

    var body: some View {
        ZStack {
            GamingBackdrop()

            // Always mounted so ScrollView layout never hitches during transition
            loginView
                .opacity(phase == .loading ? 0 : 1)
                .allowsHitTesting(phase == .ready)
                .zIndex(1)

            if phase != .ready {
                splashView
                    .opacity(splashLayerOpacity)
                    .allowsHitTesting(false)
                    .zIndex(2)

                // Single persistent GPU-scaled logo that smoothly shrinks 98 -> 68 while moving up
                let activePos = morphStarted && loginLogoRect != .zero
                    ? CGPoint(x: loginLogoRect.midX, y: loginLogoRect.midY)
                    : splashLogoCenter
                let activeScale = morphStarted ? (68.0 / 98.0) : splashLogoScale

                if splashLogoCenter != .zero {
                    appLogoView(size: 98, cornerRadius: 26)
                        .overlay(
                            RoundedRectangle(cornerRadius: 26, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            Color.white.opacity(0.0),
                                            Color.white.opacity(0.50),
                                            Color.white.opacity(0.0)
                                        ],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .offset(x: sheenOffset)
                                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                                .allowsHitTesting(false)
                        )
                        .scaleEffect(activeScale)
                        .opacity(splashLogoOpacity)
                        .position(activePos)
                        .allowsHitTesting(false)
                        .zIndex(3)
                }
            }
        }
        .coordinateSpace(name: "SPLASH_ROOT")
        .onPreferenceChange(SplashCenterKey.self) { pt in
            if pt != .zero { splashLogoCenter = pt }
        }
        .onPreferenceChange(LoginLogoFrameKey.self) { rect in
            if rect != .zero { loginLogoRect = rect }
        }
        .overlay {
            if showCommunityAlert {
                communityAlert
                    .transition(.scale(scale: 0.96).combined(with: .opacity))
                    .zIndex(100)
            }
        }
        .onAppear {
            startLoadingSequence()
        }
        .animation(.easeInOut(duration: 0.22), value: authErrorMessage)
    }

    // MARK: - Splash View (giao diện loading khởi động)

    private var splashView: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 22) {
                // Orbital Core Ignition Emblem (2 vòng quỹ đạo quay ngược chiều + Logo 98x98)
                ZStack {
                    Circle()
                        .trim(from: 0.05, to: 0.85)
                        .stroke(
                            AngularGradient(
                                colors: [AppTheme.gamingBlueBright, AppTheme.gamingBlue, AppTheme.gamingPink, Color.clear],
                                center: .center
                            ),
                            style: StrokeStyle(lineWidth: 1.6, lineCap: .round)
                        )
                        .frame(width: 152, height: 152)
                        .rotationEffect(.degrees(orbitRotationCW))
                        .opacity(splashIdentityOpacity)

                    Circle()
                        .stroke(
                            AppTheme.gamingViolet.opacity(0.55),
                            style: StrokeStyle(lineWidth: 1, dash: [5, 5])
                        )
                        .frame(width: 128, height: 128)
                        .rotationEffect(.degrees(orbitRotationCCW))
                        .opacity(splashIdentityOpacity)

                    Color.clear
                        .frame(width: 98, height: 98)
                        .background(
                            GeometryReader { geo in
                                let f = geo.frame(in: .named("SPLASH_ROOT"))
                                Color.clear.preference(key: SplashCenterKey.self, value: CGPoint(x: f.midX, y: f.midY))
                            }
                        )
                }
                .onAppear {
                    withAnimation(.linear(duration: 6.5).repeatForever(autoreverses: false)) {
                        orbitRotationCW = 360
                    }
                    withAnimation(.linear(duration: 9.0).repeatForever(autoreverses: false)) {
                        orbitRotationCCW = 0
                    }
                }

                VStack(spacing: 10) {
                    Text("NovaX")
                        .font(.system(size: 38, weight: .heavy, design: .rounded))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [
                                    Color(hex: 0xF4F8FF),
                                    AppTheme.gamingBlueBright,
                                    Color(hex: 0x8B5CF6),
                                    AppTheme.gamingPink
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .kerning(-0.5)
                        .shadow(color: AppTheme.gamingBlue.opacity(0.35), radius: 12, x: 0, y: 0)

                    HStack(spacing: 6) {
                        Circle()
                            .fill(AppTheme.gamingBlueBright)
                            .frame(width: 6, height: 6)
                        Text("KHAI PHÁ HỆ THỐNG")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color(hex: 0xBAE6FD))
                            .tracking(2.0)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Color(hex: 0x0B1628).opacity(0.82))
                    .overlay(Capsule().stroke(AppTheme.gamingBlueBright.opacity(0.32), lineWidth: 1))
                    .clipShape(Capsule())
                }
                .opacity(splashIdentityOpacity)
            }

            Spacer()

            // Glass Boot Capsule
            VStack(spacing: 10) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.12))
                            .frame(height: 4)

                        Capsule()
                            .fill(AppTheme.gamingAccentGradient)
                            .frame(width: max(0, min(geo.size.width * loadProgress, geo.size.width)), height: 4)
                            .shadow(color: AppTheme.gamingBlueBright.opacity(0.65), radius: 6)
                    }
                }
                .frame(height: 4)

                HStack(spacing: 8) {
                    Circle()
                        .fill(AppTheme.gamingBlueBright)
                        .frame(width: 6, height: 6)
                        .opacity(pulseOpacity)

                    Text(statusText)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(hex: 0xCBD5E1))
                        .frame(height: 18)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(width: 264)
            .background(Color(hex: 0x0B1628).opacity(0.76))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(AppTheme.gamingBlueBright.opacity(0.24), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(.bottom, 54)
            .opacity(splashBottomOpacity)
        }
    }

    // MARK: - Login View (giao diện đăng nhập sau khi load xong)

    private var loginView: some View {
        ScrollView {
            VStack(spacing: 0) {
                // Logo 68x68 cố định hiển thị trên đỉnh form đăng nhập
                appLogoView(size: 68, cornerRadius: 20)
                    .opacity(phase == .ready ? 1 : 0)
                    .background(
                        GeometryReader { geo in
                            Color.clear.preference(key: LoginLogoFrameKey.self, value: geo.frame(in: .named("SPLASH_ROOT")))
                        }
                    )
                    .padding(.top, 18)
                    .padding(.bottom, 10)

                brandTitle
                    .opacity(formOpacity)
                    .offset(y: formOffset * 0.5)
                    .animation(loginRevealAnimation(delay: 0), value: formOpacity)

                // Divider hairline 54x1 gradient chuẩn Preview (styles.css: background linear-gradient)
                LinearGradient(
                    colors: [
                        Color.clear,
                        AppTheme.gamingBlueBright.opacity(0.50),
                        AppTheme.gamingPink.opacity(0.40),
                        Color.clear
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 54, height: 1)
                .padding(.top, 20)
                .padding(.bottom, 30)
                .opacity(formOpacity)
                .animation(loginRevealAnimation(delay: 0.065), value: formOpacity)

                activationCard
                    .padding(.horizontal, 20)
                    .opacity(formOpacity)
                    .offset(y: formOffset)
                    .animation(loginRevealAnimation(delay: 0.13), value: formOpacity)

                activateButton
                    .padding(.horizontal, 20)
                    .padding(.top, 18)
                    .padding(.bottom, 24)
                    .opacity(formOpacity)
                    .offset(y: formOffset)
                    .animation(loginRevealAnimation(delay: 0.195), value: formOpacity)

                deviceCard
                    .padding(.horizontal, 20)
                    .opacity(formOpacity)
                    .offset(y: formOffset)
                    .animation(loginRevealAnimation(delay: 0.26), value: formOpacity)

                developerCard
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 56)
                    .opacity(formOpacity)
                    .offset(y: formOffset)
                    .animation(loginRevealAnimation(delay: 0.325), value: formOpacity)
            }
        }
        .adaptiveScrollBounceBehavior()
    }

    // MARK: - Reusable App Logo View (Avatar hiển thị sắc nét)

    @ViewBuilder
    private func appLogoView(size: CGFloat, cornerRadius: CGFloat) -> some View {
        ZStack {
            Color(hex: 0x0B1628)

            if let icon = UIImage(named: "NovaXLogo")
                ?? UIImage(named: "AppIcon60x60")
                ?? Bundle.main.path(forResource: "AppIcon60x60@2x", ofType: "png").flatMap(UIImage.init(contentsOfFile:))
                ?? UIImage(named: "AppIcon") {
                Image(uiImage: icon)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
            } else {
                Image(systemName: "bolt.fill")
                    .font(.system(size: size * 0.45, weight: .bold))
                    .foregroundStyle(AppTheme.gamingBlueBright)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(AppTheme.gamingBlueBright.opacity(0.40), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.55), radius: 15, x: 0, y: 10)
        .shadow(color: AppTheme.gamingBlue.opacity(0.25), radius: 10, x: 0, y: 0)
        .shadow(color: AppTheme.gamingPink.opacity(0.12), radius: 15, x: 0, y: 0)
    }

    // MARK: - Brand title (Gradient chuẩn Preview)

    private var brandTitle: some View {
        VStack(spacing: 9) {
            Text("NovaX")
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .foregroundStyle(
                    LinearGradient(
                        colors: [
                            AppTheme.gamingBlueBright,
                            AppTheme.gamingBlue,
                            Color(hex: 0x8B5CF6),
                            AppTheme.gamingPink
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .kerning(-1.5)
                .shadow(color: AppTheme.gamingBlue.opacity(0.35), radius: 9, x: 0, y: 0)

            Text("KHAI PHÁ HỆ THỐNG")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color(hex: 0x91A4C0))
                .tracking(2.2)
        }
    }

    // MARK: - Activation card

    private var activationCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 13) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(AppTheme.gamingBlueBright.opacity(0.45), lineWidth: 1)
                        .background(
                            LinearGradient(
                                colors: [
                                    AppTheme.gamingBlue.opacity(0.18),
                                    AppTheme.gamingViolet.opacity(0.12)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .shadow(color: AppTheme.gamingBlue.opacity(0.20), radius: 6, x: 0, y: 0)
                        .frame(width: 42, height: 42)

                    Image(systemName: "key.fill")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(AppTheme.gamingBlueBright)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("KÍCH HOẠT HỆ THỐNG")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppTheme.gamingBlueBright)
                    Text("Nhập license key để bắt đầu")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(hex: 0x91A4C0))
                }

                Spacer()
                statusPill
            }

            Rectangle()
                .fill(Color(hex: 0x1E3A5F).opacity(0.80))
                .frame(height: 1)
                .padding(.vertical, 18)

            Text("MÃ KÍCH HOẠT")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Color(hex: 0xD6E5FF))
                .tracking(0.7)
                .padding(.bottom, 9)

            HStack(spacing: 10) {
                Image(systemName: "key.horizontal")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(AppTheme.gamingBlueBright)
                    .frame(width: 20)

                Group {
                    if showKey {
                        TextField("", text: $auth.licenseKey, prompt: Text("Dán hoặc nhập mã kích hoạt...").foregroundColor(Color(hex: 0x64748B)))
                    } else {
                        SecureField("", text: $auth.licenseKey, prompt: Text("Dán hoặc nhập mã kích hoạt...").foregroundColor(Color(hex: 0x64748B)))
                    }
                }
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .font(.system(size: 14.5, design: .monospaced))
                .foregroundStyle(Color(hex: 0xF4F8FF))

                Button {
                    Haptics.light()
                    showKey.toggle()
                } label: {
                    Image(systemName: showKey ? "eye.slash" : "eye")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Color(hex: 0x94A3B8))
                        .frame(width: 38, height: 38)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .frame(height: 46)
            .background(Color(hex: 0x050B18))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(activationInputBorderColor, lineWidth: 1)
            )

            if let errorMessage = authErrorMessage {
                authErrorBanner(errorMessage)
                    .padding(.top, 12)
                    .transition(
                        .asymmetric(
                            insertion: .opacity.combined(with: .move(edge: .top)),
                            removal: .opacity
                        )
                    )
            } else if auth.authState == .verified {
                authSuccessBanner
                    .padding(.top, 12)
                    .transition(
                        .opacity.combined(with: .move(edge: .top))
                    )
            }

            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("HWID")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.5)
                        .foregroundStyle(Color(hex: 0x91A4C0))
                    Text(auth.hwid.isEmpty ? "Chưa sẵn sàng" : auth.hwid)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Color(hex: 0xD6E5FF))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Button {
                    Haptics.light()
                    UIPasteboard.general.string = auth.hwid.isEmpty
                        ? "NovaX · HWID\niOS=\(AppInfo.osVersion) (\(AppInfo.osBuild))\n" + (auth.hwidFailure ?? "Đang chờ định danh thiết bị.")
                        : auth.hwid
                    Haptics.success()
                } label: {
                    Image(systemName: "doc.on.doc.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppTheme.gamingBlueBright)
                        .frame(width: 36, height: 36)
                        .background(Color(hex: 0x0B1628))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(AppTheme.gamingBlueBright.opacity(0.30), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .background(Color(hex: 0x071122))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color(hex: 0x12243F), lineWidth: 1)
            )
            .padding(.top, 14)
        }
        .padding(20)
        .background(
            LinearGradient(
                colors: [
                    Color(hex: 0x0B1628).opacity(0.95),
                    AppTheme.gamingViolet.opacity(0.08),
                    AppTheme.gamingPink.opacity(0.05)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(AppTheme.gamingBlueBright.opacity(0.25), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.45), radius: 18, x: 0, y: 12)
        .shadow(color: AppTheme.gamingBlue.opacity(0.12), radius: 12, x: 0, y: 0)
        .shadow(color: AppTheme.gamingPink.opacity(0.06), radius: 15, x: 0, y: 0)
    }

    private var authErrorMessage: String? {
        guard case .error(let message) = auth.authState else { return nil }
        return message
    }

    private var activationInputBorderColor: Color {
        switch auth.authState {
        case .verified: return Color(hex: 0x22C55E)
        case .loading:  return AppTheme.gamingBlueBright
        case .error:    return Color(hex: 0xFB7185)
        case .idle:     return Color(hex: 0x1E3A5F)
        }
    }

    private var authStatusPresentation: (label: String, foreground: Color, dot: Color, borderColor: Color) {
        switch auth.authState {
        case .verified:
            return ("ON", Color(hex: 0x22C55E), Color(hex: 0x22C55E), Color(hex: 0x22C55E).opacity(0.40))
        case .loading:
            return ("WAIT", AppTheme.gamingBlueBright, AppTheme.gamingBlueBright, AppTheme.gamingBlueBright.opacity(0.40))
        case .error:
            return ("ERROR", Color(hex: 0xFB7185), Color(hex: 0xFB7185), Color(hex: 0x1E3A5F))
        case .idle:
            return ("OFF", Color(hex: 0xFB7185), Color(hex: 0xFB7185), Color(hex: 0x1E3A5F))
        }
    }

    private func authErrorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color(hex: 0xFB7185))

            VStack(alignment: .leading, spacing: 4) {
                Text("KHÔNG THỂ XÁC THỰC")
                    .font(.system(size: 11, weight: .bold))
                    .tracking(0.45)
                    .foregroundStyle(Color(hex: 0xFB7185))

                Text(message)
                    .textSelection(.enabled)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Color(hex: 0xD6E5FF))
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(13)
        .background(Color(hex: 0xFB7185).opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color(hex: 0xFB7185).opacity(0.35), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Lỗi xác thực: \(message)")
    }

    private var authSuccessBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color(hex: 0x22C55E))

            VStack(alignment: .leading, spacing: 4) {
                Text("ĐĂNG NHẬP THÀNH CÔNG")
                    .font(.system(size: 11, weight: .bold))
                    .tracking(0.45)
                    .foregroundStyle(Color(hex: 0x22C55E))
                Text("Đang mở giao diện chính của NovaX…")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Color(hex: 0xD6E5FF))
            }

            Spacer(minLength: 0)
        }
        .padding(13)
        .background(Color(hex: 0x22C55E).opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color(hex: 0x22C55E).opacity(0.35), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Đăng nhập thành công. Đang mở NovaX.")
    }

    private var statusPill: some View {
        let presentation = authStatusPresentation
        return HStack(spacing: 4) {
            Circle()
                .fill(presentation.dot)
                .frame(width: 6, height: 6)
            Text(presentation.label)
                .font(.system(size: 10, weight: .heavy, design: .monospaced))
                .foregroundStyle(presentation.foreground)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(Color(hex: 0x071122))
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(presentation.borderColor, lineWidth: 1)
        )
    }

    private var isLicenseEmpty: Bool {
        auth.licenseKey.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var activateButton: some View {
        Button {
            Haptics.medium()
            Task { await auth.login() }
        } label: {
            HStack(spacing: 9) {
                if case .loading(let text) = auth.authState {
                    ProgressView()
                        .tint(.white)
                        .scaleEffect(0.85)
                    Text(text)
                        .font(.system(size: 15, weight: .semibold))
                } else if auth.authState == .verified {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 17, weight: .semibold))
                    Text("ĐĂNG NHẬP THÀNH CÔNG")
                        .font(.system(size: 15, weight: .semibold))
                        .tracking(0.2)
                } else {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.system(size: 17, weight: .semibold))
                    Text("XÁC THỰC NGAY")
                        .font(.system(size: 15, weight: .semibold))
                        .tracking(0.2)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .foregroundStyle(isLicenseEmpty ? Color(hex: 0x91A4C0) : Color.white)
            .background(
                Group {
                    if isLicenseEmpty {
                        Color(hex: 0x1E3A5F)
                    } else {
                        LinearGradient(
                            colors: [
                                AppTheme.gamingBlue,
                                AppTheme.gamingViolet,
                                AppTheme.gamingViolet,
                                AppTheme.gamingPink
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    }
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .stroke(isLicenseEmpty ? Color(hex: 0x1E3A5F) : Color.white.opacity(0.20), lineWidth: 1)
            )
            .shadow(
                color: isLicenseEmpty ? Color.clear : AppTheme.gamingBlue.opacity(0.38),
                radius: 12, x: 0, y: 6
            )
            .shadow(
                color: isLicenseEmpty ? Color.clear : AppTheme.gamingPink.opacity(0.18),
                radius: 10, x: 0, y: 0
            )
        }
        .buttonStyle(GamingPressButtonStyle(scale: 0.985))
        .disabled(isLicenseEmpty || auth.authState == .verified)
    }

    private var deviceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                Image(systemName: "iphone")
                    .font(.system(size: 13, weight: .semibold))
                Text("THÔNG TIN THIẾT BỊ")
                    .font(.system(size: 12, weight: .semibold))
                    .tracking(0.4)
            }
            .foregroundStyle(AppTheme.gamingBlueBright)

            Rectangle()
                .fill(Color(hex: 0x1E3A5F).opacity(0.80))
                .frame(height: 1)

            deviceRow("Phiên bản iOS:", value: "iOS \(AppInfo.osVersion)",
                      isMonoValue: true, valueColor: AppTheme.gamingBlueBright)
            deviceRow("Trạng thái hỗ trợ:",
                      value: appState.accessLevelDescription.uppercased(),
                      isMonoValue: true,
                      valueColor: appState.isSupported ? Color(hex: 0x22C55E) : Color(hex: 0xFB7185))
        }
        .padding(19)
        .background(
            LinearGradient(
                colors: [
                    Color(hex: 0x0B1628).opacity(0.95),
                    AppTheme.gamingViolet.opacity(0.08),
                    AppTheme.gamingPink.opacity(0.05)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(AppTheme.gamingBlueBright.opacity(0.25), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.45), radius: 18, x: 0, y: 10)
    }

    private func deviceRow(_ label: String, value: String, isMonoValue: Bool = false, valueColor: Color = AppTheme.gamingBlueBright) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 14))
                .foregroundStyle(Color(hex: 0xD6E5FF))
            Spacer()
            Text(value)
                .font(.system(size: isMonoValue ? 12 : 14, weight: .semibold, design: isMonoValue ? .monospaced : .rounded))
                .foregroundStyle(valueColor)
        }
        .padding(.vertical, 4)
    }

    private var developerCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 13) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(AppTheme.gamingBlueBright.opacity(0.45), lineWidth: 1)
                        .background(
                            LinearGradient(
                                colors: [
                                    AppTheme.gamingBlue.opacity(0.18),
                                    AppTheme.gamingViolet.opacity(0.12)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .shadow(color: AppTheme.gamingBlue.opacity(0.20), radius: 6, x: 0, y: 0)
                        .frame(width: 42, height: 42)

                    Image(systemName: "person.fill")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(AppTheme.gamingBlueBright)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("NHÀ PHÁT TRIỂN")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppTheme.gamingBlueBright)
                    Text("Liên hệ hỗ trợ trực tiếp")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(hex: 0x91A4C0))
                }
                Spacer()
            }

            Rectangle()
                .fill(Color(hex: 0x1E3A5F).opacity(0.80))
                .frame(height: 1)
                .padding(.vertical, 16)

            DeveloperContactsList()

            Button {
                Haptics.light()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    showCommunityAlert = true
                }
            } label: {
                Label("Cộng đồng", systemImage: "person.3.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(hex: 0xF4F8FF))
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(Color(hex: 0x071122))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color(hex: 0x1E3A5F), lineWidth: 1)
                    )
            }
            .buttonStyle(GamingPressButtonStyle(scale: 0.985))
            .padding(.top, 16)
        }
        .padding(19)
        .background(
            LinearGradient(
                colors: [
                    Color(hex: 0x0B1628).opacity(0.95),
                    AppTheme.gamingViolet.opacity(0.08),
                    AppTheme.gamingPink.opacity(0.05)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(AppTheme.gamingBlueBright.opacity(0.25), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.45), radius: 18, x: 0, y: 10)
    }

    // MARK: - Community alert

    private var communityAlert: some View {
        ZStack {
            Color.black.opacity(0.65)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                        showCommunityAlert = false
                    }
                }

            VStack(spacing: 0) {
                VStack(spacing: 8) {
                    Image(systemName: "person.3.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(AppTheme.gamingBlueBright)
                        .padding(.top, 8)
                    Text("Tham gia cộng đồng")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Color(hex: 0xF4F8FF))
                    Text("Vui lòng chọn kênh Telegram để nhận key và hỗ trợ.")
                        .font(.system(size: 13))
                        .foregroundStyle(Color(hex: 0x91A4C0))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
                .padding(.vertical, 20)

                Rectangle().fill(Color(hex: 0x1E3A5F)).frame(height: 1)

                VStack(spacing: 12) {
                    communityButton(title: "KEY VN STORE HAX", username: "keyvnstorehax")
                }
                .padding(16)

                Rectangle().fill(Color(hex: 0x1E3A5F)).frame(height: 1)

                Button {
                    Haptics.light()
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                        showCommunityAlert = false
                    }
                } label: {
                    Text("Đóng")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color(hex: 0xB6C6DF))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                }
            }
            .background(Color(hex: 0x0B1628))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(Color(hex: 0x1E3A5F), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.55), radius: 35, x: 0, y: 15)
            .padding(.horizontal, 28)
        }
    }

    private func communityButton(title: String, username: String) -> some View {
        Button {
            Haptics.light()
            NovaXDeveloperDirectory.openTelegram(username)
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                showCommunityAlert = false
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "paperplane.fill")
                Text(title)
            }
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(Color(hex: 0xF4F8FF))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(Color(hex: 0x071122))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color(hex: 0x1E3A5F), lineWidth: 1)
            )
        }
        .buttonStyle(GamingPressButtonStyle(scale: 0.985))
    }

    // MARK: - Loading sequence (Hiệu ứng load từ từ + thanh tiến trình mượt mà)

    private func loginRevealAnimation(delay: Double) -> Animation {
        .timingCurve(0.22, 0.75, 0.30, 1.0, duration: 0.50)
            .delay(delay)
    }

    private func startLoadingSequence() {
        guard phase == .loading else { return }

        // Chấm tròn nhấp nháy êm ái
        withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) {
            pulseOpacity = 1.0
        }

        // 1. Hiệu ứng load từ từ: Logo fade in từ từ 0 -> 1 và scale từ 0.90 -> 1.0 trong 0.7s
        withAnimation(.easeOut(duration: 0.7)) {
            splashLogoOpacity = 1.0
            splashLogoScale = 1.0
        }

        // Vệt sáng đơn sắc lướt qua mặt logo
        withAnimation(.easeInOut(duration: 1.15).delay(0.2)) {
            sheenOffset = 160
        }

        // Tên thương hiệu fade in nhẹ sau 0.2s
        withAnimation(.easeOut(duration: 0.55).delay(0.2)) {
            splashIdentityOpacity = 1.0
        }

        // Thanh tiến trình và status fade in sau 0.3s
        withAnimation(.easeOut(duration: 0.45).delay(0.3)) {
            splashBottomOpacity = 1.0
        }

        // 2. Thanh tiến trình chạy từ từ, mượt mà qua các chặng
        Task { @MainActor in
            // Chặng 1: 0% -> 45% (Đang khởi tạo)
            try? await Task.sleep(nanoseconds: 100_000_000)
            withAnimation(.easeInOut(duration: 0.45)) {
                loadProgress = 0.45
                statusText = "Đang khởi tạo"
            }

            // Chặng 2: 45% -> 80% (Đang chuẩn bị không gian làm việc)
            try? await Task.sleep(nanoseconds: 480_000_000)
            withAnimation(.easeInOut(duration: 0.48)) {
                loadProgress = 0.80
                statusText = "Đang chuẩn bị không gian làm việc"
            }

            // Chặng 3: 80% -> 100% (Sẵn sàng)
            try? await Task.sleep(nanoseconds: 500_000_000)
            withAnimation(.easeInOut(duration: 0.35)) {
                loadProgress = 1.0
                statusText = "Sẵn sàng"
            }

            // Đợi thanh chạm 100% trọn vẹn
            try? await Task.sleep(nanoseconds: 380_000_000)

            // Đánh dấu đã qua màn hình splash lần đầu
            Self.hasCompletedInitialSplash = true

            // Fade out nhẹ chi tiết phụ của splash (thanh progress & text)
            withAnimation(.easeOut(duration: 0.22)) {
                splashBottomOpacity = 0.0
                splashIdentityOpacity = 0.0
            }

            try? await Task.sleep(nanoseconds: 100_000_000)

            // Khớp nhịp HTML: logo vừa đẩy lên vừa thu nhỏ mượt (98 -> 68) trong 0.72s, nền splash mờ dần.
            withAnimation(.timingCurve(0.22, 0.75, 0.30, 1.0, duration: 0.72)) {
                phase = .transitioning
                morphStarted = true
            }
            withAnimation(.easeInOut(duration: 0.50).delay(0.10)) {
                splashLayerOpacity = 0.0
            }

            try? await Task.sleep(nanoseconds: 720_000_000)
            phase = .ready

            // Mỗi khối dùng delay riêng để tạo hiệu ứng stagger giống bản HTML.
            formOpacity = 1.0
            formOffset = 0.0
        }
    }
}

extension View {
    @ViewBuilder
    fileprivate func adaptiveScrollBounceBehavior() -> some View {
        self
    }
}
