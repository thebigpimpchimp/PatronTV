import Foundation
import Observation
import Security

/// The signed-in session, the open post and the watch history, shared through the environment.
@MainActor
@Observable
final class AppModel {
    private(set) var api: PatreonAPI?
    private(set) var accountName: String?
    private(set) var signInNotice: String?
    var openedPost: Post?
    let history = WatchHistory()

    init() {
        #if DEBUG
        // For the Simulator: set PATREON_SESSION_ID in the scheme's environment variables.
        if let injected = ProcessInfo.processInfo.environment["PATREON_SESSION_ID"],
           let sessionID = Self.sessionID(from: injected) {
            SessionKeychain.save(sessionID)
        }
        #endif
        if let sessionID = SessionKeychain.load() {
            api = PatreonAPI(sessionID: sessionID)
        }
    }

    func signIn(with pastedText: String) async throws {
        guard let sessionID = Self.sessionID(from: pastedText) else { throw PatreonError.invalidSessionText }
        let candidate = PatreonAPI(sessionID: sessionID)
        accountName = try await candidate.accountName()
        SessionKeychain.save(sessionID)
        signInNotice = nil
        api = candidate
    }

    /// Confirms the saved session on launch. Being offline doesn't sign anyone out.
    func refreshAccount() async {
        guard let api else { return }
        do {
            accountName = try await api.accountName()
        } catch PatreonError.signedOut {
            endSession(notice: "Your Patreon session has ended. Paste a new one to carry on where you left off.")
        } catch {
            // The feed reports its own connection errors.
        }
    }

    func signOut() {
        history.clear()
        endSession(notice: nil)
    }

    private func endSession(notice: String?) {
        SessionKeychain.delete()
        accountName = nil
        openedPost = nil
        signInNotice = notice
        api = nil
    }

    /// Accepts the bare cookie value, "session_id=…", or a whole Cookie header.
    static func sessionID(from pastedText: String) -> String? {
        let parts = pastedText
            .split(separator: ";")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let prefix = "session_id="
        let value = parts.first { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
            ?? pastedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.count >= 16,
              value.allSatisfy({ $0.isASCII && !$0.isWhitespace && $0 != ";" && $0 != "\"" })
        else { return nil }
        return value
    }
}

/// Keeps the session cookie in this Apple TV's Keychain only. It isn't synced or backed up.
enum SessionKeychain {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "PatronTV",
        kSecAttrAccount as String: "session_id",
    ]

    static func save(_ sessionID: String) {
        delete()
        var item = query
        item[kSecValueData as String] = Data(sessionID.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        if status != errSecSuccess { print("Keychain save failed: \(status)") }
    }

    static func load() -> String? {
        var request = query
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete() {
        SecItemDelete(query as CFDictionary)
    }
}

/// Resume positions, stored on this Apple TV.
@MainActor
@Observable
final class WatchHistory {
    struct Entry: Codable {
        let post: Post
        let position: Double
        let duration: Double
        let updatedAt: Date

        var fraction: Double { min(max(position / duration, 0), 1) }
        var isFinished: Bool { fraction > 0.95 }
    }

    private static let key = "watchHistory"
    /// tvOS caps UserDefaults at about 500 KB, so keep only the most recent entries.
    private static let limit = 100

    private(set) var entries: [String: Entry] = [:]

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([String: Entry].self, from: data) {
            entries = saved
        }
    }

    var continueWatching: [Post] {
        entries.values
            .filter { !$0.isFinished }
            .sorted { $0.updatedAt > $1.updatedAt }
            .prefix(10)
            .map(\.post)
    }

    func resumePosition(for post: Post) -> Double? {
        guard let entry = entries[post.id], !entry.isFinished else { return nil }
        return entry.position
    }

    func record(_ post: Post, position: Double, duration: Double) {
        guard duration.isFinite, duration > 0, position.isFinite, position > 10 else { return }
        entries[post.id] = Entry(post: post, position: position, duration: duration, updatedAt: .now)
        if entries.count > Self.limit, let oldest = entries.min(by: { $0.value.updatedAt < $1.value.updatedAt }) {
            entries[oldest.key] = nil
        }
        save()
    }

    func clear() {
        entries = [:]
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }
}
