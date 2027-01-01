import Foundation
import SwiftUI

enum ToastLevel: Equatable {
    case success
    case warning
    case error
}

@MainActor
final class VaultStore: ObservableObject {
    // MARK: - Navigation & Core Data
    @Published var screen: AppScreen = .onboarding
    @Published var activeTab: HomeTab = .vault
    @Published var items: [VaultItem] = []
    @Published var folders: [VaultFolderRecord] = []
    @Published var standaloneTotps: [StandaloneTotp] = []

    // MARK: - Filters & Search
    @Published var activeCat: VaultCategory = .all
    @Published var activeFolder: String = VaultHelpers.allFoldersKey
    @Published var searchQuery: String = ""
    @Published var totpSearch: String = ""

    // MARK: - Security & Preferences
    @Published var requireUnlock: Bool = false
    @Published var bioFaceOn: Bool = false
    @Published var bioFingerOn: Bool = false
    @Published var bioAuthenticating: Bool = false
    @Published var gestureOn: Bool = false
    @Published var gesturePattern: String = ""
    @Published var gestureFailCount: Int = 0
    var isGestureLockedOut: Bool { gestureFailCount >= 5 }
    @Published var autoLock: AutoLockOption = .fiveMin
    @Published var privacyMask: Bool = true
    @Published var isDark: Bool = false
    @Published var themePref: String = "system"
    @Published var navStyle: String = "classic"
    @Published var isDetailPresented: Bool = false
    @Published var latestReleaseVersion: String = ""
    @Published var latestReleaseUrl: String = ""
    private var lastUpdateCheckAt: Double = 0
    private var updateCheckInFlight: Bool = false
    private var systemDark: Bool = false

    func currentAppVersion() -> String {
        let raw = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return raw.isEmpty ? "1.0.0" : raw
    }

    private func isRemoteVersionNewer(_ remoteRaw: String, _ localRaw: String) -> Bool {
        let cleanRemote = remoteRaw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            .split(separator: "-").first.map(String.init) ?? ""
        let cleanLocal = localRaw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            .split(separator: "-").first.map(String.init) ?? ""
        let rParts = cleanRemote.split(separator: ".").map { Int($0) ?? 0 }
        let lParts = cleanLocal.split(separator: ".").map { Int($0) ?? 0 }
        for idx in 0..<max(rParts.count, lParts.count) {
            let rv = idx < rParts.count ? rParts[idx] : 0
            let lv = idx < lParts.count ? lParts[idx] : 0
            if rv != lv { return rv > lv }
        }
        return false
    }

    func checkForUpdates(force: Bool = false) async -> (status: String, version: String, url: String)? {
        if updateCheckInFlight { return nil }
        let now = Date().timeIntervalSince1970
        let cooldownSec: Double = 24 * 60 * 60
        if !force && lastUpdateCheckAt > 0 && now - lastUpdateCheckAt < cooldownSec {
            return nil
        }
        updateCheckInFlight = true
        defer { updateCheckInFlight = false }
        let currentVersion = currentAppVersion()
        let fallbackUrl = "https://github.com/NovanJex/SecureVault-Mobile/releases"
        guard let url = URL(string: "https://api.github.com/repos/NovanJex/SecureVault-Mobile/releases/latest") else {
            return ("ERROR", "", fallbackUrl)
        }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("SecureVault-Mobile/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if code == 404 {
                latestReleaseVersion = ""
                latestReleaseUrl = ""
                lastUpdateCheckAt = Date().timeIntervalSince1970
                saveMeta()
                return ("UP_TO_DATE", "v\(currentVersion)", fallbackUrl)
            }
            guard (200...299).contains(code),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return ("ERROR", "", fallbackUrl)
            }
            let tag = ((obj["tag_name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let rawHtmlUrl = ((obj["html_url"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let htmlUrl = sanitizeReleaseUrl(rawHtmlUrl)
            if !tag.isEmpty && isRemoteVersionNewer(tag, currentVersion) {
                let displayVer = (tag.hasPrefix("v") || tag.hasPrefix("V")) ? tag : "v\(tag)"
                latestReleaseVersion = displayVer
                latestReleaseUrl = htmlUrl
                lastUpdateCheckAt = Date().timeIntervalSince1970
                saveMeta()
                return ("UPDATE", displayVer, htmlUrl)
            } else {
                latestReleaseVersion = ""
                latestReleaseUrl = ""
                lastUpdateCheckAt = Date().timeIntervalSince1970
                saveMeta()
                return ("UP_TO_DATE", tag, htmlUrl)
            }
        } catch {
            return ("ERROR", "", fallbackUrl)
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch themePref {
        case "dark": return .dark
        case "light": return .light
        default: return nil
        }
    }

    func updateSystemDark(_ dark: Bool) {
        systemDark = dark
        applyResolvedTheme()
    }

    func setThemePreference(_ pref: String) {
        themePref = pref
        applyResolvedTheme()
        saveMeta()
    }

    func setNavStylePreference(_ style: String) {
        navStyle = (style == "floating") ? "floating" : "classic"
        saveMeta()
    }

    private func applyResolvedTheme() {
        switch themePref {
        case "dark": isDark = true
        case "light": isDark = false
        default: isDark = systemDark
        }
    }

    // MARK: - WebDAV Sync State
    @Published var webdavConfigured: Bool = false
    @Published var webdavUrl: String = ""
    @Published var webdavUser: String = ""
    @Published var webdavHasSavedPass: Bool = false
    @Published var webdavAutoSync: Bool = true
    @Published var webdavLastSync: String = ""
    @Published var webdavSyncing: Bool = false
    @Published var isWebDavSheetOpen: Bool = false
    @Published var showWebdavConflictSheet: Bool = false
    @Published var pendingMergeConflicts: [MergeConflict] = []
    @Published var showRemotePasswordPrompt: Bool = false

    // MARK: - Busy State (Off-Main KDF / KDBX)
    @Published var isBusy: Bool = false

    // MARK: - Generator History per mode (max 6 each)
    @Published var genRandomHistory: [String] = []
    @Published var genBip39History: [String] = []

    // MARK: - Toast HUD
    @Published var toastMsg: String? = nil
    @Published var toastLevel: ToastLevel = .success

    // MARK: - Private Storage & Sync Internals
    let dataDir: String
    private var saltB64: String = ""
    private var masterKeyB64: String = ""
    private var kdfType: String = "argon2id"
    private var rawPayloadExtras: [String: Any] = [:]
    private var tombstones: [String: String] = [:]
    private var localDirty: Bool = false
    private var syncSnapshot: WebDavSyncSnapshot? = nil
    private var debounceUploadTask: Task<Void, Never>? = nil
    private var pendingRemoteDownload: WebDavDownload? = nil
    private var pendingWebdavPassForRemote: String? = nil
    private var pendingRemoteNeedsMerge: Bool = false
    private var pendingMergedJson: String = ""
    private var sessionEpoch: Int = 0
    private var lastKeychainSyncSig: String = ""
    private var lastBackgroundDate: Date? = nil
    private var toastToken: UUID = UUID()

    enum GestureUnlockResult {
        case unlocked
        case wrongPattern
        case keyUnavailable
        case lockedOut
    }

    private let keychainMasterKeyAccount = "suoxia.masterKey.v1"
    private let keychainBioMasterKeyAccount = "suoxia.masterKey.bio.v1"

    private func sanitizeReleaseUrl(_ raw: String) -> String {
        let fallback = "https://github.com/NovanJex/SecureVault-Mobile/releases"
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasPrefix("https://github.com/NovanJex/SecureVault-Mobile/") ? trimmed : fallback
    }

    init() {
        var docs = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        var dirValues = URLResourceValues()
        dirValues.isExcludedFromBackup = true
        try? docs.setResourceValues(dirValues)
        self.dataDir = docs.path
        loadInitialState()
    }

    private var metaURL: URL {
        URL(fileURLWithPath: dataDir).appendingPathComponent("suoxia_meta.json")
    }

    var hasVault: Bool {
        !saltB64.isEmpty
    }

    var activeItems: [VaultItem] {
        items.filter { $0.deletedAt == nil }
    }

    var trashedItems: [VaultItem] {
        items.filter { $0.deletedAt != nil }
    }

    var webdavHost: String {
        guard let url = URL(string: webdavUrl), let host = url.host else { return "" }
        return host
    }

    // MARK: - Toast

    private static let errorToastKeywords: [String] = [
        "失败", "不正确", "错误", "无效", "无法", "鉴权", "超时", "网络", "异常", "损坏", "不匹配",
        "failed", "error", "invalid", "incorrect", "unable", "denied", "corrupt",
    ]

    func showToast(_ msg: String, warn: Bool = false, error: Bool = false) {
        let token = UUID()
        toastToken = token
        let level: ToastLevel
        if error {
            level = .error
        } else if warn {
            let lower = msg.lowercased()
            let isErr = Self.errorToastKeywords.contains { lower.contains($0) }
            level = isErr ? .error : .warning
        } else {
            level = .success
        }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
            toastMsg = msg
            toastLevel = level
        }
        Task {
            try? await Task.sleep(nanoseconds: 2_300_000_000)
            if self.toastToken == token {
                withAnimation(.easeIn(duration: 0.18)) {
                    self.toastMsg = nil
                }
            }
        }
    }

    // MARK: - Initial Load & Meta

    private func loadInitialState() {
        guard let data = try? Data(contentsOf: metaURL),
              let meta = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (meta["hasVault"] as? Bool) == true else {
            screen = .onboarding
            return
        }
        saltB64 = (meta["saltB64"] as? String) ?? ""
        requireUnlock = (meta["requireUnlock"] as? Bool) ?? false
        bioFaceOn = (meta["bioFaceOn"] as? Bool) ?? false
        bioFingerOn = (meta["bioFingerOn"] as? Bool) ?? false
        gestureOn = (meta["gestureOn"] as? Bool) ?? false
        gesturePattern = (meta["gesturePattern"] as? String) ?? ""
        gestureFailCount = (meta["gestureFailCount"] as? Int) ?? 0
        var upgradedLegacyGesture = false
        if gesturePattern.count >= 4 && !KeychainAndBiometrics.isHashedGesturePattern(gesturePattern) {
            gesturePattern = KeychainAndBiometrics.hashGesturePattern(gesturePattern)
            upgradedLegacyGesture = true
        }
        if let rawLock = meta["autoLock"] as? String, let opt = AutoLockOption(rawValue: rawLock) {
            autoLock = opt
        } else {
            autoLock = .fiveMin
        }
        privacyMask = (meta["privacyMask"] as? Bool) ?? true
        if let savedPref = meta["themePref"] as? String, ["system", "light", "dark"].contains(savedPref) {
            themePref = savedPref
        } else if (meta["isDark"] as? Bool) == true {
            themePref = "dark"
        } else {
            themePref = "system"
        }
        applyResolvedTheme()
        navStyle = ((meta["navStyle"] as? String) == "floating") ? "floating" : "classic"
        lastUpdateCheckAt = (meta["lastUpdateCheckAt"] as? Double) ?? (meta["lastUpdateCheckAt"] as? NSNumber)?.doubleValue ?? 0
        let cachedVer = ((meta["latestReleaseVersion"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let cachedUrl = ((meta["latestReleaseUrl"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !cachedVer.isEmpty && isRemoteVersionNewer(cachedVer, currentAppVersion()) {
            latestReleaseVersion = cachedVer
            latestReleaseUrl = sanitizeReleaseUrl(cachedUrl)
        } else {
            latestReleaseVersion = ""
            latestReleaseUrl = ""
        }
        webdavAutoSync = (meta["webdavAutoSync"] as? Bool) ?? true
        webdavLastSync = (meta["webdavLastSync"] as? String) ?? ""
        localDirty = (meta["localDirty"] as? Bool) ?? false

        if let snapDict = meta["syncSnapshot"] as? [String: Any] {
            syncSnapshot = WebDavSyncSnapshot(
                etag: snapDict["etag"] as? String,
                lastModified: snapDict["lastModified"] as? String,
                size: (snapDict["size"] as? UInt64) ?? (snapDict["size"] as? NSNumber)?.uint64Value ?? 0
            )
        }

        loadWebDavConfigMetadata()

        // Migrate cached key from meta to Keychain if needed
        let legacyCachedKey = (meta["cachedKeyB64"] as? String) ?? ""
        let keychainKey = KeychainAndBiometrics.loadKeychainValue(account: keychainMasterKeyAccount) ?? ""
        let availableKey = !keychainKey.isEmpty ? keychainKey : legacyCachedKey

        if upgradedLegacyGesture || !legacyCachedKey.isEmpty {
            if keychainKey.isEmpty && !legacyCachedKey.isEmpty {
                KeychainAndBiometrics.saveKeychainValue(legacyCachedKey, account: keychainMasterKeyAccount)
            }
            saveMeta()
        }

        if !requireUnlock && !availableKey.isEmpty {
            masterKeyB64 = availableKey
            if decryptLocalVault() {
                screen = .home
                Task { await self.syncWebDavOnActive() }
            } else {
                screen = .unlock
            }
        } else {
            screen = .unlock
        }
    }

    private func loadWebDavConfigMetadata() {
        if let cfg = try? SecureVaultCore.getWebdavConfig(dataDir: dataDir) {
            webdavUrl = cfg.url
            webdavUser = cfg.username
            webdavHasSavedPass = !cfg.passwordEnc.isEmpty
            webdavConfigured = !cfg.url.isEmpty && !cfg.username.isEmpty && !cfg.passwordEnc.isEmpty
        } else {
            webdavConfigured = false
            webdavHasSavedPass = false
        }
    }

    func saveMeta() {
        var meta: [String: Any] = [
            "hasVault": !saltB64.isEmpty,
            "saltB64": saltB64,
            "requireUnlock": requireUnlock,
            "bioFaceOn": bioFaceOn,
            "bioFingerOn": bioFingerOn,
            "gestureOn": gestureOn,
            "gesturePattern": gesturePattern,
            "gestureFailCount": gestureFailCount,
            "autoLock": autoLock.rawValue,
            "privacyMask": privacyMask,
            "isDark": isDark,
            "themePref": themePref,
            "navStyle": navStyle,
            "lastUpdateCheckAt": lastUpdateCheckAt,
            "latestReleaseVersion": latestReleaseVersion,
            "latestReleaseUrl": latestReleaseUrl,
            "webdavConfigured": webdavConfigured,
            "webdavAutoSync": webdavAutoSync,
            "webdavLastSync": webdavLastSync,
            "localDirty": localDirty
        ]
        if let snap = syncSnapshot {
            var sDict: [String: Any] = ["size": snap.size]
            if let etag = snap.etag { sDict["etag"] = etag }
            if let lm = snap.lastModified { sDict["lastModified"] = lm }
            meta["syncSnapshot"] = sDict
        }

        let needsPlainKey = !requireUnlock || gestureOn
        let needsBioKey = requireUnlock && (bioFaceOn || bioFingerOn)
        let kcSig = "\(needsPlainKey)|\(needsBioKey)|\(masterKeyB64)"
        if kcSig != lastKeychainSyncSig {
            if !needsPlainKey && !needsBioKey {
                KeychainAndBiometrics.deleteKeychainValue(account: keychainMasterKeyAccount)
                KeychainAndBiometrics.deleteKeychainValue(account: keychainBioMasterKeyAccount)
                lastKeychainSyncSig = kcSig
            } else if !masterKeyB64.isEmpty {
                var bioSaved = false
                if needsBioKey {
                    bioSaved = KeychainAndBiometrics.saveBiometricKeychainValue(masterKeyB64, account: keychainBioMasterKeyAccount)
                } else {
                    KeychainAndBiometrics.deleteKeychainValue(account: keychainBioMasterKeyAccount)
                }
                if needsPlainKey || (needsBioKey && !bioSaved) {
                    if KeychainAndBiometrics.saveKeychainValue(masterKeyB64, account: keychainMasterKeyAccount) {
                        lastKeychainSyncSig = kcSig
                    }
                } else {
                    KeychainAndBiometrics.deleteKeychainValue(account: keychainMasterKeyAccount)
                    if bioSaved {
                        lastKeychainSyncSig = kcSig
                    }
                }
            }
        }

        do {
            let data = try JSONSerialization.data(withJSONObject: meta)
            try data.write(to: metaURL, options: .atomic)
            var excludedURL = metaURL
            var resourceValues = URLResourceValues()
            resourceValues.isExcludedFromBackup = true
            try? excludedURL.setResourceValues(resourceValues)
        } catch {
            showToast(t("保存本地配置失败，请检查存储空间"), warn: true)
        }
    }

    // MARK: - Scene Phase & Auto-Lock

    private var lastActivityDate = Date()
    var suppressNextAutoBio: Bool = false

    func recordUserActivity() {
        lastActivityDate = Date()
    }

    func checkForegroundIdleLock() {
        guard screen == .home, requireUnlock else { return }
        let limit = autoLock.seconds
        guard limit > 0 else { return }
        if Date().timeIntervalSince(lastActivityDate) >= limit {
            lockNow(showMessage: true, customMessage: t("已自动锁定"), suppressAutoBio: true)
        }
    }

    func handleScenePhaseChange(_ newPhase: ScenePhase) {
        switch newPhase {
        case .background:
            if screen == .home && requireUnlock && autoLock == .immediate {
                lockNow(showMessage: false, suppressAutoBio: false)
                lastBackgroundDate = nil
            } else {
                lastBackgroundDate = Date()
            }
        case .active:
            if screen == .home {
                if requireUnlock, let bg = lastBackgroundDate {
                    let elapsed = Date().timeIntervalSince(bg)
                    if elapsed >= autoLock.seconds {
                        lockNow(showMessage: false, suppressAutoBio: false)
                        lastBackgroundDate = nil
                        return
                    }
                }
                lastBackgroundDate = nil
                recordUserActivity()
                Task { await syncWebDavOnActive() }
            }
        default:
            break
        }
    }

    func lockNow(showMessage: Bool = true, customMessage: String? = nil, suppressAutoBio: Bool = true) {
        sessionEpoch += 1
        suppressNextAutoBio = suppressAutoBio
        isDetailPresented = false
        showWebdavConflictSheet = false
        pendingMergeConflicts = []
        pendingMergedJson = ""
        showRemotePasswordPrompt = false
        pendingRemoteDownload = nil
        pendingWebdavPassForRemote = nil
        pendingRemoteNeedsMerge = false
        debounceUploadTask?.cancel()
        masterKeyB64 = ""
        items = []
        folders = []
        standaloneTotps = []
        genRandomHistory = []
        genBip39History = []
        rawPayloadExtras = [:]
        tombstones = [:]
        screen = .unlock
        if showMessage {
            showToast(customMessage ?? t("锁匣已锁定"))
        }
    }

    // MARK: - Vault Creation & Unlock

    func createFreshVault(password: String) async -> Bool {
        guard !isBusy else { return false }
        guard password.count >= 8 else {
            showToast(t("主密码至少 8 位"), warn: true)
            return false
        }
        isBusy = true
        defer { isBusy = false }

        let result = await Task.detached(priority: .userInitiated) { () -> Result<(salt: String, key: String), Error> in
            Result {
                let salt = try SecureVaultCore.generateSalt()
                let key = try SecureVaultCore.deriveMasterKey(password: password, saltB64: salt, kdf: "argon2id")
                return (salt: salt, key: key)
            }
        }.value

        switch result {
        case .success(let derived):
            saltB64 = derived.salt
            masterKeyB64 = derived.key
            kdfType = "argon2id"
            items = []
            folders = []
            standaloneTotps = []
            rawPayloadExtras = [:]
            activeFolder = VaultHelpers.allFoldersKey
            activeCat = .all
            persistVault(markDirty: false)
            saveMeta()
            screen = .home
            activeTab = .vault
            showToast(t("保险箱已创建"))
            return true
        case .failure:
            showToast(t("创建失败"), warn: true)
            return false
        }
    }

    nonisolated private static func splitVaultFileContent(_ raw: String) -> (salt: String?, cipher: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let idx = trimmed.firstIndex(of: ":") {
            let s = String(trimmed[..<idx])
            let c = String(trimmed[trimmed.index(after: idx)...])
            if !s.isEmpty && !c.isEmpty {
                return (s, c)
            }
        }
        return (nil, trimmed)
    }

    nonisolated private static func deriveAndDecryptOffMain(password: String, salt: String, cipher: String) -> (key: String, plain: String, kdf: String)? {
        for kdf in ["argon2id", "pbkdf2"] {
            if let key = try? SecureVaultCore.deriveMasterKey(password: password, saltB64: salt, kdf: kdf),
               let plain = try? SecureVaultCore.decryptVault(ciphertextB64: cipher, keyB64: key) {
                return (key, plain, kdf)
            }
        }
        return nil
    }

    func unlockWithPassword(_ password: String) async -> Bool {
        guard !isBusy else { return false }
        guard !password.isEmpty else {
            showToast(t("主密码不正确"), warn: true)
            return false
        }
        guard let rawFile = try? SecureVaultCore.loadVaultFile(dataDir: dataDir), !rawFile.isEmpty else {
            showToast(t("主密码不正确"), warn: true)
            return false
        }
        let parsed = Self.splitVaultFileContent(rawFile)
        let effectiveSalt = parsed.salt ?? saltB64
        guard !effectiveSalt.isEmpty else {
            showToast(t("主密码不正确"), warn: true)
            return false
        }

        isBusy = true
        let cipher = parsed.cipher
        let result = await Task.detached(priority: .userInitiated) {
            Self.deriveAndDecryptOffMain(password: password, salt: effectiveSalt, cipher: cipher)
        }.value
        isBusy = false

        guard let result else {
            return false
        }

        saltB64 = effectiveSalt
        masterKeyB64 = result.key
        kdfType = result.kdf
        applyDecryptedPayloadJSON(result.plain)
        // Migrate legacy bare-cipher format on unlock
        if parsed.salt == nil {
            persistVault(markDirty: false)
        }
        loadWebDavConfigMetadata()
        gestureFailCount = 0
        saveMeta()
        screen = .home
        Task { await syncWebDavOnActive() }
        return true
    }

    nonisolated private static func hashGestureStrongOffMain(_ rawPattern: String, explicitSaltB64: String? = nil) -> String {
        let salt: String
        if let explicit = explicitSaltB64, !explicit.isEmpty {
            salt = explicit
        } else if let generated = try? SecureVaultCore.generateSalt(), !generated.isEmpty {
            salt = generated
        } else {
            return KeychainAndBiometrics.hashGesturePattern(rawPattern)
        }
        if let derived = try? SecureVaultCore.deriveMasterKey(password: "sv_gesture:\(rawPattern)", saltB64: salt, kdf: "pbkdf2"),
           !derived.isEmpty {
            return "gh3:\(salt):\(derived)"
        }
        return KeychainAndBiometrics.hashGesturePattern(rawPattern)
    }

    func recordGestureFailure() -> Bool {
        gestureFailCount += 1
        saveMeta()
        return gestureFailCount >= 5
    }

    func resetGestureFailCount() {
        if gestureFailCount != 0 {
            gestureFailCount = 0
            saveMeta()
        }
    }

    func verifyGesturePatternAsync(_ input: String) async -> Bool {
        let stored = gesturePattern
        let vaultSalt = saltB64
        guard !stored.isEmpty else { return false }

        let result = await Task.detached(priority: .userInitiated) { () -> (matched: Bool, migrated: String?) in
            if stored.hasPrefix("gh3:") {
                let rest = String(stored.dropFirst(4))
                guard let sep = rest.firstIndex(of: ":") else { return (false, nil) }
                let gSalt = String(rest[..<sep])
                guard !gSalt.isEmpty else { return (false, nil) }
                let candidate = Self.hashGestureStrongOffMain(input, explicitSaltB64: gSalt)
                return (KeychainAndBiometrics.constantTimeEqual(candidate, stored), nil)
            }
            if stored.hasPrefix("gh2:") {
                guard !vaultSalt.isEmpty,
                      let derived = try? SecureVaultCore.deriveMasterKey(password: "sv_gesture:\(input)", saltB64: vaultSalt, kdf: "pbkdf2"),
                      !derived.isEmpty else { return (false, nil) }
                let matched = KeychainAndBiometrics.constantTimeEqual("gh2:\(derived)", stored)
                return (matched, matched ? Self.hashGestureStrongOffMain(input) : nil)
            }
            let matched = KeychainAndBiometrics.verifyGesturePattern(input, stored: stored)
            return (matched, matched ? Self.hashGestureStrongOffMain(input) : nil)
        }.value

        if result.matched, let upgraded = result.migrated {
            gesturePattern = upgraded
            saveMeta()
        }
        return result.matched
    }

    func setGesturePattern(_ rawPattern: String) {
        gesturePattern = Self.hashGestureStrongOffMain(rawPattern)
        gestureOn = true
        gestureFailCount = 0
        saveMeta()
    }

    func unlockWithGestureAsync(_ pattern: String) async -> GestureUnlockResult {
        guard !isGestureLockedOut else {
            showToast(t("手势连续错误过多，请使用主密码解锁"), warn: true)
            return .lockedOut
        }
        let matched = await verifyGesturePatternAsync(pattern)
        guard matched else {
            showToast(t("手势图案错误，请重试"), warn: true)
            return .wrongPattern
        }
        resetGestureFailCount()
        return unlockUsingStoredKey() ? .unlocked : .keyUnavailable
    }

    func unlockWithBiometrics(
        onFallback: (() -> Void)? = nil,
        onKeyUnavailable: (() -> Void)? = nil
    ) {
        guard !bioAuthenticating else { return }
        bioAuthenticating = true
        if KeychainAndBiometrics.hasKeychainItem(account: keychainBioMasterKeyAccount) {
            KeychainAndBiometrics.loadBiometricKeychainValue(
                account: keychainBioMasterKeyAccount,
                reason: t("验证身份以解锁锁匣")
            ) { [weak self] result in
                guard let self else { return }
                Task { @MainActor in
                    self.bioAuthenticating = false
                    switch result {
                    case .success(let key):
                        self.masterKeyB64 = key
                        self.resetGestureFailCount()
                        if !self.unlockUsingStoredKey() {
                            onKeyUnavailable?()
                        }
                    case .failure(.cancelled):
                        break
                    case .failure(.fallback):
                        onFallback?()
                    case .failure(.lockedOut), .failure(.unavailable):
                        self.showToast(t("生物识别密钥已变更或暂不可用，请使用主密码解锁"), warn: true)
                        onFallback?()
                    case .failure(.failed), .failure(.success):
                        self.showToast(t("验证未通过，可重试或切换其他方式"), warn: true)
                    }
                }
            }
            return
        }
        KeychainAndBiometrics.authenticateDetailed(reason: t("验证身份以解锁锁匣")) { [weak self] outcome in
            guard let self else { return }
            Task { @MainActor in
                self.bioAuthenticating = false
                switch outcome {
                case .success:
                    self.resetGestureFailCount()
                    if !self.unlockUsingStoredKey() {
                        onKeyUnavailable?()
                    }
                case .cancelled:
                    break
                case .fallback:
                    onFallback?()
                case .lockedOut, .unavailable:
                    self.showToast(t("生物识别暂不可用，请使用主密码解锁"), warn: true)
                    onFallback?()
                case .failed:
                    self.showToast(t("验证未通过，可重试或切换其他方式"), warn: true)
                }
            }
        }
    }

    private func unlockUsingStoredKey() -> Bool {
        if masterKeyB64.isEmpty, let kc = KeychainAndBiometrics.loadKeychainValue(account: keychainMasterKeyAccount) {
            masterKeyB64 = kc
        }
        guard !masterKeyB64.isEmpty, decryptLocalVault() else {
            showToast(t("请输入主密码以解锁"), warn: true)
            return false
        }
        loadWebDavConfigMetadata()
        screen = .home
        Task { await syncWebDavOnActive() }
        return true
    }

    func verifyMasterPassword(_ password: String) async -> Bool {
        guard !isBusy else { return false }
        guard !password.isEmpty, !saltB64.isEmpty else { return false }
        isBusy = true
        defer { isBusy = false }

        let currentSalt = saltB64
        let currentKey = masterKeyB64
        return await Task.detached(priority: .userInitiated) {
            for kdf in ["argon2id", "pbkdf2"] {
                if let key = try? SecureVaultCore.deriveMasterKey(password: password, saltB64: currentSalt, kdf: kdf),
                   key == currentKey {
                    return true
                }
            }
            return false
        }.value
    }

    func changeMasterPassword(current: String, newPassword: String) async -> Bool {
        guard !isBusy else { return false }
        guard newPassword.count >= 8 else {
            showToast(t("主密码至少 8 位"), warn: true)
            return false
        }
        guard newPassword != current else {
            showToast(t("新主密码不能与当前主密码相同"), warn: true)
            return false
        }
        isBusy = true
        defer { isBusy = false }

        let oldSalt = saltB64
        let oldKey = masterKeyB64
        let verified = await Task.detached(priority: .userInitiated) {
            for kdf in ["argon2id", "pbkdf2"] {
                if let key = try? SecureVaultCore.deriveMasterKey(password: current, saltB64: oldSalt, kdf: kdf),
                   key == oldKey {
                    return true
                }
            }
            return false
        }.value

        guard verified else {
            showToast(t("当前主密码不正确"), warn: true)
            return false
        }

        // Preserve decrypted WebDAV password before rotating master key
        var savedWdPass: String? = nil
        if let cfg = try? SecureVaultCore.getWebdavConfig(dataDir: dataDir), !cfg.passwordEnc.isEmpty {
            savedWdPass = try? SecureVaultCore.decryptVault(ciphertextB64: cfg.passwordEnc, keyB64: masterKeyB64)
        }

        let deriveResult = await Task.detached(priority: .userInitiated) { () -> Result<(salt: String, key: String), Error> in
            Result {
                let newSalt = try SecureVaultCore.generateSalt()
                let newKey = try SecureVaultCore.deriveMasterKey(password: newPassword, saltB64: newSalt, kdf: "argon2id")
                return (salt: newSalt, key: newKey)
            }
        }.value

        switch deriveResult {
        case .success(let derived):
            saltB64 = derived.salt
            masterKeyB64 = derived.key
            kdfType = "argon2id"
            if gesturePattern.hasPrefix("gh2:") {
                gesturePattern = ""
                gestureOn = false
            }

            // Re-encrypt saved WebDAV password under new master key
            if let wdPass = savedWdPass, !webdavUrl.isEmpty, !webdavUser.isEmpty {
                if let newPassEnc = try? SecureVaultCore.encryptVault(plaintext: wdPass, keyB64: derived.key) {
                    try? SecureVaultCore.saveWebdavConfig(dataDir: dataDir, url: webdavUrl, username: webdavUser, passwordEnc: newPassEnc)
                }
            }

            // Master key rotated: invalidate old 3-way merge baseline encrypted under old key
            try? SecureVaultCore.clearVaultBaseFile(dataDir: dataDir)

            persistVault(markDirty: true)
            saveMeta()
            showToast(t("主密码已更新，下次解锁请使用新密码"))
            return true
        case .failure:
            showToast(t("创建失败"), warn: true)
            return false
        }
    }

    // MARK: - Local Vault Serialization (100% Desktop Compatible)

    @discardableResult
    private func decryptLocalVault() -> Bool {
        guard !masterKeyB64.isEmpty,
              let rawFile = try? SecureVaultCore.loadVaultFile(dataDir: dataDir),
              !rawFile.isEmpty else {
            return false
        }
        let parsed = Self.splitVaultFileContent(rawFile)
        if let s = parsed.salt {
            saltB64 = s
        }
        guard let plain = try? SecureVaultCore.decryptVault(ciphertextB64: parsed.cipher, keyB64: masterKeyB64) else {
            return false
        }
        applyDecryptedPayloadJSON(plain)
        return true
    }

    private func applyDecryptedPayloadJSON(_ jsonString: String) {
        guard let data = jsonString.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }

        // Preserve all unknown top-level keys (e.g., autoLockTimeout)
        var extras = root
        extras.removeValue(forKey: "items")
        extras.removeValue(forKey: "folders")
        extras.removeValue(forKey: "standaloneTotps")
        extras.removeValue(forKey: "tombstones")
        extras.removeValue(forKey: "saltB64")
        rawPayloadExtras = extras

        var parsedTombs: [String: String] = [:]
        if let rawTombs = root["tombstones"] as? [String: Any] {
            for (k, v) in rawTombs {
                if let sv = v as? String, !k.isEmpty, !sv.isEmpty {
                    parsedTombs[k] = sv
                }
            }
        }
        tombstones = parsedTombs

        // Parse items
        if let rawItems = root["items"] as? [[String: Any]] {
            items = rawItems.map { VaultItem.fromJSON($0) }
        } else {
            items = []
        }

        // Parse folders (both string and {id, name, icon} forms)
        var parsedFolders: [VaultFolderRecord] = []
        var seenNames = Set<String>()
        if let rawFolders = root["folders"] as? [Any] {
            for entry in rawFolders {
                if let str = entry as? String {
                    let norm = VaultHelpers.normalizeFolderName(str)
                    if norm != VaultHelpers.defaultFolderKey && !seenNames.contains(norm) {
                        seenNames.insert(norm)
                        parsedFolders.append(VaultFolderRecord(id: UUID().uuidString, name: norm, icon: "folder"))
                    }
                } else if let obj = entry as? [String: Any] {
                    let norm = VaultHelpers.normalizeFolderName(obj["name"] as? String)
                    if norm != VaultHelpers.defaultFolderKey && !seenNames.contains(norm) {
                        seenNames.insert(norm)
                        let fid = (obj["id"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? UUID().uuidString
                        let icon = (obj["icon"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "folder"
                        parsedFolders.append(VaultFolderRecord(id: fid, name: norm, icon: icon))
                    }
                }
            }
        }
        // Also ensure any custom folder referenced by active items exists
        for item in items where item.deletedAt == nil {
            let norm = VaultHelpers.normalizeFolderName(item.folder)
            if norm != VaultHelpers.defaultFolderKey && !seenNames.contains(norm) {
                seenNames.insert(norm)
                parsedFolders.append(VaultFolderRecord(id: UUID().uuidString, name: norm, icon: "folder"))
            }
        }
        folders = parsedFolders

        // Parse mobile standalone 2FA tokens
        if let rawTotps = root["standaloneTotps"] as? [[String: Any]] {
            standaloneTotps = rawTotps.compactMap { d in
                let sec = (d["secret"] as? String) ?? ""
                guard !sec.isEmpty else { return nil }
                return StandaloneTotp(
                    id: (d["id"] as? String) ?? UUID().uuidString,
                    issuer: (d["issuer"] as? String) ?? "",
                    account: (d["account"] as? String) ?? "",
                    secret: sec
                )
            }
        } else {
            standaloneTotps = []
        }
        purgeExpiredTrashItems()
    }

    private func purgeExpiredTrashItems() {
        let thirtyDaysSec: TimeInterval = 30 * 24 * 60 * 60
        let now = Date()
        let dfDate = DateFormatter()
        dfDate.locale = Locale(identifier: "en_US_POSIX")
        dfDate.dateFormat = "yyyy-MM-dd"
        let dfIso = ISO8601DateFormatter()
        var purged = 0
        let kept = items.filter { item in
            guard let del = item.deletedAt, !del.isEmpty else { return true }
            let parsedDate: Date? = del.contains("T")
                ? (dfIso.date(from: del) ?? dfDate.date(from: String(del.prefix(10))))
                : dfDate.date(from: String(del.prefix(10)))
            if let d = parsedDate, now.timeIntervalSince(d) >= thirtyDaysSec {
                purged += 1
                tombstones[item.id] = VaultHelpers.currentUpdatedAtString()
                return false
            }
            return true
        }
        if purged > 0 {
            items = kept
            if !masterKeyB64.isEmpty {
                persistVault(markDirty: false)
            }
        }
    }

    private func buildPayloadJSONString() -> String? {
        var root = rawPayloadExtras
        root["items"] = items.map { $0.toJSON() }
        root["folders"] = folders.map { ["id": $0.id, "name": $0.name, "icon": $0.icon] }
        root["standaloneTotps"] = standaloneTotps.map { [
            "id": $0.id,
            "issuer": $0.issuer,
            "account": $0.account,
            "secret": $0.secret
        ] }
        root["tombstones"] = tombstones
        guard let data = try? JSONSerialization.data(withJSONObject: root) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    func persistVault(markDirty: Bool = true) -> Bool {
        guard !masterKeyB64.isEmpty, !saltB64.isEmpty,
              let jsonStr = buildPayloadJSONString() else {
            showToast(t("加密保存失败，请检查存储空间"), warn: true)
            return false
        }
        do {
            let cipher = try SecureVaultCore.encryptVault(plaintext: jsonStr, keyB64: masterKeyB64)
            // Desktop-compatible salt:ciphertext format
            let fileContent = "\(saltB64):\(cipher)"
            try SecureVaultCore.saveVaultFile(dataDir: dataDir, ciphertextB64: fileContent)
        } catch {
            showToast(t("加密保存失败，请检查存储空间"), warn: true)
            return false
        }

        if markDirty {
            localDirty = true
            saveMeta()
            if webdavConfigured && webdavAutoSync {
                scheduleDebouncedUpload()
            }
        }
        return true
    }

    // MARK: - CRUD Operations

    func saveItem(_ item: VaultItem) {
        var updated = item
        updated.folder = VaultHelpers.normalizeFolderName(item.folder)
        updated.updatedAt = VaultHelpers.currentUpdatedAtString()
        updated.strength = VaultHelpers.computePasswordStrength(item.password)

        if let idx = items.firstIndex(where: { $0.id == item.id }) {
            let old = items[idx]
            // Preserve unknown desktop fields
            updated.rawJSON = old.rawJSON
            updated.isFavorite = old.isFavorite
            updated.deletedAt = old.deletedAt
            // Record password history if password changed
            if !old.password.isEmpty && old.password != updated.password {
                var hist = old.passwordHistory
                hist.insert(PasswordHistoryEntry(password: old.password, changedAt: VaultHelpers.currentUpdatedAtString()), at: 0)
                if hist.count > 5 { hist = Array(hist.prefix(5)) }
                updated.passwordHistory = hist
            } else {
                updated.passwordHistory = old.passwordHistory
            }
            items[idx] = updated
        } else {
            items.insert(updated, at: 0)
        }

        if updated.folder != VaultHelpers.defaultFolderKey && !folders.contains(where: { $0.name == updated.folder }) {
            folders.append(VaultFolderRecord(id: UUID().uuidString, name: updated.folder, icon: "folder"))
        }

        if persistVault(markDirty: true) {
            showToast(t("已加密保存"))
        }
    }

    func toggleFavorite(id: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].isFavorite.toggle()
        items[idx].updatedAt = VaultHelpers.currentUpdatedAtString()
        persistVault(markDirty: true)
        showToast(items[idx].isFavorite ? t("已收藏") : t("已取消收藏"))
    }

    func restorePasswordHistory(itemId: String, oldPassword: String) {
        guard let idx = items.firstIndex(where: { $0.id == itemId }) else { return }
        let current = items[idx].password
        if !current.isEmpty && current != oldPassword {
            items[idx].passwordHistory.insert(
                PasswordHistoryEntry(password: current, changedAt: VaultHelpers.currentUpdatedAtString()),
                at: 0
            )
            if items[idx].passwordHistory.count > 5 {
                items[idx].passwordHistory = Array(items[idx].passwordHistory.prefix(5))
            }
        }
        items[idx].password = oldPassword
        items[idx].strength = VaultHelpers.computePasswordStrength(oldPassword)
        items[idx].updatedAt = VaultHelpers.currentUpdatedAtString()
        persistVault(markDirty: true)
        showToast(t("已恢复该历史密码"))
    }

    func moveToTrash(id: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        let now = VaultHelpers.currentUpdatedAtString()
        items[idx].deletedAt = now
        items[idx].updatedAt = now
        persistVault(markDirty: true)
        showToast(t("已移入回收站"))
    }

    func restoreFromTrash(id: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].deletedAt = nil
        items[idx].updatedAt = VaultHelpers.currentUpdatedAtString()
        persistVault(markDirty: true)
        showToast(t("已恢复"))
    }

    func purgeItem(id: String) {
        items.removeAll { $0.id == id }
        tombstones[id] = VaultHelpers.currentUpdatedAtString()
        persistVault(markDirty: true)
        showToast(t("已彻底删除"))
    }

    func emptyTrash() {
        let nowIso = VaultHelpers.currentUpdatedAtString()
        for it in items where it.deletedAt != nil {
            tombstones[it.id] = nowIso
        }
        items.removeAll { $0.deletedAt != nil }
        persistVault(markDirty: true)
        showToast(t("已清空回收站"))
    }

    // MARK: - Folders

    func addFolder(_ rawName: String) -> Bool {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            showToast(t("请输入文件夹名称"), warn: true)
            return false
        }
        if name == VaultHelpers.allFoldersKey || name == VaultHelpers.defaultFolderKey || folders.contains(where: { $0.name == name }) {
            showToast(t("文件夹已存在"), warn: true)
            return false
        }
        folders.append(VaultFolderRecord(id: UUID().uuidString, name: name, icon: "folder"))
        persistVault(markDirty: true)
        showToast(AppI18n.isChinese ? "已新建文件夹：\(name)" : "Folder created: \(name)")
        return true
    }

    func deleteFolder(_ name: String) {
        let now = VaultHelpers.currentUpdatedAtString()
        let affectedCount = activeItems.filter { $0.folder == name }.count
        for i in items.indices {
            if items[i].folder == name {
                items[i].folder = VaultHelpers.defaultFolderKey
                items[i].updatedAt = now
            }
        }
        folders.removeAll { $0.name == name }
        if activeFolder == name {
            activeFolder = VaultHelpers.allFoldersKey
        }
        persistVault(markDirty: true)
        showToast(affectedCount > 0 ? t("已删除文件夹，原凭证已移入默认文件夹") : t("已删除文件夹"))
    }

    // MARK: - Standalone 2FA

    static func totpDedupKey(_ secret: String) -> String {
        let s = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = s.lowercased()
        if lower.hasPrefix("steam://") {
            let tail = String(s.dropFirst("steam://".count))
                .uppercased()
                .replacingOccurrences(of: " ", with: "")
                .replacingOccurrences(of: "-", with: "")
            return "steam:\(tail)"
        }
        if lower.hasPrefix("otpauth://"), let comps = URLComponents(string: s),
           let secItem = comps.queryItems?.first(where: { $0.name.lowercased() == "secret" })?.value {
            return secItem.uppercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "-", with: "").trimmingCharacters(in: CharacterSet(charactersIn: "="))
        }
        return s.uppercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "-", with: "").trimmingCharacters(in: CharacterSet(charactersIn: "="))
    }

    func existingTotpDedupKeys() -> Set<String> {
        var keys: Set<String> = []
        for tk in standaloneTotps {
            let k = Self.totpDedupKey(tk.secret)
            if !k.isEmpty { keys.insert(k) }
        }
        return keys
    }

    @discardableResult
    func addStandaloneTotpsBatch(_ tokens: [BatchTotpToken]) -> (added: Int, skipped: Int) {
        var existing = existingTotpDedupKeys()
        var added = 0
        var skipped = 0
        for tk in tokens {
            let key = Self.totpDedupKey(tk.secret)
            guard !key.isEmpty else {
                skipped += 1
                continue
            }
            if existing.contains(key) {
                skipped += 1
                continue
            }
            existing.insert(key)
            let iss = tk.issuer.trimmingCharacters(in: .whitespacesAndNewlines)
            standaloneTotps.append(StandaloneTotp(
                id: UUID().uuidString,
                issuer: iss.isEmpty ? t("两步验证") : iss,
                account: tk.account.trimmingCharacters(in: .whitespacesAndNewlines),
                secret: tk.secret
            ))
            added += 1
        }
        if added > 0 {
            persistVault(markDirty: true)
            let msg = skipped > 0
                ? (AppI18n.isChinese ? "已导入 \(added) 个令牌（跳过 \(skipped) 个重复）" : "Imported \(added) tokens (\(skipped) duplicates skipped)")
                : (AppI18n.isChinese ? "已批量导入 \(added) 个 2FA 令牌" : "Imported \(added) 2FA tokens")
            showToast(msg)
        } else {
            showToast(t("所有令牌均已存在，无需重复导入"), warn: true)
        }
        return (added, skipped)
    }

    @discardableResult
    func addStandaloneTotp(issuer: String, account: String, secret: String, fromScan: Bool = false) -> Bool {
        var iss = issuer.trimmingCharacters(in: .whitespacesAndNewlines)
        var acc = account.trimmingCharacters(in: .whitespacesAndNewlines)
        var cleaned = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            showToast(t("请填写服务名称和密钥"), warn: true)
            return false
        }
        let lowerSec = cleaned.lowercased()
        if lowerSec.hasPrefix("otpauth://") || lowerSec.hasPrefix("steam://") {
            guard let parsed = try? SecureVaultCore.parseOtpauthUri(cleaned), !parsed.secret.isEmpty else {
                showToast(t("验证密钥格式无效"), warn: true)
                return false
            }
            cleaned = parsed.secret
            if iss.isEmpty { iss = parsed.issuer }
            if acc.isEmpty { acc = parsed.account }
        }
        guard !iss.isEmpty else {
            showToast(t("请填写服务名称和密钥"), warn: true)
            return false
        }
        guard (try? SecureVaultCore.generateTotp(secret: cleaned)) != nil else {
            showToast(t("验证密钥格式无效"), warn: true)
            return false
        }
        let normNew = cleaned.uppercased().replacingOccurrences(of: "[\\s\\-=]", with: "", options: .regularExpression)
        if standaloneTotps.contains(where: {
            $0.secret.trimmingCharacters(in: .whitespacesAndNewlines)
                .uppercased()
                .replacingOccurrences(of: "[\\s\\-=]", with: "", options: .regularExpression) == normNew
        }) {
            showToast(t("该验证令牌已存在"), warn: true)
            return false
        }
        let token = StandaloneTotp(
            id: "t_\(UUID().uuidString)",
            issuer: iss,
            account: acc,
            secret: cleaned
        )
        standaloneTotps.insert(token, at: 0)
        persistVault(markDirty: true)
        showToast(fromScan ? t("已扫码添加动态令牌") : t("已添加动态令牌"))
        return true
    }

    @discardableResult
    func updateStandaloneTotp(id: String, issuer: String, account: String, secret: String) -> Bool {
        var iss = issuer.trimmingCharacters(in: .whitespacesAndNewlines)
        var acc = account.trimmingCharacters(in: .whitespacesAndNewlines)
        var cleaned = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            showToast(t("请填写服务名称和密钥"), warn: true)
            return false
        }
        let lowerSec = cleaned.lowercased()
        if lowerSec.hasPrefix("otpauth://") || lowerSec.hasPrefix("steam://") {
            guard let parsed = try? SecureVaultCore.parseOtpauthUri(cleaned), !parsed.secret.isEmpty else {
                showToast(t("验证密钥格式无效"), warn: true)
                return false
            }
            cleaned = parsed.secret
            if iss.isEmpty { iss = parsed.issuer }
            if acc.isEmpty { acc = parsed.account }
        }
        guard !iss.isEmpty else {
            showToast(t("请填写服务名称和密钥"), warn: true)
            return false
        }
        guard (try? SecureVaultCore.generateTotp(secret: cleaned)) != nil else {
            showToast(t("验证密钥格式无效"), warn: true)
            return false
        }
        if let idx = standaloneTotps.firstIndex(where: { $0.id == id }) {
            standaloneTotps[idx] = StandaloneTotp(
                id: id,
                issuer: iss,
                account: acc,
                secret: cleaned
            )
            persistVault(markDirty: true)
            showToast(t("已更新动态令牌"))
            return true
        }
        return false
    }

    func deleteStandaloneTotp(id: String) {
        standaloneTotps.removeAll { $0.id == id }
        persistVault(markDirty: true)
        showToast(t("已移除动态令牌"))
    }

    // MARK: - Generator History

    func genHistory(for mode: String) -> [String] {
        mode == "bip39" ? genBip39History : genRandomHistory
    }

    func recordGeneratedPassword(_ pwd: String, mode: String) {
        guard !pwd.isEmpty else { return }
        if mode == "bip39" {
            var next = genBip39History.filter { $0 != pwd }
            next.insert(pwd, at: 0)
            if next.count > 6 { next = Array(next.prefix(6)) }
            genBip39History = next
        } else {
            var next = genRandomHistory.filter { $0 != pwd }
            next.insert(pwd, at: 0)
            if next.count > 6 { next = Array(next.prefix(6)) }
            genRandomHistory = next
        }
    }

    func clearGenHistory(mode: String) {
        if mode == "bip39" {
            genBip39History = []
        } else {
            genRandomHistory = []
        }
        showToast(t("已清空生成记录"))
    }

    // MARK: - Real Bidirectional Event-Driven WebDAV Sync

    private func isValidWebDavUrl(_ url: String) -> Bool {
        let u = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !u.isEmpty, let comps = URLComponents(string: u),
              comps.user == nil, comps.password == nil,
              let scheme = comps.scheme?.lowercased(),
              let host = comps.host?.lowercased(), !host.isEmpty else {
            return false
        }
        if scheme == "https" {
            return true
        }
        if scheme == "http" {
            return host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]"
        }
        return false
    }

    private func decryptSavedWebDavPassword() -> String? {
        guard !masterKeyB64.isEmpty,
              let cfg = try? SecureVaultCore.getWebdavConfig(dataDir: dataDir),
              !cfg.passwordEnc.isEmpty else { return nil }
        return try? SecureVaultCore.decryptVault(ciphertextB64: cfg.passwordEnc, keyB64: masterKeyB64)
    }

    private func hasRemoteChanged(_ stat: WebDavStat) -> Bool {
        guard stat.exists else { return false }
        guard let snap = syncSnapshot else { return true }
        if let e1 = stat.etag, let e2 = snap.etag, !e1.isEmpty, !e2.isEmpty {
            return e1 != e2
        }
        if let m1 = stat.lastModified, let m2 = snap.lastModified, !m1.isEmpty, !m2.isEmpty {
            return m1 != m2
        }
        return stat.size != snap.size
    }

    @Published var webdavTesting: Bool = false

    private func isWebDavAuthError(_ err: Error) -> Bool {
        let lower = err.localizedDescription.lowercased()
        return lower.contains("err_webdav_auth") || lower.contains("http 401") || lower.contains("http 403")
    }

    private func formatWebDavError(_ err: Error, isDownload: Bool = false) -> String {
        let lower = err.localizedDescription.lowercased()
        if lower.contains("err_webdav_auth") || lower.contains("http 401") || lower.contains("http 403") {
            return t("账号或应用专用密码错误，请检查授权信息")
        }
        if lower.contains("dns") || lower.contains("failed to lookup") || lower.contains("name or service not known") || lower.contains("no such host") {
            return t("无法解析服务器域名，请检查地址是否正确")
        }
        if lower.contains("timed out") || lower.contains("timeout") {
            return t("连接超时，请检查网络或服务器状态")
        }
        if lower.contains("certificate") || lower.contains("tls") || lower.contains("ssl") || lower.contains("handshake") {
            return t("服务器 HTTPS 证书异常，无法建立安全连接")
        }
        if lower.contains("connection refused") || lower.contains("connection reset") || lower.contains("connect error") || lower.contains("error trying to connect") || lower.contains("client error (connect)") {
            return t("无法连接到服务器，请确认地址与端口已开启")
        }
        if lower.contains("http 404") || lower.contains("err_webdav_not_found") {
            return isDownload
                ? t("云端未找到备份文件，请确认路径或先在其他设备上传")
                : t("目标路径不存在，请先在网盘创建对应文件夹")
        }
        if lower.contains("http 405") || lower.contains("http 409") {
            return t("目标文件夹不存在或无写入权限，请先在网盘创建目录")
        }
        if lower.contains("http 500") || lower.contains("http 502") || lower.contains("http 503") || lower.contains("http 504") {
            return t("网盘服务器暂时不可用，请稍后重试")
        }
        if lower.contains("err_webdav_url") {
            return t("服务器地址格式不正确，请使用 https:// 开头")
        }
        if lower.contains("err_webdav_empty") {
            return t("本地保险箱尚未创建，无法上传")
        }
        if lower.contains("err_webdav_net") || lower.contains("error sending request") {
            return t("网络连接失败，请检查网络与服务器地址")
        }
        return t("连接失败，请检查网络与配置")
    }

    private func formatSyncClock() -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "MM-dd HH:mm"
        return fmt.string(from: Date())
    }

    func setWebDavAutoSync(_ on: Bool) {
        webdavAutoSync = on
        saveMeta()
        showToast(on ? t("已开启自动同步") : t("已关闭自动同步"))
        if on && webdavConfigured && localDirty {
            Task { await self.performBidirectionalSync(manual: false) }
        }
    }

    private func updateSnapshot(_ stat: WebDavStat) {
        syncSnapshot = WebDavSyncSnapshot(etag: stat.etag, lastModified: stat.lastModified, size: stat.size)
        webdavLastSync = formatSyncClock()
        saveMeta()
    }

    func testWebDav(url: String, username: String, passwordInput: String) async {
        let u = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let pass = passwordInput.isEmpty ? (decryptSavedWebDavPassword() ?? "") : passwordInput
        guard !u.isEmpty, !user.isEmpty, !pass.isEmpty else {
            showToast(t("请先填写完整地址、账号与授权密码"), warn: true)
            return
        }
        guard isValidWebDavUrl(u) else {
            showToast(t("请使用 https:// 开头的加密地址"), warn: true)
            return
        }
        webdavTesting = true
        let result = await Task.detached(priority: .userInitiated) {
            Result { try SecureVaultCore.webdavTest(url: u, username: user, password: pass) }
        }.value
        webdavTesting = false

        switch result {
        case .success:
            showToast(t("连接测试成功"))
        case .failure(let err):
            showToast(formatWebDavError(err, isDownload: false), warn: true)
        }
    }

    func saveWebDavConfig(url: String, username: String, passwordInput: String) -> Bool {
        let u = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let pass = passwordInput.isEmpty ? (decryptSavedWebDavPassword() ?? "") : passwordInput
        guard !u.isEmpty, !user.isEmpty, !pass.isEmpty else {
            showToast(t("请先填写完整地址、账号与授权密码"), warn: true)
            return false
        }
        guard isValidWebDavUrl(u) else {
            showToast(t("仅支持 https:// 服务器地址"), warn: true)
            return false
        }
        do {
            let normalized = SecureVaultCore.normalizeWebDavUrl(u)
            let passEnc = try SecureVaultCore.encryptVault(plaintext: pass, keyB64: masterKeyB64)
            try SecureVaultCore.saveWebdavConfig(dataDir: dataDir, url: normalized, username: user, passwordEnc: passEnc)
            let urlChanged = !webdavUrl.isEmpty && normalized != webdavUrl
            webdavUrl = normalized
            webdavUser = user
            webdavHasSavedPass = true
            webdavConfigured = true
            if urlChanged {
                syncSnapshot = nil
                webdavLastSync = ""
            }
            saveMeta()
            showToast(t("WebDAV 配置已加密保存"))
            return true
        } catch {
            showToast(formatWebDavError(error, isDownload: false), warn: true)
            return false
        }
    }

    private func saveCurrentVaultAsBase() {
        if let raw = try? SecureVaultCore.loadVaultFile(dataDir: dataDir), !raw.isEmpty {
            try? SecureVaultCore.saveVaultBaseFile(dataDir: dataDir, ciphertextB64: raw)
        }
    }

    func disconnectWebDav() {
        debounceUploadTask?.cancel()
        try? SecureVaultCore.clearWebdavConfig(dataDir: dataDir)
        try? SecureVaultCore.clearVaultBaseFile(dataDir: dataDir)
        webdavConfigured = false
        webdavUrl = ""
        webdavUser = ""
        webdavHasSavedPass = false
        webdavLastSync = ""
        syncSnapshot = nil
        localDirty = false
        pendingMergeConflicts = []
        pendingMergedJson = ""
        showWebdavConflictSheet = false
        saveMeta()
        showToast(t("已断开 WebDAV 同步"))
    }

    func syncWebDavOnActive() async {
        guard screen == .home, webdavConfigured, webdavAutoSync, !webdavSyncing else { return }
        await performBidirectionalSync(manual: false)
    }

    func syncWebDavNow() async {
        guard webdavConfigured else {
            showToast(t("请先保存服务器配置"), warn: true)
            return
        }
        guard !webdavSyncing else { return }
        await performBidirectionalSync(manual: true)
    }

    private func scheduleDebouncedUpload() {
        debounceUploadTask?.cancel()
        debounceUploadTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled, let self else { return }
            await self.performDebouncedSaveUpload()
        }
    }

    private func performDebouncedSaveUpload() async {
        guard screen == .home, webdavConfigured, webdavAutoSync, localDirty, !webdavSyncing else { return }
        guard let pass = decryptSavedWebDavPassword() else { return }
        let url = webdavUrl
        let user = webdavUser
        let dir = dataDir
        let epoch = sessionEpoch

        webdavSyncing = true
        let statRes = await Task.detached(priority: .utility) {
            Result { try SecureVaultCore.webdavStat(url: url, username: user, password: pass) }
        }.value
        guard epoch == sessionEpoch, screen == .home, !masterKeyB64.isEmpty else {
            webdavSyncing = false
            return
        }

        switch statRes {
        case .success(let stat):
            if stat.exists && hasRemoteChanged(stat) {
                await performSmartMergeWithRemote(url: url, user: user, pass: pass, manual: false)
                return
            }
            let upRes = await Task.detached(priority: .utility) {
                Result { try SecureVaultCore.webdavUpload(dataDir: dir, url: url, username: user, password: pass) }
            }.value
            webdavSyncing = false
            guard epoch == sessionEpoch, screen == .home, !masterKeyB64.isEmpty else { return }
            switch upRes {
            case .success(let newStat):
                saveCurrentVaultAsBase()
                localDirty = false
                updateSnapshot(newStat)
            case .failure(let err):
                if isWebDavAuthError(err) {
                    showToast(formatWebDavError(err, isDownload: false), warn: true)
                }
            }
        case .failure(let err):
            webdavSyncing = false
            if isWebDavAuthError(err) {
                showToast(formatWebDavError(err, isDownload: false), warn: true)
            }
        }
    }

    private func performBidirectionalSync(manual: Bool) async {
        guard let pass = decryptSavedWebDavPassword() else {
            if manual { showToast(t("请先保存服务器配置"), warn: true) }
            return
        }
        let url = webdavUrl
        let user = webdavUser
        let dir = dataDir
        let epoch = sessionEpoch

        webdavSyncing = true
        let statRes = await Task.detached(priority: .userInitiated) {
            Result { try SecureVaultCore.webdavStat(url: url, username: user, password: pass) }
        }.value
        guard epoch == sessionEpoch, screen == .home, !masterKeyB64.isEmpty else {
            webdavSyncing = false
            return
        }

        switch statRes {
        case .failure(let err):
            webdavSyncing = false
            if manual || isWebDavAuthError(err) {
                showToast(formatWebDavError(err, isDownload: false), warn: true)
            }
        case .success(let stat):
            let remoteChanged = hasRemoteChanged(stat)
            if !stat.exists {
                // Upload initial vault
                let upRes = await Task.detached(priority: .userInitiated) {
                    Result { try SecureVaultCore.webdavUpload(dataDir: dir, url: url, username: user, password: pass) }
                }.value
                webdavSyncing = false
                guard epoch == sessionEpoch, screen == .home, !masterKeyB64.isEmpty else { return }
                switch upRes {
                case .success(let newStat):
                    saveCurrentVaultAsBase()
                    localDirty = false
                    updateSnapshot(newStat)
                    if manual { showToast(t("已同步至云端")) }
                case .failure(let err):
                    if manual || isWebDavAuthError(err) {
                        showToast(formatWebDavError(err, isDownload: false), warn: true)
                    }
                }
            } else if remoteChanged && localDirty {
                await performSmartMergeWithRemote(url: url, user: user, pass: pass, manual: manual)
            } else if remoteChanged && !localDirty {
                let dlRes = await Task.detached(priority: .userInitiated) {
                    Result { try SecureVaultCore.webdavDownload(url: url, username: user, password: pass) }
                }.value
                webdavSyncing = false
                guard epoch == sessionEpoch, screen == .home, !masterKeyB64.isEmpty else { return }
                switch dlRes {
                case .success(let dl):
                    applyDownloadedVault(dl, webdavPass: pass, showToastOnSuccess: manual)
                case .failure(let err):
                    if manual || isWebDavAuthError(err) {
                        showToast(formatWebDavError(err, isDownload: true), warn: true)
                    }
                }
            } else if !remoteChanged && localDirty {
                let upRes = await Task.detached(priority: .userInitiated) {
                    Result { try SecureVaultCore.webdavUpload(dataDir: dir, url: url, username: user, password: pass) }
                }.value
                webdavSyncing = false
                guard epoch == sessionEpoch, screen == .home, !masterKeyB64.isEmpty else { return }
                switch upRes {
                case .success(let newStat):
                    saveCurrentVaultAsBase()
                    localDirty = false
                    updateSnapshot(newStat)
                    if manual { showToast(t("已同步至云端")) }
                case .failure(let err):
                    if manual || isWebDavAuthError(err) {
                        showToast(formatWebDavError(err, isDownload: false), warn: true)
                    }
                }
            } else {
                webdavSyncing = false
                if manual {
                    webdavLastSync = formatSyncClock()
                    saveMeta()
                    showToast(t("云端与本机已是最新"))
                }
            }
        }
    }

    private func formatAutoMergeToast(_ stats: MergeStats) -> String {
        var parts: [String] = []
        if stats.autoAddedFromRemote > 0 {
            parts.append(AppI18n.isChinese ? "新增 \(stats.autoAddedFromRemote)" : "+\(stats.autoAddedFromRemote) added")
        }
        if stats.autoUpdatedFromRemote > 0 {
            parts.append(AppI18n.isChinese ? "更新 \(stats.autoUpdatedFromRemote)" : "\(stats.autoUpdatedFromRemote) updated")
        }
        if stats.autoDeletedFromRemote > 0 {
            parts.append(AppI18n.isChinese ? "删除 \(stats.autoDeletedFromRemote)" : "\(stats.autoDeletedFromRemote) deleted")
        }
        if parts.isEmpty {
            return t("已自动无损合并云端变更")
        }
        return AppI18n.isChinese
            ? "已自动合并：\(parts.joined(separator: "、"))"
            : "Auto-merged: \(parts.joined(separator: ", "))"
    }

    private func performSmartMergeWithRemote(url: String, user: String, pass: String, manual: Bool) async {
        let dir = dataDir
        let key = masterKeyB64
        let epoch = sessionEpoch
        let dlRes = await Task.detached(priority: .userInitiated) {
            Result { try SecureVaultCore.webdavDownload(url: url, username: user, password: pass) }
        }.value
        guard epoch == sessionEpoch, screen == .home, !masterKeyB64.isEmpty else {
            webdavSyncing = false
            return
        }

        switch dlRes {
        case .failure(let err):
            webdavSyncing = false
            if manual || isWebDavAuthError(err) {
                showToast(formatWebDavError(err, isDownload: true), warn: true)
            }
            return
        case .success(let dl):
            let parsed = Self.splitVaultFileContent(dl.content)
            let sameSalt = (parsed.salt == nil || parsed.salt == saltB64)
            guard sameSalt,
                  let remoteJson = try? SecureVaultCore.decryptVault(ciphertextB64: parsed.cipher, keyB64: key) else {
                webdavSyncing = false
                pendingRemoteDownload = dl
                pendingWebdavPassForRemote = pass
                pendingRemoteNeedsMerge = true
                showRemotePasswordPrompt = true
                return
            }

            let localJson: String
            if let built = buildPayloadJSONString() {
                localJson = built
            } else if let localRaw = try? SecureVaultCore.loadVaultFile(dataDir: dir), !localRaw.isEmpty,
                      let dec = try? SecureVaultCore.decryptVault(ciphertextB64: Self.splitVaultFileContent(localRaw).cipher, keyB64: key) {
                localJson = dec
            } else {
                webdavSyncing = false
                showToast(t("读取本地保险箱失败"), warn: true)
                return
            }

            var baseJson: String? = nil
            if let baseRaw = try? SecureVaultCore.loadVaultBaseFile(dataDir: dir), !baseRaw.isEmpty {
                let bp = Self.splitVaultFileContent(baseRaw)
                if (bp.salt == nil || bp.salt == saltB64),
                   let decBase = try? SecureVaultCore.decryptVault(ciphertextB64: bp.cipher, keyB64: key) {
                    baseJson = decBase
                }
            }

            let mergeRes = await Task.detached(priority: .userInitiated) {
                Result { try SecureVaultCore.mergeVaults(localJson: localJson, remoteJson: remoteJson, baseJson: baseJson) }
            }.value
            guard epoch == sessionEpoch, screen == .home, !masterKeyB64.isEmpty else {
                webdavSyncing = false
                return
            }

            switch mergeRes {
            case .failure(let err):
                webdavSyncing = false
                if manual {
                    showToast(err.localizedDescription, warn: true)
                }
            case .success(let merged):
                if merged.conflicts.isEmpty {
                    applyDecryptedPayloadJSON(merged.mergedJson)
                    guard persistVault(markDirty: false) else {
                        webdavSyncing = false
                        return
                    }
                    let upRes = await Task.detached(priority: .userInitiated) {
                        Result { try SecureVaultCore.webdavUpload(dataDir: dir, url: url, username: user, password: pass) }
                    }.value
                    webdavSyncing = false
                    guard epoch == sessionEpoch, screen == .home, !masterKeyB64.isEmpty else { return }
                    switch upRes {
                    case .success(let newStat):
                        saveCurrentVaultAsBase()
                        localDirty = false
                        updateSnapshot(newStat)
                        showToast(formatAutoMergeToast(merged.stats))
                    case .failure(let err):
                        localDirty = true
                        saveMeta()
                        if manual || isWebDavAuthError(err) {
                            showToast(formatWebDavError(err, isDownload: false), warn: true)
                        }
                    }
                } else {
                    webdavSyncing = false
                    pendingMergedJson = merged.mergedJson
                    pendingMergeConflicts = merged.conflicts
                    showWebdavConflictSheet = true
                }
            }
        }
    }

    func applyPendingMergeResolutions(choices: [String: String]) async {
        let conflicts = pendingMergeConflicts
        let mergedJson = pendingMergedJson
        guard !conflicts.isEmpty, !mergedJson.isEmpty else {
            showWebdavConflictSheet = false
            return
        }
        guard let pass = decryptSavedWebDavPassword() else {
            showToast(t("请先保存服务器配置"), warn: true)
            return
        }
        showWebdavConflictSheet = false
        webdavSyncing = true

        let url = webdavUrl
        let user = webdavUser
        let dir = dataDir
        let epoch = sessionEpoch

        let applyRes = await Task.detached(priority: .userInitiated) {
            Result {
                try SecureVaultCore.applyMergeResolutions(
                    mergedJson: mergedJson,
                    conflicts: conflicts,
                    choices: choices
                )
            }
        }.value
        guard epoch == sessionEpoch, screen == .home, !masterKeyB64.isEmpty else {
            webdavSyncing = false
            return
        }

        switch applyRes {
        case .failure(let err):
            webdavSyncing = false
            showToast(err.localizedDescription, warn: true)
        case .success(let finalJson):
            applyDecryptedPayloadJSON(finalJson)
            guard persistVault(markDirty: false) else {
                webdavSyncing = false
                return
            }
            let upRes = await Task.detached(priority: .userInitiated) {
                Result { try SecureVaultCore.webdavUpload(dataDir: dir, url: url, username: user, password: pass) }
            }.value
            webdavSyncing = false
            guard epoch == sessionEpoch, screen == .home, !masterKeyB64.isEmpty else { return }
            pendingMergeConflicts = []
            pendingMergedJson = ""
            switch upRes {
            case .success(let newStat):
                saveCurrentVaultAsBase()
                localDirty = false
                updateSnapshot(newStat)
                showToast(t("已合并并同步至云端"))
            case .failure(let err):
                localDirty = true
                saveMeta()
                showToast(formatWebDavError(err, isDownload: false), warn: true)
            }
        }
    }

    func cancelPendingMerge() {
        showWebdavConflictSheet = false
        pendingMergeConflicts = []
        pendingMergedJson = ""
    }

    private func applyDownloadedVault(_ dl: WebDavDownload, webdavPass: String, showToastOnSuccess: Bool) {
        let parsed = Self.splitVaultFileContent(dl.content)
        let sameSalt = (parsed.salt == nil || parsed.salt == saltB64)
        if sameSalt, let plain = try? SecureVaultCore.decryptVault(ciphertextB64: parsed.cipher, keyB64: masterKeyB64) {
            do {
                try SecureVaultCore.saveVaultFile(dataDir: dataDir, ciphertextB64: dl.content)
                try? SecureVaultCore.saveVaultBaseFile(dataDir: dataDir, ciphertextB64: dl.content)
            } catch {
                showToast(t("保存云端保险箱失败，请检查存储空间"), warn: true)
                return
            }
            applyDecryptedPayloadJSON(plain)
            localDirty = false
            updateSnapshot(dl.stat)
            if showToastOnSuccess { showToast(t("已从云端更新")) }
        } else {
            pendingRemoteDownload = dl
            pendingWebdavPassForRemote = webdavPass
            pendingRemoteNeedsMerge = false
            showRemotePasswordPrompt = true
        }
    }

    func unlockAndApplyRemoteVault(password: String) async -> Bool {
        guard !isBusy else { return false }
        guard let dl = pendingRemoteDownload else {
            showRemotePasswordPrompt = false
            return false
        }
        let parsed = Self.splitVaultFileContent(dl.content)
        let remoteSalt = parsed.salt ?? saltB64
        guard !remoteSalt.isEmpty else {
            showToast(t("主密码不正确"), warn: true)
            return false
        }

        isBusy = true
        let cipher = parsed.cipher
        let needsMerge = pendingRemoteNeedsMerge
        let localSnapshotJson = needsMerge ? buildPayloadJSONString() : nil
        let oldKey = masterKeyB64
        let oldSalt = saltB64
        let dir = dataDir
        let wdPass = pendingWebdavPassForRemote
        let epoch = sessionEpoch

        let result = await Task.detached(priority: .userInitiated) {
            Self.deriveAndDecryptOffMain(password: password, salt: remoteSalt, cipher: cipher)
        }.value
        isBusy = false

        guard epoch == sessionEpoch, screen == .home else { return false }
        guard let result else {
            showToast(t("主密码不正确"), warn: true)
            return false
        }

        if gesturePattern.hasPrefix("gh2:") && remoteSalt != oldSalt {
            gesturePattern = ""
            gestureOn = false
        }

        if needsMerge, let localJson = localSnapshotJson {
            var baseJson: String? = nil
            if let baseRaw = try? SecureVaultCore.loadVaultBaseFile(dataDir: dir), !baseRaw.isEmpty {
                let bp = Self.splitVaultFileContent(baseRaw)
                if (bp.salt == nil || bp.salt == oldSalt),
                   let decBase = try? SecureVaultCore.decryptVault(ciphertextB64: bp.cipher, keyB64: oldKey) {
                    baseJson = decBase
                }
            }
            let mergeRes = await Task.detached(priority: .userInitiated) {
                Result { try SecureVaultCore.mergeVaults(localJson: localJson, remoteJson: result.plain, baseJson: baseJson) }
            }.value
            guard epoch == sessionEpoch, screen == .home else { return false }

            saltB64 = remoteSalt
            masterKeyB64 = result.key
            kdfType = result.kdf
            if let wdPass, !webdavUrl.isEmpty, !webdavUser.isEmpty,
               let newPassEnc = try? SecureVaultCore.encryptVault(plaintext: wdPass, keyB64: masterKeyB64) {
                try? SecureVaultCore.saveWebdavConfig(dataDir: dir, url: webdavUrl, username: webdavUser, passwordEnc: newPassEnc)
            }
            pendingRemoteDownload = nil
            pendingWebdavPassForRemote = nil
            pendingRemoteNeedsMerge = false
            showRemotePasswordPrompt = false

            switch mergeRes {
            case .failure(let err):
                showToast(err.localizedDescription, warn: true)
                return false
            case .success(let merged):
                if merged.conflicts.isEmpty {
                    applyDecryptedPayloadJSON(merged.mergedJson)
                    guard persistVault(markDirty: false) else { return false }
                    if let wdPass, !webdavUrl.isEmpty, !webdavUser.isEmpty {
                        let url = webdavUrl
                        let user = webdavUser
                        webdavSyncing = true
                        let upRes = await Task.detached(priority: .userInitiated) {
                            Result { try SecureVaultCore.webdavUpload(dataDir: dir, url: url, username: user, password: wdPass) }
                        }.value
                        webdavSyncing = false
                        guard epoch == sessionEpoch, screen == .home else { return true }
                        switch upRes {
                        case .success(let newStat):
                            saveCurrentVaultAsBase()
                            localDirty = false
                            updateSnapshot(newStat)
                            showToast(formatAutoMergeToast(merged.stats))
                        case .failure(let err):
                            localDirty = true
                            saveMeta()
                            showToast(formatWebDavError(err, isDownload: false), warn: true)
                        }
                    } else {
                        saveCurrentVaultAsBase()
                        localDirty = false
                        updateSnapshot(dl.stat)
                        showToast(formatAutoMergeToast(merged.stats))
                    }
                } else {
                    pendingMergedJson = merged.mergedJson
                    pendingMergeConflicts = merged.conflicts
                    showWebdavConflictSheet = true
                    saveMeta()
                }
                return true
            }
        }

        do {
            try SecureVaultCore.saveVaultFile(dataDir: dataDir, ciphertextB64: dl.content)
            try? SecureVaultCore.saveVaultBaseFile(dataDir: dataDir, ciphertextB64: dl.content)
        } catch {
            showToast(t("保存云端保险箱失败，请检查存储空间"), warn: true)
            return false
        }
        saltB64 = remoteSalt
        masterKeyB64 = result.key
        kdfType = result.kdf
        applyDecryptedPayloadJSON(result.plain)

        // Re-encrypt WebDAV password under adopted key
        if let wdPass, !webdavUrl.isEmpty, !webdavUser.isEmpty,
           let newPassEnc = try? SecureVaultCore.encryptVault(plaintext: wdPass, keyB64: masterKeyB64) {
            try? SecureVaultCore.saveWebdavConfig(dataDir: dataDir, url: webdavUrl, username: webdavUser, passwordEnc: newPassEnc)
        }

        pendingRemoteDownload = nil
        pendingWebdavPassForRemote = nil
        pendingRemoteNeedsMerge = false
        showRemotePasswordPrompt = false
        localDirty = false
        updateSnapshot(dl.stat)
        showToast(t("已下载云端版本并更新本机"))
        return true
    }

    func cancelRemotePasswordPrompt() {
        pendingRemoteDownload = nil
        pendingWebdavPassForRemote = nil
        pendingRemoteNeedsMerge = false
        showRemotePasswordPrompt = false
    }

    func restoreFromWebDav(url: String, username: String, webdavPassword: String, masterPassword: String) async -> Bool {
        guard !isBusy, !webdavSyncing else { return false }
        let u = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !u.isEmpty, !user.isEmpty, !webdavPassword.isEmpty, !masterPassword.isEmpty else {
            showToast(t("请先填写完整地址、账号与授权密码"), warn: true)
            return false
        }
        guard isValidWebDavUrl(u) else {
            showToast(t("仅支持 https:// 服务器地址"), warn: true)
            return false
        }

        webdavSyncing = true
        isBusy = true
        defer {
            webdavSyncing = false
            isBusy = false
        }

        let dlRes = await Task.detached(priority: .userInitiated) {
            Result { try SecureVaultCore.webdavDownload(url: u, username: user, password: webdavPassword) }
        }.value

        switch dlRes {
        case .failure(let err):
            showToast(formatWebDavError(err, isDownload: true), warn: true)
            return false
        case .success(let dl):
            let parsed = Self.splitVaultFileContent(dl.content)
            guard let remoteSalt = parsed.salt, !remoteSalt.isEmpty else {
                showToast(t("文件解析失败"), warn: true)
                return false
            }
            let cipher = parsed.cipher
            let dec = await Task.detached(priority: .userInitiated) {
                Self.deriveAndDecryptOffMain(password: masterPassword, salt: remoteSalt, cipher: cipher)
            }.value
            guard let dec else {
                showToast(t("主密码不正确"), warn: true)
                return false
            }
            do {
                try SecureVaultCore.saveVaultFile(dataDir: dataDir, ciphertextB64: dl.content)
                try? SecureVaultCore.saveVaultBaseFile(dataDir: dataDir, ciphertextB64: dl.content)
            } catch {
                showToast(t("保存云端保险箱失败，请检查存储空间"), warn: true)
                return false
            }
            saltB64 = remoteSalt
            masterKeyB64 = dec.key
            kdfType = dec.kdf
            applyDecryptedPayloadJSON(dec.plain)

            let normalized = SecureVaultCore.normalizeWebDavUrl(u)
            if let passEnc = try? SecureVaultCore.encryptVault(plaintext: webdavPassword, keyB64: masterKeyB64) {
                try? SecureVaultCore.saveWebdavConfig(dataDir: dataDir, url: normalized, username: user, passwordEnc: passEnc)
            }
            webdavUrl = normalized
            webdavUser = user
            webdavHasSavedPass = true
            webdavConfigured = true
            localDirty = false
            updateSnapshot(dl.stat)
            screen = .home
            activeTab = .vault
            showToast(t("已从云端更新"))
            return true
        }
    }

    // MARK: - Export (Encrypted JSON & KDBX)

    func buildEncryptedJsonExport() throws -> Data {
        guard !masterKeyB64.isEmpty, !saltB64.isEmpty else {
            throw RustCoreError.message("Vault locked")
        }
        guard !activeItems.isEmpty || !standaloneTotps.isEmpty else {
            throw RustCoreError.message(t("当前保险箱暂无可导出的凭证"))
        }
        let iso = ISO8601DateFormatter().string(from: Date())
        let plainObj: [String: Any] = [
            "version": "1.0.0",
            "exportedAt": iso,
            "folders": folders.map { ["id": $0.id, "name": $0.name, "icon": $0.icon] },
            "vaultItems": activeItems.map { $0.toJSON() },
            "standaloneTotps": standaloneTotps.map { [
                "id": $0.id, "issuer": $0.issuer, "account": $0.account, "secret": $0.secret
            ] }
        ]
        let plainData = try JSONSerialization.data(withJSONObject: plainObj)
        let plainStr = String(data: plainData, encoding: .utf8) ?? "{}"
        let checksum = try SecureVaultCore.computeSha256(plainStr)
        let encryptedPayload = try SecureVaultCore.encryptVault(plaintext: plainStr, keyB64: masterKeyB64)

        let envelope: [String: Any] = [
            "isEncrypted": true,
            "version": "1.0.0",
            "kdf": kdfType,
            "salt": saltB64,
            "checksum": checksum,
            "encryptedPayload": encryptedPayload,
            "hint": "SecureVault Encrypted Backup"
        ]
        return try JSONSerialization.data(withJSONObject: envelope, options: [.prettyPrinted])
    }

    func buildKdbxExport(password: String) async throws -> Data {
        guard !isBusy else { throw RustCoreError.message("Busy") }
        guard !activeItems.isEmpty else {
            throw RustCoreError.message(t("当前保险箱暂无可导出的凭证"))
        }
        isBusy = true
        defer { isBusy = false }

        let itemsObj: [String: Any] = ["items": activeItems.map { $0.toJSON() }]
        let itemsData = try JSONSerialization.data(withJSONObject: itemsObj)
        let itemsJson = String(data: itemsData, encoding: .utf8) ?? "{\"items\":[]}"

        return try await Task.detached(priority: .userInitiated) {
            let tmpPath = FileManager.default.temporaryDirectory
                .appendingPathComponent("sv_export_\(UUID().uuidString).kdbx").path
            defer { try? FileManager.default.removeItem(atPath: tmpPath) }
            try SecureVaultCore.exportKdbx(path: tmpPath, itemsJson: itemsJson, password: password)
            return try Data(contentsOf: URL(fileURLWithPath: tmpPath))
        }.value
    }

    // MARK: - Import (Encrypted/Plain JSON, KDBX, CSV)

    func checkIfFileNeedsPassword(url: URL, kind: ImportSourceKind) -> Bool {
        if kind == .kdbx { return true }
        let ext = url.pathExtension.lowercased()
        if ext == "kdbx" { return true }
        guard let text = readSecurityScopedText(url: url),
              let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return false
        }
        return (obj["isEncrypted"] as? Bool) == true
    }

    private func readSecurityScopedText(url: URL) -> String? {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        return try? SecureVaultCore.readExportFile(path: url.path)
    }

    func parseImportFile(url: URL, kind: ImportSourceKind, password: String?, keyfileURL: URL? = nil) async throws -> ParsedImportResult {
        guard !isBusy else { throw RustCoreError.message("Busy") }
        isBusy = true
        defer { isBusy = false }

        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let kfAccessed = keyfileURL?.startAccessingSecurityScopedResource() ?? false
        defer { if kfAccessed { keyfileURL?.stopAccessingSecurityScopedResource() } }

        let filePath = url.path
        let kfPath = keyfileURL?.path
        let fileName = url.lastPathComponent
        let ext = url.pathExtension.lowercased()

        return try await Task.detached(priority: .userInitiated) {
            // 1. KeePass (.kdbx)
            if kind == .kdbx || ext == "kdbx" {
                let pwd = password ?? ""
                let jsonOut = try SecureVaultCore.importKdbx(path: filePath, password: pwd, keyfilePath: kfPath)
                guard let data = jsonOut.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    throw RustCoreError.message(t("文件解析失败"))
                }
                let rawItems = (obj["items"] as? [[String: Any]]) ?? []
                let parsedItems = rawItems.map { raw -> VaultItem in
                    var item = VaultItem.fromJSON(raw)
                    if let fav = raw["favorite"] as? Bool {
                        item.isFavorite = fav
                    }
                    if let exp = raw["expiresAt"] as? String, !exp.isEmpty {
                        item.expiresAt = exp
                    }
                    if let custom = raw["custom"] as? [String: Any] {
                        let pickCustom: ([String]) -> String = { keys in
                            for k in keys {
                                if let v = custom[k] as? String, !v.isEmpty { return v }
                            }
                            return ""
                        }
                        let svType = pickCustom(["SecureVaultType"]).lowercased()
                        let cCardNum = pickCustom(["卡号", "CardNumber"])
                        let cCardHolder = pickCustom(["持卡人", "CardHolder"])
                        let cCardExp = pickCustom(["有效期", "CardExpiry"])
                        let cCardCvv = pickCustom(["CVV", "CardCVV"])
                        let cIdName = pickCustom(["姓名", "IdentityName"])
                        let cIdEmail = pickCustom(["邮箱", "IdentityEmail"])
                        let cIdPhone = pickCustom(["电话", "IdentityPhone"])
                        let cIdAddr = pickCustom(["地址", "IdentityAddress"])

                        if svType == "card" || !cCardNum.isEmpty || !cCardHolder.isEmpty || !cCardExp.isEmpty || !cCardCvv.isEmpty {
                            item.type = .card
                            if item.cardNumber.isEmpty { item.cardNumber = cCardNum }
                            if item.cardName.isEmpty { item.cardName = cCardHolder }
                            if item.cardExpiry.isEmpty { item.cardExpiry = cCardExp }
                            if item.cardCvv.isEmpty { item.cardCvv = cCardCvv }
                        } else if svType == "identity" || !cIdName.isEmpty || !cIdEmail.isEmpty || !cIdPhone.isEmpty || !cIdAddr.isEmpty {
                            item.type = .identity
                            if item.identityName.isEmpty { item.identityName = cIdName }
                            if item.identityEmail.isEmpty { item.identityEmail = cIdEmail }
                            if item.identityPhone.isEmpty { item.identityPhone = cIdPhone }
                            if item.identityAddress.isEmpty { item.identityAddress = cIdAddr }
                        } else if svType == "note" || (item.username.isEmpty && item.password.isEmpty && item.url.isEmpty && !item.notes.isEmpty) {
                            item.type = .note
                        }

                        if item.otpSecret.isEmpty,
                           let otpUri = custom["otp"] as? String,
                           let parsedOtp = try? SecureVaultCore.parseOtpauthUri(otpUri) {
                            item.otpSecret = parsedOtp.secret
                        }

                        let consumedKeys: Set<String> = [
                            "SecureVaultType", "otp",
                            "卡号", "持卡人", "有效期", "CVV", "姓名", "邮箱", "电话", "地址",
                            "CardNumber", "CardHolder", "CardExpiry", "CardCVV",
                            "IdentityName", "IdentityEmail", "IdentityPhone", "IdentityAddress"
                        ]
                        var extraFields = item.customFields
                        for (k, rawVal) in custom {
                            if consumedKeys.contains(k) { continue }
                            let valStr = (rawVal as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                            if !k.isEmpty && !valStr.isEmpty && extraFields[k] == nil {
                                extraFields[k] = valStr
                            }
                        }
                        item.customFields = extraFields
                    }
                    return item
                }
                if parsedItems.isEmpty {
                    throw RustCoreError.message(t("未在文件中识别到有效凭证"))
                }
                let folderNames = (obj["folders"] as? [String]) ?? []
                let parsedFolders = folderNames.compactMap { name -> VaultFolderRecord? in
                    let norm = VaultHelpers.normalizeFolderName(name)
                    return norm == VaultHelpers.defaultFolderKey ? nil : VaultFolderRecord(id: UUID().uuidString, name: norm, icon: "folder")
                }
                return ParsedImportResult(badge: "KeePass (.kdbx)", fileName: fileName, items: parsedItems, folders: parsedFolders, standaloneTotps: [])
            }

            // 2. Read text content for JSON or CSV (strip UTF-8 BOM if present)
            let rawContent = try SecureVaultCore.readExportFile(path: filePath)
            let content = rawContent.hasPrefix("\u{FEFF}") ? String(rawContent.dropFirst()) : rawContent

            // 3. Try JSON
            if let data = content.data(using: .utf8),
               let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if (root["isEncrypted"] as? Bool) == true {
                    let pwd = password ?? ""
                    let salt = (root["salt"] as? String) ?? ""
                    let encPayload = (root["encryptedPayload"] as? String) ?? ""
                    let preferredKdf = (root["kdf"] as? String) ?? "argon2id"
                    let fallbackKdf = preferredKdf == "argon2id" ? "pbkdf2" : "argon2id"

                    var plainStr: String? = nil
                    for kdf in [preferredKdf, fallbackKdf] {
                        if let key = try? SecureVaultCore.deriveMasterKey(password: pwd, saltB64: salt, kdf: kdf),
                           let dec = try? SecureVaultCore.decryptVault(ciphertextB64: encPayload, keyB64: key) {
                            plainStr = dec
                            break
                        }
                    }
                    guard let plain = plainStr else {
                        throw RustCoreError.message(t("解密失败，请检查文件密码"))
                    }
                    if let expectedChecksum = root["checksum"] as? String, !expectedChecksum.isEmpty {
                        let actual = try SecureVaultCore.computeSha256(plain)
                        if actual.lowercased() != expectedChecksum.lowercased() {
                            throw RustCoreError.message(t("解密失败，请检查文件密码"))
                        }
                    }
                    guard let pData = plain.data(using: .utf8),
                          let pRoot = try? JSONSerialization.jsonObject(with: pData) as? [String: Any] else {
                        throw RustCoreError.message(t("文件解析失败"))
                    }
                    let parsed = Self.parsePlainJsonObject(pRoot, badge: t("锁匣加密备份"), fileName: fileName)
                    if parsed.items.isEmpty && parsed.standaloneTotps.isEmpty {
                        throw RustCoreError.message(t("未在文件中识别到有效凭证"))
                    }
                    return parsed
                } else {
                    let parsed = Self.parsePlainJsonObject(root, badge: "JSON", fileName: fileName)
                    if parsed.items.isEmpty && parsed.standaloneTotps.isEmpty {
                        throw RustCoreError.message(t("未在文件中识别到有效凭证"))
                    }
                    return parsed
                }
            }

            // 4. Parse CSV (Chrome / Edge / Safari / Firefox / 1Password / LastPass / Bitwarden)
            let rows = VaultHelpers.parseCSV(content)
            guard rows.count >= 2 else {
                throw RustCoreError.message(t("文件解析失败"))
            }
            let header = rows[0].map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            func idxOf(_ candidates: [String]) -> Int? {
                for c in candidates {
                    if let i = header.firstIndex(of: c) { return i }
                }
                return nil
            }
            let titleIdx = idxOf(["name", "title", "service", "名称", "标题"])
            let urlIdx = idxOf(["url", "website", "uri", "login_uri", "origin", "网址"])
            let userIdx = idxOf(["username", "login_username", "user", "email", "账号", "用户名"])
            let passIdx = idxOf(["password", "login_password", "pass", "密码"])
            let noteIdx = idxOf(["note", "notes", "extra", "备注"])
            let folderIdx = idxOf(["folder", "group", "grouping", "vault", "分组", "文件夹"])
            let otpIdx = idxOf(["otpauth", "totp", "login_totp", "otp", "one-time password", "two_factor"])
            let favIdx = idxOf(["fav", "favorite", "isfavorite", "收藏"])
            let typeIdx = idxOf(["type", "类型"])

            var parsedItems: [VaultItem] = []
            var folderNameSet: Set<String> = []
            for row in rows.dropFirst() {
                let get: (Int?) -> String = { i in
                    guard let i, i < row.count else { return "" }
                    return row[i].trimmingCharacters(in: .whitespacesAndNewlines)
                }
                let urlVal = get(urlIdx)
                let userVal = get(userIdx)
                let passVal = get(passIdx)
                let noteVal = get(noteIdx)
                var titleVal = get(titleIdx)
                if titleVal.isEmpty {
                    titleVal = URL(string: urlVal)?.host ?? (urlVal.isEmpty ? userVal : urlVal)
                }
                guard !titleVal.isEmpty || !passVal.isEmpty || !noteVal.isEmpty else { continue }
                let folderVal = VaultHelpers.normalizeFolderName(get(folderIdx))
                if folderVal != VaultHelpers.defaultFolderKey {
                    folderNameSet.insert(folderVal)
                }
                let rawOtp = get(otpIdx)
                var otpVal = ""
                if !rawOtp.isEmpty {
                    if rawOtp.lowercased().hasPrefix("otpauth://") || rawOtp.lowercased().hasPrefix("steam://") {
                        otpVal = (try? SecureVaultCore.parseOtpauthUri(rawOtp).secret) ?? rawOtp
                    } else {
                        otpVal = rawOtp
                    }
                }
                let favRaw = get(favIdx).lowercased()
                let isFav = favRaw == "1" || favRaw == "true" || favRaw == "yes"
                let typeRaw = get(typeIdx).lowercased()
                let itemType: ItemType = (typeRaw.contains("note") || (urlVal.isEmpty && userVal.isEmpty && passVal.isEmpty && !noteVal.isEmpty)) ? .note : .login
                parsedItems.append(VaultItem(
                    id: UUID().uuidString,
                    type: itemType,
                    title: titleVal.isEmpty ? "Imported" : titleVal,
                    folder: folderVal,
                    username: userVal,
                    password: passVal,
                    url: urlVal,
                    notes: noteVal,
                    otpSecret: otpVal,
                    updatedAt: VaultHelpers.currentUpdatedAtString(),
                    strength: VaultHelpers.computePasswordStrength(passVal),
                    isFavorite: isFav
                ))
            }
            if parsedItems.isEmpty {
                throw RustCoreError.message(t("未在文件中识别到有效凭证"))
            }
            let parsedFolders = folderNameSet.sorted().map {
                VaultFolderRecord(id: UUID().uuidString, name: $0, icon: "folder")
            }
            return ParsedImportResult(badge: "CSV", fileName: fileName, items: parsedItems, folders: parsedFolders, standaloneTotps: [])
        }.value
    }

    nonisolated private static func parsePlainJsonObject(_ root: [String: Any], badge: String, fileName: String) -> ParsedImportResult {
        let rawList = (root["vaultItems"] as? [[String: Any]])
            ?? (root["items"] as? [[String: Any]])
            ?? []

        let parsedItems: [VaultItem] = rawList.map { obj in
            // Support Bitwarden JSON format as well as SecureVault desktop format
            if let login = obj["login"] as? [String: Any] {
                let title = (obj["name"] as? String) ?? ""
                let user = (login["username"] as? String) ?? ""
                let pass = (login["password"] as? String) ?? ""
                let uris = (login["uris"] as? [[String: Any]]) ?? []
                let url = (uris.first?["uri"] as? String) ?? ""
                let totp = (login["totp"] as? String) ?? ""
                let notes = (obj["notes"] as? String) ?? ""
                return VaultItem(
                    id: UUID().uuidString,
                    type: .login,
                    title: title,
                    folder: VaultHelpers.defaultFolderKey,
                    username: user,
                    password: pass,
                    url: url,
                    notes: notes,
                    otpSecret: totp,
                    updatedAt: VaultHelpers.currentUpdatedAtString(),
                    strength: VaultHelpers.computePasswordStrength(pass)
                )
            }
            return VaultItem.fromJSON(obj)
        }

        var parsedFolders: [VaultFolderRecord] = []
        if let rawFolders = root["folders"] as? [Any] {
            for f in rawFolders {
                if let s = f as? String {
                    let norm = VaultHelpers.normalizeFolderName(s)
                    if norm != VaultHelpers.defaultFolderKey {
                        parsedFolders.append(VaultFolderRecord(id: UUID().uuidString, name: norm, icon: "folder"))
                    }
                } else if let d = f as? [String: Any] {
                    let norm = VaultHelpers.normalizeFolderName(d["name"] as? String)
                    if norm != VaultHelpers.defaultFolderKey {
                        let fid = (d["id"] as? String) ?? UUID().uuidString
                        let icon = (d["icon"] as? String) ?? "folder"
                        parsedFolders.append(VaultFolderRecord(id: fid, name: norm, icon: icon))
                    }
                }
            }
        }

        var parsedTotps: [StandaloneTotp] = []
        if let rawTotps = root["standaloneTotps"] as? [[String: Any]] {
            parsedTotps = rawTotps.compactMap { d in
                let sec = (d["secret"] as? String) ?? ""
                guard !sec.isEmpty else { return nil }
                return StandaloneTotp(
                    id: (d["id"] as? String) ?? UUID().uuidString,
                    issuer: (d["issuer"] as? String) ?? "",
                    account: (d["account"] as? String) ?? "",
                    secret: sec
                )
            }
        }

        return ParsedImportResult(
            badge: badge,
            fileName: fileName,
            items: parsedItems,
            folders: parsedFolders,
            standaloneTotps: parsedTotps
        )
    }

    func executeImport(parsed: ParsedImportResult, strategy: ImportStrategy, newMasterPassword: String? = nil) async -> Bool {
        guard !isBusy else { return false }
        // If importing during onboarding (no local vault yet), initialize vault with newMasterPassword
        if !hasVault {
            let pwd = newMasterPassword ?? ""
            guard pwd.count >= 8 else {
                showToast(t("主密码至少 8 位"), warn: true)
                return false
            }
            isBusy = true
            let derivedResult = await Task.detached(priority: .userInitiated) { () -> Result<(salt: String, key: String), Error> in
                Result {
                    let salt = try SecureVaultCore.generateSalt()
                    let key = try SecureVaultCore.deriveMasterKey(password: pwd, saltB64: salt, kdf: "argon2id")
                    return (salt: salt, key: key)
                }
            }.value
            isBusy = false

            switch derivedResult {
            case .success(let derived):
                saltB64 = derived.salt
                masterKeyB64 = derived.key
            case .failure:
                showToast(t("创建失败"), warn: true)
                return false
            }
        }

        let existingKeys = Set(activeItems.map { "\($0.title)|\($0.username.isEmpty ? $0.cardNumber : $0.username)" })
        let incoming = parsed.items.map { item -> VaultItem in
            var copy = item
            copy.id = UUID().uuidString
            copy.folder = VaultHelpers.normalizeFolderName(item.folder)
            if copy.updatedAt.isEmpty { copy.updatedAt = VaultHelpers.currentUpdatedAtString() }
            copy.strength = VaultHelpers.computePasswordStrength(copy.password)
            return copy
        }

        var addedCount = 0
        switch strategy {
        case .overwrite:
            items = incoming
            folders = []
            standaloneTotps = parsed.standaloneTotps
            addedCount = incoming.count
        case .skip:
            var seenItemKeys = existingKeys
            var unique: [VaultItem] = []
            for item in incoming {
                let k = "\(item.title)|\(item.username.isEmpty ? item.cardNumber : item.username)"
                if !seenItemKeys.contains(k) {
                    seenItemKeys.insert(k)
                    unique.append(item)
                }
            }
            var seenSecrets = Set(standaloneTotps.map { $0.secret.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() })
            var uniqueTotps: [StandaloneTotp] = []
            for tk in parsed.standaloneTotps {
                let norm = tk.secret.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                if !norm.isEmpty && !seenSecrets.contains(norm) {
                    seenSecrets.insert(norm)
                    uniqueTotps.append(tk)
                }
            }
            if unique.isEmpty && uniqueTotps.isEmpty {
                showToast(t("所有条目均已存在，无需重复导入"), warn: true)
                return false
            }
            items.insert(contentsOf: unique, at: 0)
            addedCount = unique.count
            standaloneTotps.append(contentsOf: uniqueTotps)
        case .merge:
            items.insert(contentsOf: incoming, at: 0)
            addedCount = incoming.count
            var seenSecrets = Set(standaloneTotps.map { $0.secret.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() })
            for tk in parsed.standaloneTotps {
                let norm = tk.secret.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                if !norm.isEmpty && !seenSecrets.contains(norm) {
                    seenSecrets.insert(norm)
                    standaloneTotps.append(tk)
                }
            }
        }

        // Ensure all referenced custom folders exist
        var seenFolders = Set(folders.map { $0.name })
        for f in parsed.folders where f.name != VaultHelpers.defaultFolderKey && !seenFolders.contains(f.name) {
            seenFolders.insert(f.name)
            folders.append(f)
        }
        for item in items where item.deletedAt == nil {
            let norm = VaultHelpers.normalizeFolderName(item.folder)
            if norm != VaultHelpers.defaultFolderKey && !seenFolders.contains(norm) {
                seenFolders.insert(norm)
                folders.append(VaultFolderRecord(id: UUID().uuidString, name: norm, icon: "folder"))
            }
        }

        persistVault(markDirty: true)
        saveMeta()

        if screen == .onboarding {
            screen = .home
            activeTab = .vault
        }

        let msg: String
        if strategy == .overwrite {
            msg = AppI18n.isChinese ? "已覆盖导入 \(addedCount) 条凭证" : "Overwrote vault with \(addedCount) items"
        } else {
            msg = AppI18n.isChinese ? "已成功导入 \(addedCount) 条凭证" : "Imported \(addedCount) items"
        }
        showToast(msg)
        return true
    }
}
