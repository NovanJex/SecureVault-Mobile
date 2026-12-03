import CryptoKit
import Foundation
import LocalAuthentication
import Security
import UIKit

enum KeychainAndBiometrics {
    private static let service = "app.suoxia.vault.keychain"

    static var biometryType: LABiometryType {
        let context = LAContext()
        var error: NSError?
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        return context.biometryType
    }

    static func authenticate(reason: String = t("验证身份以解锁锁匣"), completion: @escaping (Bool) -> Void) {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            DispatchQueue.main.async { completion(false) }
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) { ok, _ in
            DispatchQueue.main.async { completion(ok) }
        }
    }

    static func isHashedGesturePattern(_ stored: String) -> Bool {
        stored.hasPrefix("gh1:")
    }

    private static func constantTimeEqual(_ a: String, _ b: String) -> Bool {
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

    static func saveKeychainValue(_ value: String, account: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var attrs = query
        attrs[kSecValueData as String] = data
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(attrs as CFDictionary, nil)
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
