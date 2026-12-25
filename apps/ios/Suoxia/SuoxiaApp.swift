import SwiftUI
import UIKit

@MainActor
private final class PrivacyOverlayWindowManager {
    static let shared = PrivacyOverlayWindowManager()
    private var overlayWindow: UIWindow?

    func setVisible(_ visible: Bool, isDark: Bool) {
        if visible {
            if let existing = overlayWindow, existing.windowScene?.activationState == .unattached {
                overlayWindow = nil
            }
            if overlayWindow == nil {
                let windowScenes: [UIWindowScene] = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                let activeScene = windowScenes.first {
                    $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive
                }
                guard let scene = activeScene ?? windowScenes.first else {
                    return
                }
                let win = UIWindow(windowScene: scene)
                win.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 10)
                win.backgroundColor = UIColor.clear
                let host = UIHostingController(rootView: PrivacyBlurOverlayView())
                host.view.backgroundColor = UIColor.clear
                win.rootViewController = host
                overlayWindow = win
            }
            overlayWindow?.overrideUserInterfaceStyle = isDark ? .dark : .light
            overlayWindow?.isHidden = false
        } else {
            overlayWindow?.isHidden = true
        }
    }
}

private struct PrivacyBlurOverlayView: View {
    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()
            VStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(AppTheme.brand)
                        .frame(width: 64, height: 64)
                        .shadow(color: AppTheme.brand.opacity(0.28), radius: 12, y: 4)
                    SuoxiaBrandShieldLockIcon(color: .white)
                        .frame(width: 38, height: 38)
                }
                Text(t("锁匣隐私保护中"))
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(.secondary)
            }
        }
    }
}

@main
struct SuoxiaApp: App {
    @StateObject private var store = VaultStore()

    var body: some Scene {
        WindowGroup {
            RootContainerView(store: store)
                .preferredColorScheme(store.preferredColorScheme)
        }
    }
}

struct RootContainerView: View {
    @ObservedObject var store: VaultStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    private let idleLockTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack(alignment: .bottom) {
            ZStack {
                switch store.screen {
                case .onboarding:
                    OnboardingView(store: store)
                        .transition(.opacity)
                case .unlock:
                    UnlockView(store: store)
                        .transition(
                            .asymmetric(
                                insertion: .opacity,
                                removal: .opacity.combined(with: .scale(scale: 1.04))
                            )
                        )
                case .home:
                    MainTabView(store: store)
                        .transition(
                            .asymmetric(
                                insertion: .opacity.combined(with: .scale(scale: 0.97)),
                                removal: .opacity
                            )
                        )
                }
            }
            .animation(.easeOut(duration: 0.28), value: store.screen)
        }
        .svToastOverlay(store: store, topPadding: 10)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    store.recordUserActivity()
                }
        )
        .onReceive(idleLockTimer) { _ in
            if scenePhase == .active {
                store.checkForegroundIdleLock()
            }
        }
        .onChange(of: store.screen) { newScreen in
            if newScreen == .home {
                store.recordUserActivity()
            }
            updatePrivacyOverlay(phase: scenePhase)
        }
        .onChange(of: store.privacyMask) { _ in
            updatePrivacyOverlay(phase: scenePhase)
        }
        .onAppear {
            if store.themePref == "system" {
                store.updateSystemDark(colorScheme == .dark)
            }
            updatePrivacyOverlay(phase: scenePhase)
        }
        .onChange(of: colorScheme) { newScheme in
            if store.themePref == "system" {
                store.updateSystemDark(newScheme == .dark)
            }
            updatePrivacyOverlay(phase: scenePhase)
        }
        .onChange(of: store.isDark) { _ in
            updatePrivacyOverlay(phase: scenePhase)
        }
        .onReceive(NotificationCenter.default.publisher(for: KeychainAndBiometrics.authStateChangedNotification)) { _ in
            updatePrivacyOverlay(phase: scenePhase)
        }
        .onReceive(NotificationCenter.default.publisher(for: .svSheetVisibilityChanged)) { note in
            if let opened = note.object as? Bool {
                store.updateSheetVisibility(opened: opened)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .svUserActivity)) { _ in
            store.recordUserActivity()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIScreen.capturedDidChangeNotification)) { _ in
            updatePrivacyOverlay(phase: scenePhase)
        }
        .onChange(of: scenePhase) { newPhase in
            store.handleScenePhaseChange(newPhase)
            updatePrivacyOverlay(phase: newPhase)
        }
        .sheet(
            isPresented: Binding(
                get: { !store.isWebDavSheetOpen && store.showWebdavConflictSheet },
                set: { if !$0 { store.cancelPendingMerge() } }
            )
        ) {
            WebDavConflictResolutionSheet(store: store)
                .interactiveDismissDisabled(true)
        }
        .sheet(
            isPresented: Binding(
                get: { !store.isWebDavSheetOpen && store.showRemotePasswordPrompt },
                set: { if !$0 { store.cancelRemotePasswordPrompt() } }
            )
        ) {
            RemotePasswordPromptSheet(store: store)
                .svSheetPresentation(.fitContent())
                .interactiveDismissDisabled(true)
        }
    }

    private func updatePrivacyOverlay(phase: ScenePhase) {
        let isCaptured = UIScreen.main.isCaptured
        let shouldShow = store.privacyMask
            && (phase != .active || isCaptured)
            && !KeychainAndBiometrics.isAuthenticating
            && !store.bioAuthenticating
        PrivacyOverlayWindowManager.shared.setVisible(shouldShow, isDark: store.isDark)
    }
}

struct MainTabView: View {
    @ObservedObject var store: VaultStore

    var body: some View {
        if store.navStyle == "floating" {
            ZStack(alignment: .bottom) {
                ZStack {
                    VaultListView(store: store)
                        .opacity(store.activeTab == .vault ? 1 : 0)
                        .allowsHitTesting(store.activeTab == .vault)
                        .zIndex(store.activeTab == .vault ? 1 : 0)

                    TotpListView(store: store)
                        .opacity(store.activeTab == .totp ? 1 : 0)
                        .allowsHitTesting(store.activeTab == .totp)
                        .zIndex(store.activeTab == .totp ? 1 : 0)

                    GeneratorView(store: store)
                        .opacity(store.activeTab == .generator ? 1 : 0)
                        .allowsHitTesting(store.activeTab == .generator)
                        .zIndex(store.activeTab == .generator ? 1 : 0)

                    PreferencesView(store: store)
                        .opacity(store.activeTab == .settings ? 1 : 0)
                        .allowsHitTesting(store.activeTab == .settings)
                        .zIndex(store.activeTab == .settings ? 1 : 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                floatingNavBar
                    .offset(y: store.isDetailPresented ? 120 : 0)
                    .opacity(store.isDetailPresented ? 0 : 1)
                    .allowsHitTesting(!store.isDetailPresented)
                    .animation(.easeInOut(duration: 0.22), value: store.isDetailPresented)
            }
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .tint(AppTheme.brand)
            .task {
                _ = await store.checkForUpdates(force: false)
            }
        } else {
            TabView(selection: $store.activeTab) {
                VaultListView(store: store)
                    .tabItem {
                        Label(HomeTab.vault.label, systemImage: store.activeTab == .vault ? "lock.fill" : "lock")
                    }
                    .tag(HomeTab.vault)

                TotpListView(store: store)
                    .tabItem {
                        Label(HomeTab.totp.label, systemImage: store.activeTab == .totp ? "checkmark.shield.fill" : "checkmark.shield")
                    }
                    .tag(HomeTab.totp)

                GeneratorView(store: store)
                    .tabItem {
                        Label(HomeTab.generator.label, systemImage: store.activeTab == .generator ? "key.fill" : "key")
                    }
                    .tag(HomeTab.generator)

                PreferencesView(store: store)
                    .tabItem {
                        Label(HomeTab.settings.label, systemImage: store.activeTab == .settings ? "gearshape.fill" : "gearshape")
                    }
                    .badge(store.latestReleaseVersion.isEmpty ? nil : "NEW")
                    .tag(HomeTab.settings)
            }
            .tint(AppTheme.brand)
            .task {
                _ = await store.checkForUpdates(force: false)
            }
        }
    }

    private var floatingNavBar: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(
                colors: store.isDark
                    ? [Color(red: 11 / 255, green: 15 / 255, blue: 25 / 255).opacity(0), Color(red: 11 / 255, green: 15 / 255, blue: 25 / 255).opacity(0.45), Color(red: 11 / 255, green: 15 / 255, blue: 25 / 255).opacity(0.75)]
                    : [Color(red: 242 / 255, green: 242 / 255, blue: 247 / 255).opacity(0), Color(red: 242 / 255, green: 242 / 255, blue: 247 / 255).opacity(0.42), Color(red: 242 / 255, green: 242 / 255, blue: 247 / 255).opacity(0.72)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 82)
            .allowsHitTesting(false)
            .ignoresSafeArea(edges: .bottom)

            HStack(spacing: 0) {
                floatingTabButton(.vault, icon: "lock", activeIcon: "lock.fill")
                floatingTabButton(.totp, icon: "checkmark.shield", activeIcon: "checkmark.shield.fill")
                floatingTabButton(.generator, icon: "key", activeIcon: "key.fill")
                floatingTabButton(.settings, icon: "gearshape", activeIcon: "gearshape.fill")
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .frame(height: 54)
            .background(
                ZStack {
                    Capsule().fill(.ultraThinMaterial)
                    Capsule().fill(
                        store.isDark
                            ? Color(red: 30 / 255, green: 31 / 255, blue: 41 / 255).opacity(0.58)
                            : Color.white.opacity(0.72)
                    )
                }
            )
            .overlay(
                Capsule()
                    .stroke(
                        store.isDark
                            ? Color.white.opacity(0.16)
                            : Color(red: 232 / 255, green: 234 / 255, blue: 244 / 255),
                        lineWidth: 0.8
                    )
            )
            .shadow(
                color: store.isDark
                    ? Color.black.opacity(0.32)
                    : Color(red: 17 / 255, green: 24 / 255, blue: 39 / 255).opacity(0.09),
                radius: 16,
                y: 4
            )
            .padding(.horizontal, 20)
            .padding(.bottom, 6)
        }
    }

    @ViewBuilder
    private func floatingTabIcon(name: String, selected: Bool) -> some View {
        let img = Image(systemName: name)
            .font(.system(size: 19, weight: selected ? .semibold : .regular))
            .foregroundColor(selected ? AppTheme.brand : .primary.opacity(0.48))
        if #available(iOS 17.0, *) {
            img.symbolEffect(.bounce.up, value: selected)
        } else {
            img
        }
    }

    private func floatingTabButton(_ tab: HomeTab, icon: String, activeIcon: String) -> some View {
        let selected = store.activeTab == tab
        return Button {
            store.activeTab = tab
        } label: {
            VStack(spacing: 2) {
                ZStack(alignment: .topTrailing) {
                    floatingTabIcon(name: selected ? activeIcon : icon, selected: selected)
                    if tab == .settings && !store.latestReleaseVersion.isEmpty {
                        Circle()
                            .fill(Color(red: 239 / 255, green: 68 / 255, blue: 68 / 255))
                            .frame(width: 6, height: 6)
                            .offset(x: 3, y: -1)
                    }
                }
                Text(tab.label)
                    .font(.system(size: 10.5, weight: selected ? .medium : .regular))
                    .foregroundColor(selected ? AppTheme.brand : .primary.opacity(0.55))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct SuoxiaBrandShieldLockIcon: View {
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height) / 64.0
            let pt: (CGFloat, CGFloat) -> CGPoint = { x, y in
                CGPoint(x: x * s, y: y * s)
            }

            ZStack {
                Path { p in
                    p.move(to: pt(32, 6))
                    p.addLine(to: pt(54, 14.5))
                    p.addLine(to: pt(54, 30.5))
                    p.addCurve(to: pt(32, 58.5), control1: pt(54, 44.5), control2: pt(44.6, 54.4))
                    p.addCurve(to: pt(10, 30.5), control1: pt(19.4, 54.4), control2: pt(10, 44.5))
                    p.addLine(to: pt(10, 14.5))
                    p.closeSubpath()
                }
                .stroke(color, style: StrokeStyle(lineWidth: 5.2 * s, lineJoin: .round))

                Path { p in
                    p.move(to: pt(26.8, 30.0))
                    p.addLine(to: pt(26.8, 26.2))
                    p.addCurve(to: pt(32, 20.8), control1: pt(26.8, 23.2), control2: pt(29.2, 20.8))
                    p.addCurve(to: pt(37.2, 26.2), control1: pt(34.8, 20.8), control2: pt(37.2, 23.2))
                    p.addLine(to: pt(37.2, 30.0))
                }
                .stroke(color, style: StrokeStyle(lineWidth: 3.8 * s, lineCap: .round))

                Path { p in
                    p.addRoundedRect(
                        in: CGRect(x: 22.8 * s, y: 29.6 * s, width: 18.4 * s, height: 13.8 * s),
                        cornerSize: CGSize(width: 2.8 * s, height: 2.8 * s)
                    )
                    p.addRoundedRect(
                        in: CGRect(x: 27.2 * s, y: 34.1 * s, width: 9.6 * s, height: 4.8 * s),
                        cornerSize: CGSize(width: 1.1 * s, height: 1.1 * s)
                    )
                }
                .fill(color, style: FillStyle(eoFill: true))
            }
        }
    }
}
