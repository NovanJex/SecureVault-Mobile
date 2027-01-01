import CryptoKit
import Foundation
import LocalAuthentication
import Security
import UIKit

enum BiometricAuthOutcome: Error {
    case success
    case cancelled
    case fallback
    case lockedOut
    case unavailable
    case failed
}

enum KeychainAndBiometrics {
    private static let service = "app.suoxia.vault.keychain"
    static let authStateChangedNotification = Notification.Name("SuoxiaBiometricAuthStateChanged")
    private(set) static var isAuthenticating: Bool = false

    private static func setAuthenticating(_ active: Bool) {
        let update = {
            if isAuthenticating != active {
                isAuthenticating = active
                NotificationCenter.default.post(name: authStateChangedNotification, object: nil)
            }
        }
        if Thread.isMainThread {
            update()
        } else {
            DispatchQueue.main.sync(execute: update)
        }
    }

    static var biometryType: LABiometryType {
        let context = LAContext()
        var error: NSError?
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        return context.biometryType
    }

    static func hapticLight() {
        DispatchQueue.main.async {
            let gen = UIImpactFeedbackGenerator(style: .light)
            gen.prepare()
            gen.impactOccurred()
        }
    }

    static func hapticSuccess() {
        DispatchQueue.main.async {
            let gen = UINotificationFeedbackGenerator()
            gen.prepare()
            gen.notificationOccurred(.success)
        }
    }

    private static func mapLAError(_ error: Error?) -> BiometricAuthOutcome {
        guard let nsErr = error as NSError?, nsErr.domain == LAErrorDomain,
              let code = LAError.Code(rawValue: nsErr.code) else {
            return .failed
        }
        switch code {
        case .userCancel, .appCancel, .systemCancel:
            return .cancelled
        case .userFallback:
            return .fallback
        case .biometryLockout:
            return .lockedOut
        case .biometryNotAvailable, .biometryNotEnrolled, .passcodeNotSet:
            return .unavailable
        default:
            return .failed
        }
    }

    static func authenticateDetailed(
        reason: String = t("验证身份以解锁锁匣"),
        completion: @escaping (BiometricAuthOutcome) -> Void
    ) {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            let outcome = mapLAError(error)
            DispatchQueue.main.async {
                completion(outcome == .failed ? .unavailable : outcome)
            }
            return
        }
        setAuthenticating(true)
        context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) { ok, evalError in
            DispatchQueue.main.async {
                setAuthenticating(false)
                if ok {
                    completion(.success)
                } else {
                    completion(mapLAError(evalError))
                }
            }
        }
    }

    static func authenticate(reason: String = t("验证身份以解锁锁匣"), completion: @escaping (Bool) -> Void) {
        authenticateDetailed(reason: reason) { outcome in
            completion(outcome == .success)
        }
    }

    static func isHashedGesturePattern(_ stored: String) -> Bool {
        stored.hasPrefix("gh1:") || stored.hasPrefix("gh2:")
    }

    static func constantTimeEqual(_ a: String, _ b: String) -> Bool {
        let aBytes = Array(a.utf8)
        let bBytes = Array(b.utf8)
        guard aBytes.count == bBytes.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<aBytes.count {
            diff |= aBytes[i] ^ bBytes[i]
        }
        return diff == 0
    }

    static func hashGesturePattern(_ rawPattern: String) -> String {
        guard !rawPattern.isEmpty else { return "" }
        var saltBytes = [UInt8](repeating: 0, count: 16)
        let status = SecRandomCopyBytes(kSecRandomDefault, saltBytes.count, &saltBytes)
        if status != errSecSuccess {
            for i in 0..<saltBytes.count {
                saltBytes[i] = UInt8.random(in: 0...255)
            }
        }
        let saltHex = saltBytes.map { String(format: "%02x", $0) }.joined()
        let payload = Data("suoxia_gesture_v1:\(saltHex):\(rawPattern)".utf8)
        let digest = SHA256.hash(data: payload)
        let hashHex = digest.map { String(format: "%02x", $0) }.joined()
        return "gh1:\(saltHex):\(hashHex)"
    }

    static func verifyGesturePattern(_ input: String, stored: String) -> Bool {
        guard !input.isEmpty, !stored.isEmpty else { return false }
        if stored.hasPrefix("gh1:") {
            let parts = stored.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 3, !parts[1].isEmpty, !parts[2].isEmpty else { return false }
            let payload = Data("suoxia_gesture_v1:\(parts[1]):\(input)".utf8)
            let digest = SHA256.hash(data: payload)
            let actualHex = digest.map { String(format: "%02x", $0) }.joined()
            return constantTimeEqual(actualHex, parts[2])
        }
        return constantTimeEqual(input, stored)
    }

    static func copySensitive(_ value: String) {
        UIPasteboard.general.setItems(
            [["public.utf8-plain-text": value]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(60)]
        )
    }

    @discardableResult
    static func saveKeychainValue(_ value: String, account: String) -> Bool {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let updateAttrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, updateAttrs as CFDictionary)
        if updateStatus == errSecSuccess {
            return true
        }
        var attrs = query
        attrs[kSecValueData as String] = data
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(attrs as CFDictionary, nil) == errSecSuccess
    }

    @discardableResult
    static func saveBiometricKeychainValue(_ value: String, account: String) -> Bool {
        var cfError: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(
            kCFAllocatorDefault,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            .biometryCurrentSet,
            &cfError
        ) else {
            return false
        }
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var attrs = query
        attrs[kSecValueData as String] = data
        attrs[kSecAttrAccessControl as String] = access
        return SecItemAdd(attrs as CFDictionary, nil) == errSecSuccess
    }

    static func hasKeychainItem(account: String) -> Bool {
        let ctx = LAContext()
        ctx.interactionNotAllowed = true
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecUseAuthenticationContext as String: ctx
        ]
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        return status == errSecSuccess || status == errSecInteractionNotAllowed
    }

    static func loadBiometricKeychainValue(
        account: String,
        reason: String = t("验证身份以解锁锁匣"),
        completion: @escaping (Result<String, BiometricAuthOutcome>) -> Void
    ) {
        let ctx = LAContext()
        ctx.localizedReason = reason
        setAuthenticating(true)
        DispatchQueue.global(qos: .userInitiated).async {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne,
                kSecUseAuthenticationContext as String: ctx
            ]
            var result: AnyObject?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            DispatchQueue.main.async {
                setAuthenticating(false)
                if status == errSecSuccess, let data = result as? Data, let value = String(data: data, encoding: .utf8), !value.isEmpty {
                    completion(.success(value))
                    return
                }
                switch status {
                case errSecUserCanceled:
                    completion(.failure(.cancelled))
                case errSecItemNotFound:
                    completion(.failure(.unavailable))
                case errSecAuthFailed:
                    completion(.failure(.failed))
                default:
                    completion(.failure(.fallback))
                }
            }
        }
    }

    static func loadKeychainValue(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func deleteKeychainValue(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
