import SwiftUI

struct CredentialDetailView: View {
    @ObservedObject var store: VaultStore
    let itemId: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var showSecret = false
    @State private var revealedHistoryIndices: Set<Int> = []
    @State private var showEditSheet = false
    @State private var showMoreSheet = false
    @State private var showTrashConfirm = false
    @State private var largeTypePassword: String? = nil

    private var item: VaultItem? {
        store.items.first { $0.id == itemId }
    }

    var body: some View {
        Group {
            if let it = item {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        // Header Card
                        HStack(spacing: 12) {
                            ItemAvatarView(item: it)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(it.title)
                                        .font(.system(size: 16, weight: .bold))
                                        .lineLimit(1)
                                    Text(it.type.label)
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundColor(AppTheme.brand)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(AppTheme.brand.opacity(0.1))
                                        .clipShape(Capsule())
                                        .fixedSize()
                                }
                                Text("\(VaultHelpers.displayFolderName(it.folder)) · \(AppI18n.isChinese ? "更新于 " : "Updated ")\(VaultHelpers.displayUpdatedAt(it.updatedAt))")
                                    .font(.system(size: 12))
                                    .foregroundColor(.primary.opacity(0.55))
                                if !it.expiresAt.isEmpty {
                                    let expBadge = VaultHelpers.expiryBadge(for: it.expiresAt)
                                    let expCol: Color = expBadge.show ? (expBadge.expired ? AppTheme.danger : AppTheme.amber) : .secondary
                                    let expText: String = expBadge.show
                                        ? "\(expBadge.label) · \(it.expiresAt)"
                                        : (AppI18n.isChinese ? "到期：\(it.expiresAt)" : "Expires: \(it.expiresAt)")
                                    Text(expText)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundColor(expCol)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(expBadge.show ? expCol.opacity(0.13) : AppTheme.subtleBackground(store.isDark))
                                        .clipShape(Capsule())
                                        .padding(.top, 2)
                                }
                            }
                            Spacer()
                            Button {
                                store.toggleFavorite(id: it.id)
                            } label: {
                                Image(systemName: it.isFavorite ? "star.fill" : "star")
                                    .font(.system(size: 18))
                                    .foregroundColor(it.isFavorite ? Color(red: 251 / 255, green: 191 / 255, blue: 36 / 255) : .primary.opacity(0.35))
                                    .frame(width: 36, height: 36)
                            }
                        }
                        .padding(16)
                        .background(AppTheme.cardBackground(store.isDark))
                        .cornerRadius(16)
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(AppTheme.borderColor(store.isDark), lineWidth: 0.8))

                        // Type-Specific Content
                        switch it.type {
                        case .login:
                            loginCard(it)
                        case .card:
                            cardDetails(it)
                        case .note:
                            noteCard(it)
                        case .identity:
                            identityCard(it)
                        }

                        // Live 2FA
                        if !it.otpSecret.isEmpty {
                            liveTotpCard(secret: it.otpSecret)
                        }

                        // Notes (for non-note types)
                        if it.type != .note && !it.notes.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(t("备注"))
                                        .font(.system(size: 12))
                                        .foregroundColor(.primary.opacity(0.55))
                                    Spacer()
                                    Button(t("复制")) {
                                        KeychainAndBiometrics.copySensitive(it.notes)
                                        store.showToast(t("已复制备忘"))
                                    }
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(AppTheme.brand)
                                }
                                Text(it.notes)
                                    .font(.system(size: 14))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(16)
                            .background(AppTheme.cardBackground(store.isDark))
                            .cornerRadius(16)
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(AppTheme.borderColor(store.isDark), lineWidth: 0.8))
                        }

                        // Custom Fields Card
                        if !it.customFields.isEmpty {
                            VStack(spacing: 0) {
                                HStack {
                                    Text(t("自定义字段"))
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(.primary.opacity(0.6))
                                    Spacer()
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)

                                ForEach(it.customFields.keys.sorted(), id: \.self) { cfKey in
                                    let cfVal = it.customFields[cfKey] ?? ""
                                    InsetDivider(isDark: store.isDark)
                                    HStack(spacing: 8) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(cfKey)
                                                .font(.system(size: 12))
                                                .foregroundColor(.primary.opacity(0.55))
                                            Text(cfVal.isEmpty ? "-" : cfVal)
                                                .font(.system(size: 14, weight: .medium))
                                                .lineLimit(2)
                                        }
                                        Spacer()
                                        if !cfVal.isEmpty {
                                            Button(t("复制")) {
                                                KeychainAndBiometrics.copySensitive(cfVal)
                                                store.showToast(t("已复制"))
                                            }
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(AppTheme.brand)
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 12)
                                }
                            }
                            .background(AppTheme.cardBackground(store.isDark))
                            .cornerRadius(16)
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(AppTheme.borderColor(store.isDark), lineWidth: 0.8))
                        }

                        // Password History
                        if !it.passwordHistory.isEmpty {
                            VStack(spacing: 0) {
                                HStack {
                                    Text(t("历史密码"))
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(.primary.opacity(0.6))
                                    Spacer()
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)

                                ForEach(Array(it.passwordHistory.enumerated()), id: \.offset) { idx, hist in
                                    let isRevealed = revealedHistoryIndices.contains(idx)
                                    InsetDivider(isDark: store.isDark)
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            if isRevealed {
                                                ColorizedPasswordText(password: hist.password, fontSize: 13, isDark: store.isDark)
                                            } else {
                                                Text("••••••••••••")
                                                    .font(.system(size: 14, design: .monospaced))
                                            }
                                            Text(VaultHelpers.displayUpdatedAt(hist.changedAt))
                                                .font(.system(size: 11))
                                                .foregroundColor(.primary.opacity(0.5))
                                        }
                                        Spacer()
                                        HStack(spacing: 10) {
                                            Button {
                                                if isRevealed {
                                                    revealedHistoryIndices.remove(idx)
                                                } else {
                                                    revealedHistoryIndices.insert(idx)
                                                }
                                            } label: {
                                                Image(systemName: isRevealed ? "eye.slash" : "eye")
                                                    .font(.system(size: 14))
                                                    .foregroundColor(.primary.opacity(0.6))
                                                    .frame(width: 28, height: 28)
                                            }
                                            Button(t("复制")) {
                                                KeychainAndBiometrics.copySensitive(hist.password)
                                                store.showToast(t("已复制密码"))
                                            }
                                            Button(t("恢复")) {
                                                revealedHistoryIndices.removeAll()
                                                store.restorePasswordHistory(itemId: it.id, oldPassword: hist.password)
                                            }
                                        }
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(AppTheme.brand)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 12)
                                }
                            }
                            .background(AppTheme.cardBackground(store.isDark))
                            .cornerRadius(16)
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(AppTheme.borderColor(store.isDark), lineWidth: 0.8))
                        }
                    }
                    .padding(16)
                }
                .background(AppTheme.pageBackground(store.isDark).ignoresSafeArea())
                .navigationBarHidden(false)
                .navigationTitle(it.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItemGroup(placement: .navigationBarTrailing) {
                        Button(t("编辑")) {
                            showEditSheet = true
                        }
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(AppTheme.brand)

                        Button {
                            showMoreSheet = true
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .font(.system(size: 16))
                                .foregroundColor(AppTheme.brand)
                        }
                    }
                }
                .confirmationDialog(it.title, isPresented: $showMoreSheet, titleVisibility: .visible) {
                    Button(it.isFavorite ? t("取消收藏") : t("加入收藏")) {
                        store.toggleFavorite(id: it.id)
                    }
                    Button(t("移入回收站"), role: .destructive) {
                        showTrashConfirm = true
                    }
                    Button(t("取消"), role: .cancel) {}
                }
                .alert(
                    AppI18n.isChinese ? "将「\(it.title)」移入回收站？" : "Move \"\(it.title)\" to Trash?",
                    isPresented: $showTrashConfirm
                ) {
                    Button(t("取消"), role: .cancel) {}
                    Button(t("确认移入"), role: .destructive) {
                        store.moveToTrash(id: it.id)
                        dismiss()
                    }
                } message: {
                    Text(t("移入后该凭证将从列表隐藏，30 天内可在回收站随时恢复。"))
                }
                .sheet(isPresented: $showEditSheet) {
                    CredentialEditSheet(store: store, editItem: it)
                        .svSheetPresentation(.large)
                }
                .fullScreenCover(isPresented: Binding(
                    get: { largeTypePassword != nil },
                    set: { if !$0 { largeTypePassword = nil } }
                )) {
                    ZStack {
                        Color.black.ignoresSafeArea()
                        VStack(spacing: 28) {
                            Spacer()
                            if let p = largeTypePassword {
                                ColorizedPasswordText(password: p, fontSize: 28, isDark: true)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 24)
                            }
                            HStack(spacing: 16) {
                                HStack(spacing: 5) {
                                    Circle().fill(Color.white).frame(width: 7, height: 7)
                                    Text(t("字母")).font(.system(size: 12)).foregroundColor(.white.opacity(0.75))
                                }
                                HStack(spacing: 5) {
                                    Circle().fill(Color(red: 56 / 255, green: 189 / 255, blue: 248 / 255)).frame(width: 7, height: 7)
                                    Text(t("数字")).font(.system(size: 12)).foregroundColor(.white.opacity(0.75))
                                }
                                HStack(spacing: 5) {
                                    Circle().fill(Color(red: 251 / 255, green: 191 / 255, blue: 36 / 255)).frame(width: 7, height: 7)
                                    Text(t("符号")).font(.system(size: 12)).foregroundColor(.white.opacity(0.75))
                                }
                            }
                            Spacer()
                            HStack(spacing: 12) {
                                if let p = largeTypePassword {
                                    Button {
                                        KeychainAndBiometrics.copySensitive(p)
                                        store.showToast(t("已复制密码"))
                                    } label: {
                                        Text(t("复制密码"))
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 24)
                                            .padding(.vertical, 12)
                                            .background(AppTheme.brand)
                                            .clipShape(Capsule())
                                    }
                                }
                                Button {
                                    largeTypePassword = nil
                                } label: {
                                    Text(t("关闭"))
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 24)
                                        .padding(.vertical, 12)
                                        .background(Color.white.opacity(0.16))
                                        .clipShape(Capsule())
                                }
                            }
                            .padding(.bottom, 32)
                        }
                    }
                    .svToastOverlay(store: store)
                }
            } else {
                Color.clear.onAppear { dismiss() }
            }
        }
        .onAppear {
            store.isDetailPresented = true
        }
        .onDisappear {
            store.isDetailPresented = false
        }
    }

    @ViewBuilder
    private func loginCard(_ it: VaultItem) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(t("账号")).font(.system(size: 12)).foregroundColor(.primary.opacity(0.55))
                    Text(it.username.isEmpty ? "-" : it.username)
                        .font(.system(size: 14, weight: .medium))
                        .lineLimit(1)
                }
                Spacer()
                if !it.username.isEmpty {
                    Button(t("复制")) {
                        KeychainAndBiometrics.copySensitive(it.username)
                        store.showToast(t("已复制账号"))
                    }
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(AppTheme.subtleBackground(store.isDark))
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.borderColor(store.isDark), lineWidth: 0.8))
                }
            }
            .padding(16)

            InsetDivider(isDark: store.isDark)

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(t("密码")).font(.system(size: 12)).foregroundColor(.primary.opacity(0.55))
                    Spacer()
                    if !it.password.isEmpty {
                        HStack(spacing: 14) {
                            Button(t("大字查看")) {
                                largeTypePassword = it.password
                            }
                            Button {
                                showSecret.toggle()
                            } label: {
                                Image(systemName: showSecret ? "eye.slash" : "eye")
                                    .font(.system(size: 15))
                                    .foregroundColor(.primary.opacity(0.6))
                            }
                            Button(t("复制")) {
                                KeychainAndBiometrics.copySensitive(it.password)
                                store.showToast(t("已复制密码"))
                            }
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(AppTheme.brand)
                    }
                }

                Group {
                    if it.password.isEmpty {
                        Text("-")
                            .font(.system(size: 14, design: .monospaced))
                            .foregroundColor(.primary.opacity(0.45))
                    } else if showSecret {
                        ColorizedPasswordText(password: it.password, fontSize: 14, isDark: store.isDark)
                    } else {
                        Text("••••••••••••")
                            .font(.system(size: 14, design: .monospaced))
                            .foregroundColor(.primary.opacity(0.75))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(store.isDark ? Color(red: 15 / 255, green: 23 / 255, blue: 42 / 255) : AppTheme.subtleBackground(false))
                .cornerRadius(12)
            }
            .padding(16)

            if !it.url.isEmpty {
                InsetDivider(isDark: store.isDark)
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(t("网址")).font(.system(size: 12)).foregroundColor(.primary.opacity(0.55))
                        Text(it.url)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(AppTheme.brand)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button(t("打开")) {
                        let trimmed = it.url.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        let lower = trimmed.lowercased()
                        let raw: String
                        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
                            raw = trimmed
                        } else if trimmed.contains("://") {
                            store.showToast(t("无效的网址格式"), warn: true)
                            return
                        } else {
                            raw = "https://\(trimmed)"
                        }
                        if let url = URL(string: raw) {
                            openURL(url)
                        } else {
                            store.showToast(t("无效的网址格式"), warn: true)
                        }
                    }
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(AppTheme.subtleBackground(store.isDark))
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.borderColor(store.isDark), lineWidth: 0.8))
                }
                .padding(16)
            }
        }
        .background(AppTheme.cardBackground(store.isDark))
        .cornerRadius(16)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(AppTheme.borderColor(store.isDark), lineWidth: 0.8))
    }

    @ViewBuilder
    private func cardDetails(_ it: VaultItem) -> some View {
        VStack(spacing: 0) {
            if !it.cardName.isEmpty {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(t("持卡人")).font(.system(size: 12)).foregroundColor(.primary.opacity(0.55))
                        Text(it.cardName).font(.system(size: 14, weight: .medium))
                    }
                    Spacer()
                    Button(t("复制")) {
                        KeychainAndBiometrics.copySensitive(it.cardName)
                        store.showToast(t("已复制"))
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(AppTheme.brand)
                }
                .padding(16)
                InsetDivider(isDark: store.isDark)
            }

            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(t("卡号")).font(.system(size: 12)).foregroundColor(.primary.opacity(0.55))
                    Text(it.cardNumber.isEmpty ? "-" : it.cardNumber)
                        .font(.system(size: 14, weight: .semibold, design: .monospaced))
                }
                Spacer()
                if !it.cardNumber.isEmpty {
                    Button(t("复制")) {
                        KeychainAndBiometrics.copySensitive(it.cardNumber)
                        store.showToast(t("已复制卡号"))
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(AppTheme.brand)
                }
            }
            .padding(16)

            InsetDivider(isDark: store.isDark)

            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(t("有效期")).font(.system(size: 12)).foregroundColor(.primary.opacity(0.55))
                        Text(it.cardExpiry.isEmpty ? "-" : it.cardExpiry)
                            .font(.system(size: 14, weight: .semibold, design: .monospaced))
                    }
                    Spacer()
                    if !it.cardExpiry.isEmpty {
                        Button(t("复制")) {
                            KeychainAndBiometrics.copySensitive(it.cardExpiry)
                            store.showToast(t("已复制有效期"))
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(AppTheme.brand)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(t("安全码 CVV")).font(.system(size: 12)).foregroundColor(.primary.opacity(0.55))
                        Text(showSecret ? (it.cardCvv.isEmpty ? "-" : it.cardCvv) : "•••")
                            .font(.system(size: 14, weight: .semibold, design: .monospaced))
                    }
                    Spacer()
                    Button {
                        showSecret.toggle()
                    } label: {
                        Image(systemName: showSecret ? "eye.slash" : "eye")
                            .font(.system(size: 15))
                            .foregroundColor(.primary.opacity(0.6))
                    }
                    if !it.cardCvv.isEmpty {
                        Button(t("复制")) {
                            KeychainAndBiometrics.copySensitive(it.cardCvv)
                            store.showToast(t("已复制安全码"))
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(AppTheme.brand)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
        }
        .background(AppTheme.cardBackground(store.isDark))
        .cornerRadius(16)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(AppTheme.borderColor(store.isDark), lineWidth: 0.8))
    }

    @ViewBuilder
    private func noteCard(_ it: VaultItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(t("加密备忘正文")).font(.system(size: 12)).foregroundColor(.primary.opacity(0.55))
                Spacer()
                HStack(spacing: 14) {
                    Button {
                        showSecret.toggle()
                    } label: {
                        Image(systemName: showSecret ? "eye.slash" : "eye")
                            .font(.system(size: 15))
                            .foregroundColor(.primary.opacity(0.6))
                    }
                    if !it.notes.isEmpty {
                        Button(t("复制")) {
                            KeychainAndBiometrics.copySensitive(it.notes)
                            store.showToast(t("已复制备忘"))
                        }
                    }
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(AppTheme.brand)
            }
            Text(showSecret ? (it.notes.isEmpty ? t("无内容") : it.notes) : "••••••••••••••••••••")
                .font(.system(size: 14))
                .lineSpacing(4)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background(AppTheme.cardBackground(store.isDark))
        .cornerRadius(16)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(AppTheme.borderColor(store.isDark), lineWidth: 0.8))
    }

    @ViewBuilder
    private func identityCard(_ it: VaultItem) -> some View {
        let rows: [(String, String)] = [
            (t("姓名"), it.identityName),
            (t("邮箱"), it.identityEmail),
            (t("手机号"), it.identityPhone),
            (t("地址 / 证件信息"), it.identityAddress)
        ].filter { !$0.1.isEmpty }

        VStack(spacing: 0) {
            if rows.isEmpty {
                Text(t("暂无身份详情"))
                    .font(.system(size: 12))
                    .foregroundColor(.primary.opacity(0.55))
                    .padding(18)
                    .frame(maxWidth: .infinity)
            } else {
                ForEach(Array(rows.enumerated()), id: \.offset) { idx, pair in
                    if idx > 0 { InsetDivider(isDark: store.isDark) }
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(pair.0).font(.system(size: 12)).foregroundColor(.primary.opacity(0.55))
                            Text(pair.1).font(.system(size: 14, weight: .medium))
                        }
                        Spacer()
                        Button(t("复制")) {
                            KeychainAndBiometrics.copySensitive(pair.1)
                            store.showToast(t("已复制"))
                        }
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(AppTheme.subtleBackground(store.isDark))
                        .cornerRadius(8)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.borderColor(store.isDark), lineWidth: 0.8))
                    }
                    .padding(16)
                }
            }
        }
        .background(AppTheme.cardBackground(store.isDark))
        .cornerRadius(16)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(AppTheme.borderColor(store.isDark), lineWidth: 0.8))
    }

    private func liveTotpCard(secret: String) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let res = (try? SecureVaultCore.generateTotp(secret: secret)) ?? (code: "------", remaining: 30, period: 30)
            let urgent = res.remaining <= 5
            let progress = max(0, min(1, Double(res.remaining) / Double(max(1, res.period))))
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(t("两步动态验证码"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(AppTheme.brand)
                    Text(VaultHelpers.formatTotpCode(res.code))
                        .font(.system(size: 24, weight: .bold, design: .monospaced))
                        .foregroundColor(urgent ? AppTheme.danger : .primary)
                }
                Spacer()
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .stroke((urgent ? AppTheme.danger : AppTheme.brand).opacity(0.18), lineWidth: 2.5)
                        Circle()
                            .trim(from: 0, to: progress)
                            .stroke(urgent ? AppTheme.danger : AppTheme.brand, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text("\(res.remaining)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(urgent ? AppTheme.danger : AppTheme.brand)
                    }
                    .frame(width: 36, height: 36)
                    Button(t("复制")) {
                        guard !res.code.hasPrefix("-") else {
                            store.showToast(t("密钥无效"), warn: true)
                            return
                        }
                        KeychainAndBiometrics.copySensitive(res.code)
                        store.showToast(t("已复制验证码"))
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(AppTheme.brand)
                    .cornerRadius(12)
                }
            }
            .padding(16)
            .background(AppTheme.cardBackground(store.isDark))
            .cornerRadius(16)
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(AppTheme.borderColor(store.isDark), lineWidth: 0.8))
        }
    }
}

// MARK: - New / Edit Credential Sheet

private struct CustomFieldDraft: Identifiable {
    let id = UUID()
    var key: String
    var value: String
}

private enum ActiveEditSubSheet: Identifiable {
    case quickGen, qrScanner

    var id: Int {
        switch self {
        case .quickGen: return 0
        case .qrScanner: return 1
        }
    }
}

struct CredentialEditSheet: View {
    @ObservedObject var store: VaultStore
    let editItem: VaultItem?
    @Environment(\.dismiss) private var dismiss

    @Namespace private var typeSegmentNS

    @State private var itemType: ItemType = .login
    @State private var title = ""
    @State private var folder = VaultHelpers.defaultFolderKey
    @State private var username = ""
    @State private var password = ""
    @State private var url = ""
    @State private var otpSecret = ""
    @State private var cardName = ""
    @State private var cardNumber = ""
    @State private var cardExpiry = ""
    @State private var cardCvv = ""
    @State private var identityName = ""
    @State private var identityEmail = ""
    @State private var identityPhone = ""
    @State private var identityAddress = ""
    @State private var notes = ""
    @State private var expiresAt = ""
    @State private var showDatePicker = false
    @State private var pickerDate = Date()
    @State private var customRows: [CustomFieldDraft] = []

    @State private var activeSubSheet: ActiveEditSubSheet? = nil
    @State private var didInit: Bool = false

    private var allFolderChoices: [String] {
        [VaultHelpers.defaultFolderKey] + store.folders.map { $0.name }
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetTopHeader(
                leftTitle: t("取消"),
                onLeft: { dismiss() },
                title: editItem != nil ? t("编辑凭证") : t("新建凭证"),
                isDark: store.isDark
            ) {
                Button {
                    save()
                } label: {
                    Text(t("保存"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(AppTheme.brand)
                }
            }

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    // Segmented Control with sliding thumb (~180ms)
                    HStack(spacing: 0) {
                        ForEach(ItemType.allCases, id: \.self) { type in
                            let selected = itemType == type
                            Button {
                                withAnimation(.easeOut(duration: 0.18)) {
                                    itemType = type
                                }
                            } label: {
                                Text(type.label)
                                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                    .foregroundColor(
                                        selected
                                            ? (store.isDark ? .white : AppTheme.brand)
                                            : .primary.opacity(0.6)
                                    )
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 30)
                                    .background {
                                        if selected {
                                            RoundedRectangle(cornerRadius: 9)
                                                .fill(store.isDark ? Color(red: 51 / 255, green: 65 / 255, blue: 85 / 255) : Color.white)
                                                .shadow(color: Color.black.opacity(0.08), radius: 2, y: 1)
                                                .matchedGeometryEffect(id: "editTypeThumb", in: typeSegmentNS)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(4)
                    .background(store.isDark ? Color(red: 30 / 255, green: 41 / 255, blue: 59 / 255).opacity(0.9) : Color.black.opacity(0.06))
                    .cornerRadius(12)

                    // Title
                    FormTextFieldBox(
                        label: t("标题 *"),
                        placeholder: itemType.titlePlaceholder,
                        text: $title,
                        isDark: store.isDark
                    )

                    // Folder Chips
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 5) {
                            Image(systemName: "folder")
                                .font(.system(size: 11))
                            Text(t("存放文件夹"))
                                .font(.system(size: 11))
                        }
                        .foregroundColor(.primary.opacity(0.6))
                        .padding(.horizontal, 4)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(allFolderChoices, id: \.self) { f in
                                    let on = folder == f
                                    Button {
                                        folder = f
                                    } label: {
                                        Text(VaultHelpers.displayFolderName(f))
                                            .font(.system(size: 12, weight: on ? .semibold : .medium))
                                            .foregroundColor(on ? AppTheme.brand : .primary.opacity(0.75))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(on ? AppTheme.brand.opacity(0.1) : AppTheme.cardBackground(store.isDark))
                                            .cornerRadius(8)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 8)
                                                    .stroke(on ? AppTheme.brand.opacity(0.4) : AppTheme.borderColor(store.isDark), lineWidth: 0.8)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    // Dynamic Type Fields (in-place switch, no divider lines)
                    VStack(spacing: 12) {
                        switch itemType {
                        case .login:
                            FormTextFieldBox(
                                label: t("账号 / 邮箱"),
                                placeholder: t("输入登录账号或邮箱"),
                                text: $username,
                                isDark: store.isDark,
                                keyboardType: .emailAddress
                            )
                            FormTextFieldBox(
                                label: t("密码"),
                                placeholder: t("输入登录密码"),
                                text: $password,
                                isDark: store.isDark,
                                isSecure: true,
                                initiallyRevealed: editItem == nil,
                                isMonospace: true,
                                showEyeToggle: true,
                                trailingLabelText: t("生成强密码"),
                                trailingAction: { activeSubSheet = .quickGen }
                            )
                            FormTextFieldBox(
                                label: t("网址 / 域名（可选）"),
                                placeholder: "https://...",
                                text: $url,
                                isDark: store.isDark,
                                keyboardType: .URL
                            )
                            FormTextFieldBox(
                                label: t("两步验证密钥（可选）"),
                                placeholder: t("输入或扫码填入动态密钥"),
                                text: $otpSecret,
                                isDark: store.isDark,
                                isMonospace: true,
                                trailingLabelText: t("相机扫码"),
                                trailingAction: { activeSubSheet = .qrScanner }
                            )

                        case .card:
                            FormTextFieldBox(
                                label: t("持卡人姓名"),
                                placeholder: t("卡片上的姓名拼音或中文"),
                                text: $cardName,
                                isDark: store.isDark
                            )
                            FormTextFieldBox(
                                label: t("卡号 *"),
                                placeholder: t("输入银行卡号"),
                                text: $cardNumber,
                                isDark: store.isDark,
                                isMonospace: true,
                                keyboardType: .numbersAndPunctuation
                            )
                            HStack(spacing: 10) {
                                FormTextFieldBox(
                                    label: t("有效期"),
                                    placeholder: "MM/YY",
                                    text: $cardExpiry,
                                    isDark: store.isDark,
                                    isMonospace: true
                                )
                                FormTextFieldBox(
                                    label: t("安全码 CVV"),
                                    placeholder: t("3-4 位数字"),
                                    text: $cardCvv,
                                    isDark: store.isDark,
                                    isSecure: true,
                                    initiallyRevealed: editItem == nil,
                                    isMonospace: true,
                                    showEyeToggle: true,
                                    keyboardType: .numberPad
                                )
                            }

                        case .note:
                            FormTextAreaBox(
                                label: t("加密备忘正文 *"),
                                placeholder: t("输入需要加密保存的文本、助记信息或密钥片段..."),
                                text: $notes,
                                isDark: store.isDark,
                                minHeight: 190
                            )

                        case .identity:
                            FormTextFieldBox(
                                label: t("姓名"),
                                placeholder: t("真实姓名或常用昵称"),
                                text: $identityName,
                                isDark: store.isDark
                            )
                            FormTextFieldBox(
                                label: t("邮箱"),
                                placeholder: "name@example.com",
                                text: $identityEmail,
                                isDark: store.isDark,
                                keyboardType: .emailAddress
                            )
                            FormTextFieldBox(
                                label: t("手机号"),
                                placeholder: t("手机号码"),
                                text: $identityPhone,
                                isDark: store.isDark,
                                isMonospace: true,
                                keyboardType: .phonePad
                            )
                            FormTextFieldBox(
                                label: t("地址 / 证件信息"),
                                placeholder: t("居住地址、身份证号或密保问题"),
                                text: $identityAddress,
                                isDark: store.isDark
                            )
                        }
                    }

                    // Expiry Date Picker (Optional)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(t("到期提醒（可选）"))
                            .font(.system(size: 12))
                            .foregroundColor(.primary.opacity(0.6))
                            .padding(.horizontal, 4)

                        HStack {
                            Button {
                                if let parsed = VaultHelpers.parseDateYMD(expiresAt) {
                                    pickerDate = parsed
                                } else {
                                    pickerDate = Date()
                                }
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    showDatePicker.toggle()
                                }
                            } label: {
                                HStack {
                                    Text(expiresAt.isEmpty ? t("选择到期日期") : expiresAt)
                                        .font(expiresAt.isEmpty ? .system(size: 14) : .system(size: 14, design: .monospaced))
                                        .foregroundColor(expiresAt.isEmpty ? .primary.opacity(0.4) : .primary)
                                    Spacer()
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if !expiresAt.isEmpty {
                                Button {
                                    expiresAt = ""
                                    showDatePicker = false
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 15))
                                        .foregroundColor(.primary.opacity(0.35))
                                        .padding(6)
                                }
                                .buttonStyle(.plain)
                            } else {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(.primary.opacity(0.35))
                            }
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 46)
                        .background(AppTheme.cardBackground(store.isDark))
                        .cornerRadius(12)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppTheme.borderColor(store.isDark), lineWidth: 0.8))

                        if showDatePicker {
                            DatePicker(
                                "",
                                selection: Binding(
                                    get: { pickerDate },
                                    set: { newDate in
                                        pickerDate = newDate
                                        expiresAt = VaultHelpers.formatDateYMD(newDate)
                                    }
                                ),
                                displayedComponents: .date
                            )
                            .datePickerStyle(.graphical)
                            .tint(AppTheme.brand)
                            .padding(8)
                            .background(AppTheme.cardBackground(store.isDark))
                            .cornerRadius(14)
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.borderColor(store.isDark), lineWidth: 0.8))
                        }
                    }

                    // Custom Fields (Optional)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(t("自定义字段（可选）"))
                                .font(.system(size: 12))
                                .foregroundColor(.primary.opacity(0.6))
                            Spacer()
                            if !customRows.isEmpty {
                                Button(t("+ 添加字段")) {
                                    customRows.append(CustomFieldDraft(key: "", value: ""))
                                }
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(AppTheme.brand)
                            }
                        }
                        .padding(.horizontal, 4)

                        if customRows.isEmpty {
                            Button {
                                customRows.append(CustomFieldDraft(key: "", value: ""))
                            } label: {
                                Text(t("+ 添加自定义字段"))
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(AppTheme.brand)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 44)
                                    .background(AppTheme.cardBackground(store.isDark))
                                    .cornerRadius(12)
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppTheme.borderColor(store.isDark), lineWidth: 0.8))
                            }
                            .buttonStyle(.plain)
                        } else {
                            ForEach($customRows) { $row in
                                HStack(spacing: 8) {
                                    TextField(t("字段名"), text: $row.key)
                                        .font(.system(size: 14))
                                        .padding(.horizontal, 12)
                                        .frame(height: 44)
                                        .frame(maxWidth: .infinity)
                                        .background(AppTheme.cardBackground(store.isDark))
                                        .cornerRadius(12)
                                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppTheme.borderColor(store.isDark), lineWidth: 0.8))

                                    TextField(t("字段值"), text: $row.value)
                                        .font(.system(size: 14))
                                        .padding(.horizontal, 12)
                                        .frame(height: 44)
                                        .frame(maxWidth: .infinity)
                                        .background(AppTheme.cardBackground(store.isDark))
                                        .cornerRadius(12)
                                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppTheme.borderColor(store.isDark), lineWidth: 0.8))

                                    Button {
                                        customRows.removeAll { $0.id == row.id }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 16))
                                            .foregroundColor(.primary.opacity(0.35))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    if itemType != .note {
                        FormTextAreaBox(
                            label: t("备注（可选）"),
                            placeholder: t("补充安全提示或恢复说明..."),
                            text: $notes,
                            isDark: store.isDark,
                            minHeight: 68
                        )
                    }
                }
                .padding(16)
            }
        }
        .background(AppTheme.pageBackground(store.isDark).ignoresSafeArea())
        .svToastOverlay(store: store)
        .onAppear {
            guard !didInit else { return }
            didInit = true
            if let it = editItem {
                itemType = it.type
                title = it.title
                folder = VaultHelpers.normalizeFolderName(it.folder)
                username = it.username
                password = it.password
                url = it.url
                otpSecret = it.otpSecret
                cardName = it.cardName
                cardNumber = it.cardNumber
                cardExpiry = it.cardExpiry
                cardCvv = it.cardCvv
                identityName = it.identityName
                identityEmail = it.identityEmail
                identityPhone = it.identityPhone
                identityAddress = it.identityAddress
                notes = it.notes
                expiresAt = it.expiresAt
                customRows = it.customFields.keys.sorted().map { k in
                    CustomFieldDraft(key: k, value: it.customFields[k] ?? "")
                }
            } else {
                folder = store.activeFolder != VaultHelpers.allFoldersKey
                    ? VaultHelpers.normalizeFolderName(store.activeFolder)
                    : VaultHelpers.defaultFolderKey
            }
        }
        .sheet(item: $activeSubSheet) { sub in
            switch sub {
            case .quickGen:
                QuickGenSheet(isDark: store.isDark) { generated in
                    password = generated
                    store.showToast(t("已填入生成的随机密码"))
                }
                .svSheetPresentation(.fitContent())
            case .qrScanner:
                QrScannerModal(isDark: store.isDark) { scanned in
                    if let parsed = try? SecureVaultCore.parseOtpauthUri(scanned) {
                        otpSecret = parsed.secret
                        store.showToast(t("已识别并填入验证密钥"))
                    } else {
                        store.showToast(t("二维码格式不支持"), warn: true)
                    }
                }
            }
        }
    }

    private func save() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            store.showToast(t("请填写标题"), warn: true)
            return
        }
        if itemType == .login
            && username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && password.isEmpty
            && url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && otpSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            store.showToast(t("请至少填写账号、密码、网址或两步验证密钥中的一项"), warn: true)
            return
        }
        if itemType == .card && cardNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            store.showToast(t("请填写卡号"), warn: true)
            return
        }
        if itemType == .note && notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            store.showToast(t("请填写备忘内容"), warn: true)
            return
        }
        if itemType == .identity
            && identityName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && identityEmail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && identityPhone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && identityAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            store.showToast(t("请至少填写一项身份信息"), warn: true)
            return
        }
        var cleanOtp = itemType == .login ? otpSecret.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        if !cleanOtp.isEmpty {
            let lowerOtp = cleanOtp.lowercased()
            if lowerOtp.hasPrefix("otpauth://") || lowerOtp.hasPrefix("steam://") {
                guard let parsed = try? SecureVaultCore.parseOtpauthUri(cleanOtp), !parsed.secret.isEmpty else {
                    store.showToast(t("验证密钥格式无效"), warn: true)
                    return
                }
                cleanOtp = parsed.secret
            }
            guard (try? SecureVaultCore.generateTotp(secret: cleanOtp)) != nil else {
                store.showToast(t("验证密钥格式无效"), warn: true)
                return
            }
        }
        var customDict: [String: String] = [:]
        for row in customRows {
            let k = row.key.trimmingCharacters(in: .whitespacesAndNewlines)
            let v = row.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if k.isEmpty && v.isEmpty { continue }
            if k.isEmpty || v.isEmpty {
                store.showToast(t("请完整填写自定义字段的名称和值"), warn: true)
                return
            }
            if customDict[k] != nil {
                store.showToast(t("自定义字段名称不能重复"), warn: true)
                return
            }
            customDict[k] = v
        }
        let item = VaultItem(
            id: editItem?.id ?? UUID().uuidString,
            type: itemType,
            title: trimmedTitle,
            folder: folder,
            username: username,
            password: password,
            url: url,
            cardName: cardName,
            cardNumber: cardNumber,
            cardExpiry: cardExpiry,
            cardCvv: cardCvv,
            identityName: identityName,
            identityEmail: identityEmail,
            identityPhone: identityPhone,
            identityAddress: identityAddress,
            notes: notes,
            otpSecret: cleanOtp,
            passwordHistory: editItem?.passwordHistory ?? [],
            deletedAt: editItem?.deletedAt,
            updatedAt: VaultHelpers.currentUpdatedAtString(),
            strength: VaultHelpers.computePasswordStrength(password),
            isFavorite: editItem?.isFavorite ?? false,
            expiresAt: expiresAt.trimmingCharacters(in: .whitespacesAndNewlines),
            customFields: customDict,
            rawJSON: editItem?.rawJSON ?? [:]
        )
        store.saveItem(item)
        dismiss()
    }
}

// MARK: - Quick Password Generator Sheet

struct QuickGenSheet: View {
    let isDark: Bool
    let onUse: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var pwd = ""

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text(t("快速生成密码"))
                    .font(.system(size: 15, weight: .bold))
                Spacer()
                Button(t("换一个")) {
                    regenerate()
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(AppTheme.brand)
            }
            .padding(.top, 16)

            ColorizedPasswordText(password: pwd, fontSize: 16, isDark: isDark)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(isDark ? Color(red: 15 / 255, green: 23 / 255, blue: 42 / 255) : AppTheme.subtleBackground(false))
                .cornerRadius(16)
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(AppTheme.borderColor(isDark), lineWidth: 0.8)
                )

            Button {
                onUse(pwd)
                dismiss()
            } label: {
                Text(t("使用此密码"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(AppTheme.brand)
                    .cornerRadius(14)
            }
            .padding(.bottom, 16)
        }
        .padding(.horizontal, 20)
        .svSheetMeasurePart()
        .background(AppTheme.pageBackground(isDark).ignoresSafeArea())
        .onAppear {
            if pwd.isEmpty { regenerate() }
        }
    }

    private func regenerate() {
        pwd = (try? SecureVaultCore.generatePassword(
            length: 18, upper: true, lower: true, numbers: true, symbols: true, excludeAmbiguous: true
        )) ?? ""
    }
}

// MARK: - QR Scanner Wrapper

struct QrScannerModal: View {
    let isDark: Bool
    let onResult: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var torchOn = false
    @State private var showPhotoPicker = false
    @State private var pendingPhotoResult: String? = nil
    @State private var scanHint: String? = nil

    var body: some View {
        ZStack {
            QrScannerView(
                torchOn: $torchOn,
                onScanned: { code in
                    torchOn = false
                    onResult(code)
                    dismiss()
                },
                onCancel: {
                    torchOn = false
                    dismiss()
                }
            )
            .ignoresSafeArea()

            // Viewfinder dim overlay with clear rounded cutout
            GeometryReader { geo in
                let boxSize = min(geo.size.width - 72, 250)
                ZStack {
                    Color.black.opacity(0.45)
                        .ignoresSafeArea()
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .frame(width: boxSize, height: boxSize)
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Color.white.opacity(0.85), lineWidth: 2)
                        .frame(width: boxSize, height: boxSize)
                )
            }
            .allowsHitTesting(false)

            VStack {
                HStack {
                    Spacer()
                    Button {
                        torchOn = false
                        dismiss()
                    } label: {
                        Text(t("取消"))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(Color.black.opacity(0.6))
                            .clipShape(Capsule())
                    }
                }
                .padding(.top, 16)
                .padding(.horizontal, 16)

                Spacer()

                if let hint = scanHint {
                    Text(hint)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.black.opacity(0.72))
                        .clipShape(Capsule())
                        .padding(.bottom, 10)
                } else {
                    Text(t("将两步验证二维码放入框内"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white.opacity(0.88))
                        .padding(.bottom, 10)
                }

                HStack(spacing: 36) {
                    Button {
                        torchOn.toggle()
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: torchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                                .font(.system(size: 20))
                                .foregroundColor(torchOn ? Color(red: 251 / 255, green: 191 / 255, blue: 36 / 255) : .white)
                                .frame(width: 52, height: 52)
                                .background(Color.black.opacity(0.55))
                                .clipShape(Circle())
                            Text(t("手电筒"))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.white.opacity(0.9))
                        }
                    }

                    Button {
                        torchOn = false
                        showPhotoPicker = true
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: "photo.on.rectangle")
                                .font(.system(size: 20))
                                .foregroundColor(.white)
                                .frame(width: 52, height: 52)
                                .background(Color.black.opacity(0.55))
                                .clipShape(Circle())
                            Text(t("相册"))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.white.opacity(0.9))
                        }
                    }
                }
                .padding(.bottom, 36)
            }
        }
        .sheet(isPresented: $showPhotoPicker, onDismiss: {
            if let code = pendingPhotoResult, !code.isEmpty {
                pendingPhotoResult = nil
                onResult(code)
                dismiss()
            }
        }) {
            QrPhotoPicker { detected in
                if let code = detected, !code.isEmpty {
                    pendingPhotoResult = code
                } else {
                    scanHint = t("未在图片中识别到二维码")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                        scanHint = nil
                    }
                }
            }
        }
    }
}
