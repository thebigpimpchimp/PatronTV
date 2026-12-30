import Foundation
import Security

/// The Patreon cookies this app needs: the session itself, and the ID Patreon gives a device
/// so it recognises this Apple TV next time.
struct PatreonCookies: Codable, Equatable {
    var sessionID: String
    var deviceID: String?

    var header: String {
        [("session_id", sessionID), ("patreon_device_id", deviceID ?? "")]
            .filter { !$0.1.isEmpty }
            .map { "\($0.0)=\($0.1)" }
            .joined(separator: "; ")
    }

    /// Reads the cookies out of a reply, keeping what's already here when the reply has nothing new.
    func updated(from response: HTTPURLResponse) -> PatreonCookies {
        guard let url = response.url, let fields = response.allHeaderFields as? [String: String] else { return self }
        var result = self
        for cookie in HTTPCookie.cookies(withResponseHeaderFields: fields, for: url) where !cookie.value.isEmpty {
            switch cookie.name {
            case "session_id": result.sessionID = cookie.value
            case "patreon_device_id": result.deviceID = cookie.value
            default: break
            }
        }
        return result
    }
}

/// Keeps the session on this Apple TV so it survives closing the app, restarts and updates.
enum SessionStore {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "PatronTV",
        kSecAttrAccount as String: "session",
    ]
    private static let fallbackKey = "savedSession"

    static func save(_ cookies: PatreonCookies) {
        guard let data = try? JSONEncoder().encode(cookies) else { return }
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)

        // Some signing tools leave out the entitlement the Keychain needs, and then nothing is saved.
        // The app's private storage is the next best place, and beats asking for the password every time.
        if keychainData() == data {
            UserDefaults.standard.removeObject(forKey: fallbackKey)
        } else {
            UserDefaults.standard.set(data, forKey: fallbackKey)
        }
    }

    static func load() -> PatreonCookies? {
        guard let data = keychainData() ?? UserDefaults.standard.data(forKey: fallbackKey) else { return nil }
        return try? JSONDecoder().decode(PatreonCookies.self, from: data)
    }

    static func delete() {
        SecItemDelete(query as CFDictionary)
        UserDefaults.standard.removeObject(forKey: fallbackKey)
    }

    private static func keychainData() -> Data? {
        var request = query
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }
}
