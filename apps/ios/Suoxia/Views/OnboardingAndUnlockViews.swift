import LocalAuthentication
import SwiftUI

private enum ActiveOnboardingSheet: Identifiable {
    case createVault, webdavRestore, importFlow

    var id: Int {
        switch self {
        case .createVault: return 0
        case .webdavRestore: return 1
        case .importFlow: return 2
        }
    }
}

struct OnboardingView: View {
    @ObservedObject var store: VaultStore
    @State private var activeSheet: ActiveOnboardingSheet? = nil
    @State private var showRestoreChoices = false
    @State private var pulseOn = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 24) {
                // Brand Hero
                VStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(AppTheme.brand.opacity(0.12))
                            .frame(width: 96, height: 96)
                            .scaleEffect(pulseOn ? 1.08 : 0.96)
                            .opacity(pulseOn ? 0.42 : 1.0)
                            .animation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true), value: pulseOn)
                        Circle()
                            .fill(AppTheme.brand.opacity(0.18))
                            .frame(width: 72, height: 72)
                        Circle()
                            .fill(AppTheme.brandGradient)
                            .frame(width: 56, height: 56)
                            .shadow(color: AppTheme.brand.opacity(0.32), radius: 12, y: 6)
                            .overlay(
                                SuoxiaBrandShieldLockIcon(color: .white)
                                    .frame(width: 30, height: 30)
                            )
                    }
                    .onAppear { pulseOn = true }
                    VStack(spacing: 6) {
                        Text(t("锁匣 · SecureVault"))
                            .font(.system(size: 22, weight: .bold))
                        Text(t("本地加密密码管理器 · 手机与电脑安全同步"))
                            .font(.system(size: 12))
                            .foregroundColor(.primary.opacity(0.6))
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.top, 36)

                // 3 Feature Cards
                VStack(spacing: 12) {
                    OnboardingFeatureCard(
                        icon: "lock",
                        tint: AppTheme.brand,
                        title: t("本地离线加密"),
                        desc: t("不设官方服务器，主密码仅由你本人掌握"),
                        isDark: store.isDark
                    )
                    OnboardingFeatureCard(
                        icon: "icloud",
                        tint: Color(red: 2 / 255, green: 132 / 255, blue: 199 / 255),
                        title: t("自主多端同步"),
                        desc: t("连接个人网盘或 NAS，手机与电脑加密互通"),
                        isDark: store.isDark
                    )
                    OnboardingFeatureCard(
                        icon: "checkmark.shield",
                        tint: AppTheme.emerald,
                        title: t("灵活应用锁"),
                        desc: t("支持面容、指纹与手势密码，按需自由开启"),
                        isDark: store.isDark
                    )
                }
                .padding(.vertical, 8)

                // Bottom CTAs
                VStack(spacing: 10) {
                    Button {
                        activeSheet = .createVault
                    } label: {
                        Text(t("创建新保险箱"))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(AppTheme.brandGradient)
                            .clipShape(Capsule())
                            .shadow(color: AppTheme.brand.opacity(0.25), radius: 10, y: 4)
                    }

                    Button {
                        showRestoreChoices = true
                    } label: {
                        Text(t("从备份恢复或导入"))
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.primary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(AppTheme.cardBackground(store.isDark))
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(AppTheme.borderColor(store.isDark), lineWidth: 0.8))
                    }
                }
                .padding(.top, 12)
                .padding(.bottom, 20)
            }
            .padding(.horizontal, 24)
        }
        .background(AppTheme.pageBackground(store.isDark).ignoresSafeArea())
        .confirmationDialog(t("选择恢复方式"), isPresented: $showRestoreChoices, titleVisibility: .visible) {
            Button(t("从 WebDAV 云端恢复")) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    activeSheet = .webdavRestore
                }
            }
            Button(t("导入本地备份文件")) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    activeSheet = .importFlow
                }
            }
            Button(t("取消"), role: .cancel) {}
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .createVault:
                CreateVaultSheet(store: store)
                    .svSheetPresentation(.fitContent())
            case .webdavRestore:
                WebDavSheet(store: store, isOnboardingRestore: true)
                    .svSheetPresentation(.large)
            case .importFlow:
                ImportFlowSheet(store: store)
                    .svSheetPresentation(.fitContent())
            }
        }
    }
}

private struct OnboardingFeatureCard: View {
    let icon: String
    let tint: Color
    let title: String
    let desc: String
    let isDark: Bool

    var body: some View {
        HStack(spacing: 14) {
            Circle()
                .fill(tint.opacity(0.12))
                .frame(width: 40, height: 40)
                .overlay(
                    Image(systemName: icon)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(tint)
                )
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                Text(desc)
                    .font(.system(size: 12))
                    .foregroundColor(.primary.opacity(0.55))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding(16)
        .background(AppTheme.cardBackground(isDark))
        .cornerRadius(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(AppTheme.borderColor(isDark), lineWidth: 0.8)
        )
    }
}

// MARK: - Create Vault Sheet (Direction A)

struct CreateVaultSheet: View {
    @ObservedObject var store: VaultStore
    @Environment(\.dismiss) private var dismiss

    @State private var pwd1 = ""
    @State private var pwd2 = ""

    private var strengthLabel: (text: String, color: Color) {
        guard !pwd1.isEmpty else { return ("", .clear) }
        if pwd1.count < 10 {
            return (t("强度：偏弱"), AppTheme.danger)
        }
        var kinds = 0
        if pwd1.rangeOfCharacter(from: .lowercaseLetters) != nil { kinds += 1 }
        if pwd1.rangeOfCharacter(from: .uppercaseLetters) != nil { kinds += 1 }
        if pwd1.rangeOfCharacter(from: .decimalDigits) != nil { kinds += 1 }
        if pwd1.rangeOfCharacter(from: CharacterSet.alphanumerics.inverted) != nil { kinds += 1 }
        if pwd1.count >= 14 && kinds >= 3 {
            return (t("强度：高"), AppTheme.emerald)
        }
        return (t("强度：中等"), AppTheme.amber)
    }

    private var matchStatus: (text: String, color: Color, mismatch: Bool) {
        guard !pwd2.isEmpty else { return ("", .clear, false) }
        if pwd1 != pwd2 {
            return (t("两次输入不一致"), AppTheme.danger, true)
        } else {
            return (t("✓ 一致"), AppTheme.emerald, false)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetTopHeader(
                leftTitle: t("取消"),
                onLeft: { dismiss() },
                title: t("创建新保险箱"),
                isDark: store.isDark
            )
            .svSheetMeasurePart()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(t("设置主密码"))
                            .font(.system(size: 14, weight: .semibold))
                        Text(t("用于本地加密你的全部凭证，建议包含字母、数字与符号。"))
                            .font(.system(size: 12))
                            .foregroundColor(.primary.opacity(0.6))
                    }
                    .padding(.horizontal, 4)

                    FormTextFieldBox(
                        label: t("主密码（至少 8 位）"),
                        placeholder: t("输入高强度主密码"),
                        text: $pwd1,
                        isDark: store.isDark,
                        isSecure: true,
                        showEyeToggle: true,
                        trailingLabelText: strengthLabel.text,
                        trailingLabelColor: strengthLabel.color
                    )

                    FormTextFieldBox(
                        label: t("确认主密码"),
                        placeholder: t("再次输入以确认"),
                        text: $pwd2,
                        isDark: store.isDark,
                        isSecure: true,
                        showEyeToggle: true,
                        borderHighlight: matchStatus.mismatch ? AppTheme.danger.opacity(0.75) : nil,
                        trailingLabelText: matchStatus.text,
                        trailingLabelColor: matchStatus.color,
                        submitLabel: .done,
                        onSubmit: {
                            guard !store.isBusy else { return }
                            if pwd1.count < 8 {
                                store.showToast(t("主密码至少 8 位"), warn: true)
                                return
                            }
                            if pwd1 != pwd2 {
                                store.showToast(t("两次密码输入不一致"), warn: true)
                                return
                            }
                            Task {
                                if await store.createFreshVault(password: pwd1) {
                                    dismiss()
                                }
                            }
                        }
                    )

                    VStack(alignment: .leading, spacing: 6) {
                        Text("• " + t("主密码仅由你本人掌握，无法找回或重置，请妥善牢记或手写备份。"))
                        Text("• " + t("日常打开默认直接进入，如需每次验证身份，可在「首选项」中开启应用锁。"))
                    }
                    .font(.system(size: 11))
                    .foregroundColor(.primary.opacity(0.72))
                    .lineSpacing(3)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.subtleBackground(store.isDark))
                    .cornerRadius(16)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(AppTheme.borderColor(store.isDark), lineWidth: 0.8)
                    )

                    Button {
                        if pwd1.count < 8 {
                            store.showToast(t("主密码至少 8 位"), warn: true)
                            return
                        }
                        if pwd1 != pwd2 {
                            store.showToast(t("两次密码输入不一致"), warn: true)
                            return
                        }
                        Task {
                            if await store.createFreshVault(password: pwd1) {
                                dismiss()
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if store.isBusy {
                                ProgressView().tint(.white)
                            }
                            Text(t("创建并进入"))
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(AppTheme.brand)
                        .cornerRadius(16)
                    }
                    .disabled(store.isBusy)
                }
                .padding(16)
                .svSheetMeasurePart()
            }
        }
        .background(AppTheme.pageBackground(store.isDark).ignoresSafeArea())
        .svToastOverlay(store: store)
    }
}

// MARK: - Unlock View

struct UnlockView: View {
    private enum UnlockMode {
        case biometric, gesture, password
    }

    @ObservedObject var store: VaultStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var pwd = ""
    @State private var pwdError = ""
    @State private var revealed = false
    @State private var unlockMode: UnlockMode = .password
    @State private var didInitMode = false
    @State private var pendingAutoBio = false
    @State private var pulseOn = false
    @State private var scanOn = false
    @State private var shakeX: CGFloat = 0

    private var deviceBiometryType: LABiometryType {
        KeychainAndBiometrics.biometryType
    }

    private var hasGesture: Bool {
        store.gestureOn && !store.gesturePattern.isEmpty && !store.isGestureLockedOut
    }

    private var bioButtonLabel: String? {
        switch deviceBiometryType {
        case .faceID:
            return store.bioFaceOn ? t("Face ID 解锁") : nil
        case .touchID:
            return store.bioFingerOn ? t("Touch ID 解锁") : nil
        default:
            return nil
        }
    }

    private var bioPrimaryLabel: String {
        deviceBiometryType == .touchID ? t("轻触使用指纹识别解锁") : t("轻触使用面容识别解锁")
    }

    private var bioSubLabel: String {
        deviceBiometryType == .touchID ? t("按压指纹传感器以解锁") : t("仅在设备本地完成验证")
    }

    private var bioIconName: String {
        deviceBiometryType == .touchID ? "touchid" : "faceid"
    }

    private var pillBackground: Color {
        store.isDark ? Color.white.opacity(0.08) : Color(red: 15 / 255, green: 23 / 255, blue: 42 / 255).opacity(0.045)
    }

    private var softInputBackground: Color {
        store.isDark ? Color.white.opacity(0.06) : Color(red: 243 / 255, green: 244 / 255, blue: 248 / 255)
    }

    private var softBtnBackground: Color {
        store.isDark ? Color.white.opacity(0.07) : Color(red: 15 / 255, green: 23 / 255, blue: 42 / 255).opacity(0.065)
    }

    private var softBtnForeground: Color {
        store.isDark ? Color.white.opacity(0.34) : Color(red: 15 / 255, green: 23 / 255, blue: 42 / 255).opacity(0.36)
    }

    private var dangerColor: Color {
        store.isDark
            ? Color(red: 251 / 255, green: 113 / 255, blue: 133 / 255)
            : Color(red: 225 / 255, green: 29 / 255, blue: 72 / 255)
    }

    @ViewBuilder
    private func switchPill(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.primary.opacity(0.68))
                .padding(.horizontal, 13)
                .padding(.vertical, 7)
                .background(pillBackground)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func submitMasterPassword() {
        guard !store.isBusy && !pwd.isEmpty else { return }
        let input = pwd
        pwdError = ""
        Task {
            if await store.unlockWithPassword(input) {
                pwd = ""
            } else {
                pwdError = t("主密码不正确，请重试")
                triggerShake()
            }
        }
    }

    private func triggerShake() {
        let steps: [CGFloat] = [-7, 7, -5, 5, -2, 0]
        for (idx, dx) in steps.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(idx) * 0.05) {
                withAnimation(.easeInOut(duration: 0.05)) {
                    shakeX = dx
                }
            }
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            AppTheme.pageBackground(store.isDark).ignoresSafeArea()

            // Seamless top atmospheric radial glow behind status bar & hero
            RadialGradient(
                colors: store.isDark
                    ? [AppTheme.brand.opacity(0.20), Color(red: 139 / 255, green: 92 / 255, blue: 246 / 255).opacity(0.07), .clear]
                    : [AppTheme.brand.opacity(0.11), Color(red: 124 / 255, green: 58 / 255, blue: 237 / 255).opacity(0.04), .clear],
                center: UnitPoint(x: 0.5, y: 0.12),
                startRadius: 10,
                endRadius: 320
            )
            .frame(height: 380)
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)

            GeometryReader { geo in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        Spacer(minLength: 24)

                        // Brand Hero (breathing concentric rings matching onboarding)
                        VStack(spacing: 12) {
                            ZStack {
                                Circle()
                                    .fill(AppTheme.brand.opacity(0.12))
                                    .frame(width: 92, height: 92)
                                    .scaleEffect(pulseOn ? 1.08 : 0.95)
                                    .opacity(pulseOn ? 0.36 : 0.92)
                                    .animation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true), value: pulseOn)
                                Circle()
                                    .fill(AppTheme.brand.opacity(0.16))
                                    .frame(width: 70, height: 70)
                                Circle()
                                    .fill(AppTheme.brandGradient)
                                    .frame(width: 54, height: 54)
                                    .shadow(color: AppTheme.brand.opacity(0.34), radius: 14, y: 7)
                                    .overlay(
                                        SuoxiaBrandShieldLockIcon(color: .white)
                                            .frame(width: 26, height: 26)
                                    )
                            }
                            .frame(width: 96, height: 96)

                            VStack(spacing: 6) {
                                Text(t("锁匣 · SecureVault"))
                                    .font(.system(size: 21, weight: .bold))
                                Text(t("保险库已锁定，验证身份以继续"))
                                    .font(.system(size: 13))
                                    .foregroundColor(.primary.opacity(0.56))
                                    .multilineTextAlignment(.center)
                            }
                        }
                        .padding(.bottom, 26)

                        // Minimalist Floating Vault Card
                        VStack(spacing: 0) {
                            if unlockMode == .biometric, bioButtonLabel != nil {
                                Button {
                                    store.unlockWithBiometrics(
                                        onFallback: { unlockMode = hasGesture ? .gesture : .password },
                                        onKeyUnavailable: { unlockMode = .password }
                                    )
                                } label: {
                                    VStack(spacing: 14) {
                                        ZStack {
                                            Circle()
                                                .fill(AppTheme.brand.opacity(store.isDark ? 0.10 : 0.06))
                                                .frame(width: 90, height: 90)
                                            Circle()
                                                .fill(AppTheme.brand.opacity(0.14))
                                                .frame(width: 74, height: 74)
                                                .overlay(
                                                    Image(systemName: bioIconName)
                                                        .font(.system(size: 34, weight: .medium))
                                                        .foregroundColor(AppTheme.brand)
                                                        .offset(y: deviceBiometryType == .touchID ? 0 : (scanOn ? 3 : -3))
                                                        .opacity(deviceBiometryType == .touchID ? 1 : (scanOn ? 1 : 0.72))
                                                        .animation(
                                                            deviceBiometryType == .touchID
                                                                ? nil
                                                                : .easeInOut(duration: 1.5).repeatForever(autoreverses: true),
                                                            value: scanOn
                                                        )
                                                )
                                        }
                                        VStack(spacing: 5) {
                                            Text(store.bioAuthenticating ? t("正在验证...") : bioPrimaryLabel)
                                                .font(.system(size: 15, weight: .semibold))
                                                .foregroundColor(AppTheme.brand)
                                            Text(bioSubLabel)
                                                .font(.system(size: 12))
                                                .foregroundColor(.primary.opacity(0.5))
                                        }
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                }
                                .buttonStyle(.plain)
                                .disabled(store.bioAuthenticating)

                                HStack(spacing: 10) {
                                    if hasGesture {
                                        switchPill(t("手势密码")) {
                                            unlockMode = .gesture
                                        }
                                    }
                                    switchPill(t("主密码")) {
                                        unlockMode = .password
                                    }
                                }
                                .padding(.top, 16)
                            } else if unlockMode == .gesture && hasGesture {
                                GesturePadView { pattern in
                                    Task {
                                        switch await store.unlockWithGestureAsync(pattern) {
                                        case .unlocked:
                                            break
                                        case .keyUnavailable:
                                            unlockMode = .password
                                        case .lockedOut:
                                            unlockMode = .password
                                        case .wrongPattern:
                                            if store.recordGestureFailure() {
                                                unlockMode = .password
                                                store.showToast(t("手势连续错误过多，请使用主密码解锁"), warn: true)
                                            }
                                        }
                                    }
                                }

                                HStack(spacing: 10) {
                                    if let bioLabel = bioButtonLabel {
                                        switchPill(bioLabel) {
                                            unlockMode = .biometric
                                            store.unlockWithBiometrics(
                                                onFallback: { unlockMode = hasGesture ? .gesture : .password },
                                                onKeyUnavailable: { unlockMode = .password }
                                            )
                                        }
                                    }
                                    switchPill(t("主密码")) {
                                        unlockMode = .password
                                    }
                                }
                                .padding(.top, 16)
                            } else {
                                VStack(spacing: 12) {
                                    HStack(spacing: 10) {
                                        Image(systemName: "key")
                                            .font(.system(size: 15))
                                            .foregroundColor(
                                                !pwdError.isEmpty
                                                    ? dangerColor
                                                    : (pwd.isEmpty ? .primary.opacity(0.38) : AppTheme.brand)
                                            )
                                        ZStack(alignment: .leading) {
                                            if pwd.isEmpty {
                                                Text(t("输入主密码"))
                                                    .font(.system(size: 15))
                                                    .foregroundColor(.primary.opacity(0.4))
                                                    .allowsHitTesting(false)
                                            }
                                            if revealed {
                                                TextField("", text: $pwd)
                                                    .font(.system(size: 15))
                                                    .textInputAutocapitalization(.never)
                                                    .autocorrectionDisabled(true)
                                                    .submitLabel(.go)
                                                    .onSubmit { submitMasterPassword() }
                                                    .onChange(of: pwd) { _ in
                                                        if !pwdError.isEmpty { pwdError = "" }
                                                    }
                                            } else {
                                                SecureField("", text: $pwd)
                                                    .font(.system(size: 15))
                                                    .textInputAutocapitalization(.never)
                                                    .autocorrectionDisabled(true)
                                                    .submitLabel(.go)
                                                    .onSubmit { submitMasterPassword() }
                                                    .onChange(of: pwd) { _ in
                                                        if !pwdError.isEmpty { pwdError = "" }
                                                    }
                                            }
                                        }
                                        Button {
                                            revealed.toggle()
                                        } label: {
                                            Image(systemName: revealed ? "eye.slash" : "eye")
                                                .font(.system(size: 16))
                                                .foregroundColor(.primary.opacity(0.45))
                                                .frame(width: 28, height: 28)
                                        }
                                    }
                                    .padding(.horizontal, 14)
                                    .frame(height: 50)
                                    .background(softInputBackground)
                                    .cornerRadius(14)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14)
                                            .stroke(
                                                !pwdError.isEmpty
                                                    ? dangerColor
                                                    : (pwd.isEmpty ? Color.clear : AppTheme.brand),
                                                lineWidth: 1.5
                                            )
                                    )
                                    .offset(x: shakeX)

                                    if !pwdError.isEmpty {
                                        Text(pwdError)
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundColor(dangerColor)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(.leading, 4)
                                    }

                                    let canUnlock = !store.isBusy && !pwd.isEmpty
                                    let showActiveBg = !pwd.isEmpty
                                    Button {
                                        submitMasterPassword()
                                    } label: {
                                        HStack(spacing: 8) {
                                            if store.isBusy {
                                                ProgressView().tint(.white)
                                            }
                                            Text(store.isBusy ? t("解锁中...") : t("解锁"))
                                                .font(.system(size: 15, weight: .semibold))
                                        }
                                        .foregroundColor(showActiveBg ? .white : softBtnForeground)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 50)
                                        .background(
                                            Group {
                                                if showActiveBg {
                                                    AppTheme.brandGradient
                                                } else {
                                                    softBtnBackground
                                                }
                                            }
                                        )
                                        .cornerRadius(14)
                                        .shadow(
                                            color: showActiveBg ? AppTheme.brand.opacity(0.32) : .clear,
                                            radius: 12,
                                            y: 6
                                        )
                                    }
                                    .disabled(!canUnlock)

                                    if bioButtonLabel != nil || hasGesture {
                                        HStack(spacing: 10) {
                                            if let bioLabel = bioButtonLabel {
                                                switchPill(bioLabel) {
                                                    unlockMode = .biometric
                                                    store.unlockWithBiometrics(
                                                        onFallback: { unlockMode = hasGesture ? .gesture : .password },
                                                        onKeyUnavailable: { unlockMode = .password }
                                                    )
                                                }
                                            }
                                            if hasGesture {
                                                switchPill(t("手势密码")) {
                                                    unlockMode = .gesture
                                                }
                                            }
                                        }
                                        .padding(.top, 6)
                                    }
                                }
                            }
                        }
                        .padding(20)
                        .background(AppTheme.cardBackground(store.isDark))
                        .cornerRadius(24)
                        .animation(.easeOut(duration: 0.2), value: unlockMode)
                        .overlay(
                            RoundedRectangle(cornerRadius: 24)
                                .stroke(
                                    store.isDark ? Color.white.opacity(0.10) : Color(red: 15 / 255, green: 23 / 255, blue: 42 / 255).opacity(0.06),
                                    lineWidth: 1
                                )
                        )
                        .shadow(
                            color: store.isDark ? Color.black.opacity(0.45) : Color(red: 15 / 255, green: 23 / 255, blue: 42 / 255).opacity(0.08),
                            radius: 20,
                            y: 10
                        )
                        .padding(.horizontal, 22)

                        Spacer(minLength: 48)

                        HStack(spacing: 5) {
                            Image(systemName: "checkmark.shield")
                                .font(.system(size: 11))
                                .foregroundColor(.primary.opacity(0.45))
                            Text(t("本地数据已加密保护"))
                                .font(.system(size: 11))
                                .foregroundColor(.primary.opacity(0.5))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(pillBackground)
                        .clipShape(Capsule())
                        .padding(.bottom, 18)
                    }
                    .frame(minHeight: geo.size.height)
                }
            }
        }
        .onAppear {
            pulseOn = true
            scanOn = true
            guard !didInitMode else { return }
            didInitMode = true
            let shouldAutoBio = !store.suppressNextAutoBio
            store.suppressNextAutoBio = false
            if bioButtonLabel != nil {
                unlockMode = .biometric
                if shouldAutoBio {
                    if scenePhase == .active {
                        triggerAutoBiometricsIfActive()
                    } else {
                        pendingAutoBio = true
                    }
                }
            } else if hasGesture {
                unlockMode = .gesture
            } else {
                unlockMode = .password
            }
        }
        .onChange(of: scenePhase) { newPhase in
            if newPhase == .active && pendingAutoBio {
                pendingAutoBio = false
                triggerAutoBiometricsIfActive()
            }
        }
    }

    private func triggerAutoBiometricsIfActive() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
            if scenePhase == .active && store.screen == .unlock && unlockMode == .biometric {
                store.unlockWithBiometrics(
                    onFallback: { unlockMode = hasGesture ? .gesture : .password },
                    onKeyUnavailable: { unlockMode = .password }
                )
            }
        }
    }
}

// MARK: - Gesture Setup Sheet

struct GestureSetupSheet: View {
    @ObservedObject var store: VaultStore
    @Environment(\.dismiss) private var dismiss

    @State private var isEdit = false
    @State private var verifiedOld = true
    @State private var useMasterPwd = false
    @State private var pwdInput = ""
    @State private var firstPattern = ""
    @State private var mismatchHint = false

    private var promptTitle: String {
        if !verifiedOld {
            return t("请绘制原手势密码")
        }
        if !firstPattern.isEmpty {
            return t("请再绘制一次以确认")
        }
        if mismatchHint {
            return t("两次图案不一致，请重新绘制")
        }
        return isEdit ? t("绘制新解锁图案（至少 4 个点）") : t("绘制解锁图案")
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetTopHeader(
                leftTitle: t("取消"),
                onLeft: { dismiss() },
                title: isEdit ? t("修改手势密码") : t("设置手势密码"),
                isDark: store.isDark
            )
            .svSheetMeasurePart()

            if !verifiedOld && useMasterPwd {
                VStack(spacing: 16) {
                    Text(t("验证主密码以修改手势密码"))
                        .font(.system(size: 15, weight: .bold))

                    FormTextFieldBox(
                        label: t("当前主密码"),
                        placeholder: t("输入当前主密码"),
                        text: $pwdInput,
                        isDark: store.isDark,
                        isSecure: true,
                        showEyeToggle: true,
                        submitLabel: .done,
                        onSubmit: {
                            guard !store.isBusy else { return }
                            if pwdInput.isEmpty {
                                store.showToast(t("请输入当前主密码"), warn: true)
                                return
                            }
                            let input = pwdInput
                            Task {
                                if await store.verifyMasterPassword(input) {
                                    pwdInput = ""
                                    useMasterPwd = false
                                    verifiedOld = true
                                } else {
                                    store.showToast(t("当前主密码不正确"), warn: true)
                                }
                            }
                        }
                    )

                    Button {
                        if pwdInput.isEmpty {
                            store.showToast(t("请输入当前主密码"), warn: true)
                            return
                        }
                        let input = pwdInput
                        Task {
                            if await store.verifyMasterPassword(input) {
                                pwdInput = ""
                                useMasterPwd = false
                                verifiedOld = true
                            } else {
                                store.showToast(t("当前主密码不正确"), warn: true)
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if store.isBusy {
                                ProgressView().tint(.white)
                            }
                            Text(t("验证"))
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(AppTheme.brand)
                        .cornerRadius(12)
                    }
                    .disabled(store.isBusy)

                    Button(t("返回绘制原手势")) {
                        useMasterPwd = false
                        pwdInput = ""
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(AppTheme.brand)
                }
                .padding(24)
                .svSheetMeasurePart()
            } else {
                VStack(spacing: 20) {
                    VStack(spacing: 6) {
                        Text(promptTitle)
                            .font(.system(size: 16, weight: .bold))
                        if verifiedOld {
                            Text(t("至少连接 4 个圆点，连续画错 5 次将切回主密码"))
                                .font(.system(size: 12))
                                .foregroundColor(.primary.opacity(0.55))
                                .multilineTextAlignment(.center)
                        }
                    }

                    GesturePadView { pat in
                        if !verifiedOld {
                            if store.isGestureLockedOut {
                                store.showToast(t("手势错误次数过多，请改用主密码验证"), warn: true)
                                useMasterPwd = true
                                return
                            }
                            Task {
                                if await store.verifyGesturePatternAsync(pat) {
                                    store.resetGestureFailCount()
                                    verifiedOld = true
                                } else {
                                    if store.recordGestureFailure() {
                                        store.showToast(t("手势错误次数过多，请改用主密码验证"), warn: true)
                                        useMasterPwd = true
                                    } else {
                                        store.showToast(t("原手势密码不正确，请重试"), warn: true)
                                    }
                                }
                            }
                            return
                        }
                        if pat.count < 4 {
                            store.showToast(t("至少连接 4 个点"), warn: true)
                            return
                        }
                        if firstPattern.isEmpty {
                            if isEdit {
                                Task {
                                    if await store.verifyGesturePatternAsync(pat) {
                                        store.showToast(t("新图案不能与原手势密码相同"), warn: true)
                                    } else {
                                        mismatchHint = false
                                        firstPattern = pat
                                    }
                                }
                                return
                            }
                            mismatchHint = false
                            firstPattern = pat
                        } else if pat != firstPattern {
                            firstPattern = ""
                            mismatchHint = true
                            store.showToast(t("两次绘制不一致"), warn: true)
                        } else {
                            store.setGesturePattern(pat)
                            store.gestureOn = true
                            store.saveMeta()
                            store.showToast(isEdit ? t("手势密码已更新") : t("手势密码已设置"))
                            dismiss()
                        }
                    }

                    if !verifiedOld {
                        Button(t("忘记手势密码？使用主密码验证")) {
                            useMasterPwd = true
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(AppTheme.brand)
                    }
                }
                .padding(24)
                .svSheetMeasurePart()
            }
        }
        .onAppear {
            isEdit = store.gestureOn && store.gesturePattern.count >= 4
            verifiedOld = !isEdit
            useMasterPwd = false
            pwdInput = ""
            firstPattern = ""
            mismatchHint = false
        }
        .background(AppTheme.pageBackground(store.isDark).ignoresSafeArea())
        .svToastOverlay(store: store)
        .interactiveDismissDisabled(true)
    }
}

// MARK: - Verify Master Password Sheet (Before Enabling Biometrics)

struct VerifyMasterPasswordSheet: View {
    @ObservedObject var store: VaultStore
    var allowGestureVerify: Bool = false
    var isDisableLock: Bool = false
    let onVerified: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var pwd = ""
    @State private var useGesture = false

    var body: some View {
        VStack(spacing: 16) {
            Text(useGesture ? t("验证手势密码") : t("验证主密码"))
                .font(.system(size: 15, weight: .bold))
                .padding(.top, 20)

            Text(
                useGesture
                    ? t("绘制当前手势图案以确认身份")
                    : (isDisableLock ? t("关闭应用锁前需先验证身份") : t("请先验证当前身份以继续"))
            )
                .font(.system(size: 12))
                .foregroundColor(.primary.opacity(0.6))
                .multilineTextAlignment(.center)

            if useGesture {
                GesturePadView { pattern in
                    Task {
                        if await store.verifyGesturePatternAsync(pattern) {
                            store.resetGestureFailCount()
                            onVerified()
                            dismiss()
                        } else {
                            if store.recordGestureFailure() {
                                useGesture = false
                                store.showToast(t("手势错误次数过多，请改用主密码验证"), warn: true)
                            } else {
                                store.showToast(t("手势图案错误，请重试"), warn: true)
                            }
                        }
                    }
                }

                HStack(spacing: 20) {
                    Button(t("取消")) {
                        dismiss()
                    }
                    .font(.system(size: 13))
                    .foregroundColor(.primary.opacity(0.6))

                    Button(t("改用主密码验证")) {
                        useGesture = false
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(AppTheme.brand)
                }
                .padding(.bottom, 16)
            } else {
                FormTextFieldBox(
                    label: t("当前主密码"),
                    placeholder: t("输入当前主密码"),
                    text: $pwd,
                    isDark: store.isDark,
                    isSecure: true,
                    showEyeToggle: true,
                    submitLabel: .done,
                    onSubmit: {
                        guard !store.isBusy else { return }
                        if pwd.isEmpty {
                            store.showToast(t("请输入当前主密码"), warn: true)
                            return
                        }
                        let input = pwd
                        Task {
                            if await store.verifyMasterPassword(input) {
                                onVerified()
                                dismiss()
                            } else {
                                store.showToast(t("当前主密码不正确"), warn: true)
                            }
                        }
                    }
                )

                HStack(spacing: 10) {
                    Button {
                        dismiss()
                    } label: {
                        Text(t("取消"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.primary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(AppTheme.subtleBackground(store.isDark))
                            .cornerRadius(12)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppTheme.borderColor(store.isDark), lineWidth: 0.8))
                    }
                    .disabled(store.isBusy)

                    Button {
                        if pwd.isEmpty {
                            store.showToast(t("请输入当前主密码"), warn: true)
                            return
                        }
                        let input = pwd
                        Task {
                            if await store.verifyMasterPassword(input) {
                                onVerified()
                                dismiss()
                            } else {
                                store.showToast(t("当前主密码不正确"), warn: true)
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if store.isBusy {
                                ProgressView().tint(.white)
                            }
                            Text(isDisableLock ? t("确认关闭") : t("确认验证"))
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(AppTheme.brand)
                        .cornerRadius(12)
                    }
                    .disabled(store.isBusy)
                }
                .padding(.bottom, 16)
            }
        }
        .padding(.horizontal, 20)
        .svSheetMeasurePart()
        .onAppear {
            useGesture = allowGestureVerify && store.gestureOn && !store.gesturePattern.isEmpty && !store.isGestureLockedOut
        }
        .background(AppTheme.pageBackground(store.isDark).ignoresSafeArea())
        .svToastOverlay(store: store)
    }
}
