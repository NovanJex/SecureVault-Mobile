import SwiftUI

private enum ActiveTotpSheet: Identifiable {
    case add
    case edit(StandaloneTotp)

    var id: String {
        switch self {
        case .add: return "add"
        case .edit(let tk): return "edit_\(tk.id)"
        }
    }
}

struct TotpListView: View {
    @ObservedObject var store: VaultStore
    @State private var activeTotpSheet: ActiveTotpSheet? = nil
    @State private var deleteTarget: StandaloneTotp? = nil

    private var filteredTokens: [StandaloneTotp] {
        let q = store.totpSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return store.standaloneTotps }
        return store.standaloneTotps.filter {
            $0.issuer.lowercased().contains(q) || $0.account.lowercased().contains(q)
        }
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(t("验证器"))
                            .font(.system(size: 22, weight: .bold))
                        Text(AppI18n.isChinese
                             ? "共 \(store.standaloneTotps.count) 个动态令牌"
                             : "\(store.standaloneTotps.count) tokens")
                            .font(.system(size: 12))
                            .foregroundColor(.primary.opacity(0.55))
                    }

                    SearchBarField(
                        placeholder: t("搜索令牌名称或备注账号"),
                        text: $store.totpSearch,
                        isDark: store.isDark
                    )
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 10)

                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    ScrollView(showsIndicators: false) {
                        if store.standaloneTotps.isEmpty {
                            VStack(spacing: 8) {
                                Text(t("暂无动态令牌"))
                                    .font(.system(size: 14, weight: .semibold))
                                Text(t("点击右下角 + 扫描二维码或输入密钥，添加两步验证码。"))
                                    .font(.system(size: 12))
                                    .foregroundColor(.primary.opacity(0.55))
                                    .multilineTextAlignment(.center)
                            }
                            .padding(.top, 64)
                            .padding(.horizontal, 28)
                        } else if filteredTokens.isEmpty {
                            Text(t("未找到匹配的令牌"))
                                .font(.system(size: 12))
                                .foregroundColor(.primary.opacity(0.5))
                                .padding(.top, 56)
                        } else {
                            LazyVStack(spacing: 10) {
                                ForEach(filteredTokens) { token in
                                    let res = (try? SecureVaultCore.generateTotp(secret: token.secret)) ?? (code: "------", remaining: 30, period: 30)
                                    let urgent = res.remaining <= 5
                                    let isSteam = token.secret.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("steam://")
                                    HStack(spacing: 12) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 6) {
                                                Text(token.issuer)
                                                    .font(.system(size: 14, weight: .semibold))
                                                    .lineLimit(1)
                                                if isSteam {
                                                    Text("Steam")
                                                        .font(.system(size: 9.5, weight: .medium))
                                                        .foregroundColor(AppTheme.brand)
                                                        .padding(.horizontal, 5)
                                                        .padding(.vertical, 1)
                                                        .background(AppTheme.brand.opacity(0.14))
                                                        .cornerRadius(4)
                                                        .fixedSize()
                                                }
                                            }
                                            Text(token.account.isEmpty ? t("动态令牌") : token.account)
                                                .font(.system(size: 12))
                                                .foregroundColor(.primary.opacity(0.55))
                                                .lineLimit(1)
                                            Text(VaultHelpers.formatTotpCode(res.code))
                                                .font(.system(size: 24, weight: .bold, design: .monospaced))
                                                .foregroundColor(urgent ? AppTheme.danger : AppTheme.brand)
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.8)
                                                .padding(.top, 2)
                                        }
                                        Spacer()
                                        HStack(spacing: 8) {
                                            ZStack {
                                                Circle()
                                                    .stroke(AppTheme.subtleBackground(store.isDark), lineWidth: 2.5)
                                                Circle()
                                                    .trim(from: 0, to: CGFloat(max(0, min(res.period, res.remaining))) / CGFloat(max(1, res.period)))
                                                    .stroke(urgent ? AppTheme.danger : AppTheme.brand, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                                    .rotationEffect(.degrees(-90))
                                                Text("\(res.remaining)s")
                                                    .font(.system(size: 11, weight: .bold).monospacedDigit())
                                                    .foregroundColor(urgent ? AppTheme.danger : AppTheme.brand)
                                            }
                                            .frame(width: 40, height: 40)
                                            Button {
                                                activeTotpSheet = .edit(token)
                                            } label: {
                                                Image(systemName: "pencil")
                                                    .font(.system(size: 15))
                                                    .foregroundColor(.primary.opacity(0.55))
                                                    .frame(width: 32, height: 32)
                                            }
                                            .buttonStyle(.plain)
                                            Button {
                                                deleteTarget = token
                                            } label: {
                                                Image(systemName: "trash")
                                                    .font(.system(size: 15))
                                                    .foregroundColor(AppTheme.danger.opacity(0.75))
                                                    .frame(width: 32, height: 32)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(16)
                                    .background(AppTheme.cardBackground(store.isDark))
                                    .cornerRadius(16)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 16)
                                            .stroke(AppTheme.borderColor(store.isDark), lineWidth: 0.8)
                                    )
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        guard !res.code.isEmpty && !res.code.hasPrefix("-") else {
                                            store.showToast(t("密钥无效"), warn: true)
                                            return
                                        }
                                        KeychainAndBiometrics.copySensitive(res.code)
                                        store.showToast(t("已复制验证码"))
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, store.navStyle == "floating" ? 148 : 84)
                        }
                    }
                }
            }
            .background(AppTheme.pageBackground(store.isDark).ignoresSafeArea())

            // Floating Action Button (+)
            Button {
                activeTotpSheet = .add
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 48, height: 48)
                    .background(AppTheme.brand)
                    .clipShape(Circle())
                    .shadow(color: AppTheme.brand.opacity(0.32), radius: 10, y: 4)
            }
            .padding(.trailing, 16)
            .padding(.bottom, store.navStyle == "floating" ? 84 : 16)
            .accessibilityLabel(t("添加动态令牌"))
        }
        .sheet(item: $activeTotpSheet) { sheet in
            switch sheet {
            case .add:
                AddTotpSheet(store: store)
                    .svSheetPresentation(.large)
            case .edit(let tk):
                AddTotpSheet(store: store, editToken: tk)
                    .svSheetPresentation(.large)
            }
        }
        .alert(
            deleteTarget.map { AppI18n.isChinese ? "移除「\($0.issuer)」？" : "Remove \"\($0.issuer)\"?" } ?? "",
            isPresented: Binding(
                get: { deleteTarget != nil },
                set: { if !$0 { deleteTarget = nil } }
            )
        ) {
            Button(t("取消"), role: .cancel) { deleteTarget = nil }
            Button(t("确认移除"), role: .destructive) {
                if let tk = deleteTarget {
                    store.deleteStandaloneTotp(id: tk.id)
                }
                deleteTarget = nil
            }
        } message: {
            Text(t("移除后将无法再通过此令牌生成两步验证码，请确认对应平台已解绑。"))
        }
    }
}

// MARK: - Add Standalone 2FA Sheet

struct AddTotpSheet: View {
    @ObservedObject var store: VaultStore
    let editToken: StandaloneTotp?
    @Environment(\.dismiss) private var dismiss

    @State private var issuer: String
    @State private var account: String
    @State private var secret: String
    @State private var showScanner = false
    @State private var shouldDismissAfterScan = false

    init(store: VaultStore, editToken: StandaloneTotp? = nil) {
        self.store = store
        self.editToken = editToken
        _issuer = State(initialValue: editToken?.issuer ?? "")
        _account = State(initialValue: editToken?.account ?? "")
        _secret = State(initialValue: editToken?.secret ?? "")
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetTopHeader(
                leftTitle: t("取消"),
                onLeft: { dismiss() },
                title: editToken != nil ? t("编辑动态令牌") : t("添加动态令牌"),
                isDark: store.isDark
            ) {
                Button {
                    let iss = issuer.trimmingCharacters(in: .whitespacesAndNewlines)
                    let sec = secret.trimmingCharacters(in: .whitespacesAndNewlines)
                    let ok: Bool
                    if let existing = editToken {
                        ok = store.updateStandaloneTotp(id: existing.id, issuer: iss, account: account, secret: sec)
                    } else {
                        ok = store.addStandaloneTotp(issuer: iss, account: account, secret: sec)
                    }
                    if ok {
                        dismiss()
                    }
                } label: {
                    Text(t("保存"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(AppTheme.brand)
                }
            }

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    // Gradient QR Scan Button (only when adding)
                    if editToken == nil {
                        Button {
                            showScanner = true
                        } label: {
                            HStack(spacing: 12) {
                                Circle()
                                    .fill(Color.white.opacity(0.18))
                                    .frame(width: 40, height: 40)
                                    .overlay(
                                        Image(systemName: "qrcode.viewfinder")
                                            .font(.system(size: 18, weight: .semibold))
                                            .foregroundColor(.white)
                                    )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t("扫描二维码快速添加"))
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.white)
                                Text(t("对准服务商二维码自动识别"))
                                    .font(.system(size: 12))
                                    .foregroundColor(.white.opacity(0.82))
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white.opacity(0.85))
                        }
                        .padding(16)
                        .background(AppTheme.brandGradient)
                        .cornerRadius(16)
                        .shadow(color: AppTheme.brand.opacity(0.22), radius: 8, y: 4)
                        }

                        // Divider
                        HStack(spacing: 12) {
                            Rectangle().fill(Color.primary.opacity(0.15)).frame(height: 0.5)
                            Text(t("手动输入密钥"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(.primary.opacity(0.5))
                            Rectangle().fill(Color.primary.opacity(0.15)).frame(height: 0.5)
                        }
                        .padding(.horizontal, 8)
                    }

                    VStack(spacing: 12) {
                        FormTextFieldBox(
                            label: t("服务 / 令牌名称 *"),
                            placeholder: t("例如：GitHub、Steam、Apple"),
                            text: $issuer,
                            isDark: store.isDark
                        )
                        FormTextFieldBox(
                            label: t("备注账号或说明（可选）"),
                            placeholder: t("例如：name@example.com"),
                            text: $account,
                            isDark: store.isDark,
                            keyboardType: .emailAddress
                        )
                        FormTextFieldBox(
                            label: t("动态密钥 *"),
                            placeholder: t("输入服务商提供的两步验证密钥"),
                            text: $secret,
                            isDark: store.isDark,
                            isMonospace: true
                        )
                    }

                    Text(t("适用于仅需动态验证码的场景；若需与账号密码绑定，可在「保险箱」内编辑配置。"))
                        .font(.system(size: 11))
                        .foregroundColor(.primary.opacity(0.5))
                        .lineSpacing(3)
                        .padding(.horizontal, 4)
                }
                .padding(16)
            }
        }
        .background(AppTheme.pageBackground(store.isDark).ignoresSafeArea())
        .svToastOverlay(store: store)
        .sheet(isPresented: $showScanner, onDismiss: {
            if shouldDismissAfterScan {
                shouldDismissAfterScan = false
                dismiss()
            }
        }) {
            QrScannerModal(isDark: store.isDark) { uri in
                if let parsed = try? SecureVaultCore.parseOtpauthUri(uri) {
                    if store.addStandaloneTotp(issuer: parsed.issuer, account: parsed.account, secret: parsed.secret, fromScan: true) {
                        shouldDismissAfterScan = true
                    }
                } else {
                    store.showToast(t("二维码格式不支持"), warn: true)
                }
            }
        }
    }
}

// MARK: - Password Generator View

struct GeneratorView: View {
    @ObservedObject var store: VaultStore

    @State private var mode: String = "random" // "random" | "bip39"
    @State private var length: Double = 18
    @State private var optUpper = true
    @State private var optLower = true
    @State private var optNum = true
    @State private var optSym = true
    @State private var optNoAmbiguous = true

    @State private var bipWords: Double = 5
    @State private var bipSep: String = "-"
    @State private var bipCap: Bool = true

    @State private var currentPwd: String = ""
    @State private var confirmClearHistory = false

    private var entropyBits: Double {
        if mode == "random" {
            var pool = 0
            if optUpper { pool += optNoAmbiguous ? 24 : 26 }
            if optLower { pool += optNoAmbiguous ? 25 : 26 }
            if optNum { pool += optNoAmbiguous ? 8 : 10 }
            if optSym { pool += 13 }
            guard pool > 1 else { return 0 }
            return Double(Int(length)) * log2(Double(pool))
        } else {
            return Double(Int(bipWords)) * 11.0
        }
    }

    private var strengthBadgeText: String {
        let bits = entropyBits
        if bits >= 75 { return t("密码强度：极强") }
        if bits >= 55 { return t("密码强度：高") }
        if bits >= 40 { return t("密码强度：中等") }
        return t("密码强度：弱")
    }

    private var strengthBadgeFg: Color {
        let bits = entropyBits
        if bits >= 75 { return Color(red: 110 / 255, green: 231 / 255, blue: 183 / 255) }
        if bits >= 55 { return Color(red: 125 / 255, green: 211 / 255, blue: 252 / 255) }
        if bits >= 40 { return Color(red: 252 / 255, green: 211 / 255, blue: 77 / 255) }
        return Color(red: 253 / 255, green: 164 / 255, blue: 175 / 255)
    }

    private var strengthBadgeBg: Color {
        let bits = entropyBits
        if bits >= 75 { return AppTheme.emerald.opacity(0.22) }
        if bits >= 55 { return Color(red: 14 / 255, green: 165 / 255, blue: 233 / 255).opacity(0.22) }
        if bits >= 40 { return Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255).opacity(0.22) }
        return Color(red: 244 / 255, green: 63 / 255, blue: 94 / 255).opacity(0.22)
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 16) {
                // Header + Mode Segmented Switcher
                HStack {
                    Text(t("生成器"))
                        .font(.system(size: 22, weight: .bold))
                    Spacer()
                    HStack(spacing: 2) {
                        modeButton(key: "random", label: t("随机密码"))
                        modeButton(key: "bip39", label: t("助记词"))
                    }
                    .padding(3)
                    .background(Color.primary.opacity(0.08))
                    .cornerRadius(12)
                }

                // Output Card
                VStack(alignment: .leading, spacing: 14) {
                    ColorizedPasswordText(password: currentPwd, fontSize: 16)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)

                    HStack {
                        Text(strengthBadgeText)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(strengthBadgeFg)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(strengthBadgeBg)
                            .clipShape(Capsule())

                        Spacer()

                        HStack(spacing: 8) {
                            Button {
                                regenerate()
                            } label: {
                                Text(t("换一个"))
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(Color(red: 30 / 255, green: 41 / 255, blue: 59 / 255))
                                    .cornerRadius(8)
                            }
                            Button {
                                guard !currentPwd.isEmpty else { return }
                                KeychainAndBiometrics.copySensitive(currentPwd)
                                store.recordGeneratedPassword(currentPwd, mode: mode)
                                store.showToast(t("已复制密码"))
                            } label: {
                                Text(t("复制"))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(AppTheme.brand)
                                    .cornerRadius(8)
                            }
                        }
                    }
                }
                .padding(16)
                .background(Color(red: 15 / 255, green: 23 / 255, blue: 42 / 255))
                .cornerRadius(16)
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(Color.white.opacity(0.08), lineWidth: 0.8)
                )

                // Controls Card
                VStack(spacing: 0) {
                    if mode == "random" {
                        VStack(spacing: 8) {
                            HStack {
                                Text(t("密码长度"))
                                    .font(.system(size: 14, weight: .medium))
                                Spacer()
                                Text("\(Int(length))")
                                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                                    .foregroundColor(AppTheme.brand)
                            }
                            Slider(value: $length, in: 8...48, step: 1)
                                .tint(AppTheme.brand)
                                .onChange(of: length) { _ in regenerate() }
                        }
                        .padding(16)

                        optionToggleRow(t("大写字母 (A-Z)"), isOn: charsetBinding($optUpper))
                        optionToggleRow(t("小写字母 (a-z)"), isOn: charsetBinding($optLower))
                        optionToggleRow(t("数字 (0-9)"), isOn: charsetBinding($optNum))
                        optionToggleRow(t("特殊符号 (!@#$%)"), isOn: charsetBinding($optSym))
                        optionToggleRow(t("排除易混淆字符 (0/O, 1/l/I)"), isOn: $optNoAmbiguous)
                    } else {
                        VStack(spacing: 8) {
                            HStack {
                                Text(t("助记词数量"))
                                    .font(.system(size: 14, weight: .medium))
                                Spacer()
                                Text(AppI18n.isChinese ? "\(Int(bipWords)) 词" : "\(Int(bipWords)) words")
                                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                                    .foregroundColor(AppTheme.brand)
                            }
                            Slider(value: $bipWords, in: 3...10, step: 1)
                                .tint(AppTheme.brand)
                                .onChange(of: bipWords) { _ in regenerate() }
                        }
                        .padding(16)

                        InsetDivider(isDark: store.isDark)

                        VStack(alignment: .leading, spacing: 8) {
                            Text(t("分隔符"))
                                .font(.system(size: 14))
                            HStack(spacing: 4) {
                                sepChip("-", t("连字符 -"))
                                sepChip("_", t("下划线 _"))
                                sepChip(".", t("点号 ."))
                                sepChip(" ", t("空格"))
                            }
                            .padding(4)
                            .background(AppTheme.subtleBackground(store.isDark))
                            .cornerRadius(12)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppTheme.borderColor(store.isDark), lineWidth: 0.8))
                        }
                        .padding(16)

                        optionToggleRow(t("单词首字母大写"), isOn: $bipCap)
                    }
                }
                .background(AppTheme.cardBackground(store.isDark))
                .cornerRadius(16)
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(AppTheme.borderColor(store.isDark), lineWidth: 0.8))

                // Recent History (isolated per mode, max 6 each)
                let currentHistory = store.genHistory(for: mode)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(t("最近生成"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.primary.opacity(0.6))
                        Spacer()
                        if !currentHistory.isEmpty {
                            Button {
                                confirmClearHistory = true
                            } label: {
                                Text(t("清空"))
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(AppTheme.danger)
                            }
                        }
                    }
                    .padding(.horizontal, 4)

                    VStack(spacing: 0) {
                        if currentHistory.isEmpty {
                            Text(t("暂无记录"))
                                .font(.system(size: 12))
                                .foregroundColor(.primary.opacity(0.45))
                                .frame(maxWidth: .infinity)
                                .padding(16)
                        } else {
                            ForEach(Array(currentHistory.enumerated()), id: \.offset) { idx, p in
                                if idx > 0 { InsetDivider(isDark: store.isDark) }
                                HStack(spacing: 10) {
                                    Text(p)
                                        .font(.system(size: 12, design: .monospaced))
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                    Spacer()
                                    Button(t("复制")) {
                                        KeychainAndBiometrics.copySensitive(p)
                                        store.showToast(t("已复制密码"))
                                    }
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(AppTheme.brand)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                            }
                        }
                    }
                    .background(AppTheme.cardBackground(store.isDark))
                    .cornerRadius(16)
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(AppTheme.borderColor(store.isDark), lineWidth: 0.8))
                }
            }
            .padding(16)
            .padding(.bottom, store.navStyle == "floating" ? 96 : 24)
        }
        .background(AppTheme.pageBackground(store.isDark).ignoresSafeArea())
        .onAppear {
            if currentPwd.isEmpty { regenerate() }
        }
        .alert(t("清空最近生成记录？"), isPresented: $confirmClearHistory) {
            Button(t("取消"), role: .cancel) {}
            Button(t("清空记录"), role: .destructive) {
                store.clearGenHistory(mode: mode)
            }
        } message: {
            Text(t("清空后将无法找回此前生成的临时密码，请确认重要密码已保存至保险箱。"))
        }
    }

    private func modeButton(key: String, label: String) -> some View {
        let on = mode == key
        return Button {
            guard mode != key else { return }
            mode = key
            regenerate()
        } label: {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(on ? (store.isDark ? .white : .primary) : .primary.opacity(0.65))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(on ? AppTheme.cardBackground(store.isDark) : Color.clear)
                .cornerRadius(9)
        }
        .buttonStyle(.plain)
    }

    private func charsetBinding(_ binding: Binding<Bool>) -> Binding<Bool> {
        Binding(
            get: { binding.wrappedValue },
            set: { next in
                if !next {
                    let activeCount = [optUpper, optLower, optNum, optSym].filter { $0 }.count
                    if activeCount <= 1 {
                        store.showToast(t("至少保留一种字符类型"), warn: true)
                        return
                    }
                }
                binding.wrappedValue = next
            }
        )
    }

    private func optionToggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        VStack(spacing: 0) {
            InsetDivider(isDark: store.isDark)
            Toggle(isOn: isOn) {
                Text(title)
                    .font(.system(size: 14))
            }
            .tint(AppTheme.brand)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .onChange(of: isOn.wrappedValue) { _ in regenerate() }
        }
    }

    private func sepChip(_ value: String, _ label: String) -> some View {
        let on = bipSep == value
        return Button {
            guard bipSep != value else { return }
            bipSep = value
            regenerate()
        } label: {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(on ? .white : .primary.opacity(0.7))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(on ? AppTheme.brand : Color.clear)
                .cornerRadius(8)
        }
        .buttonStyle(.plain)
    }

    private func regenerate() {
        if mode == "random" {
            currentPwd = (try? SecureVaultCore.generatePassword(
                length: Int(length),
                upper: optUpper,
                lower: optLower,
                numbers: optNum,
                symbols: optSym,
                excludeAmbiguous: optNoAmbiguous
            )) ?? ""
        } else {
            currentPwd = (try? SecureVaultCore.generateBip39(
                words: Int(bipWords),
                sep: bipSep,
                capitalize: bipCap
            )) ?? ""
        }
    }
}
