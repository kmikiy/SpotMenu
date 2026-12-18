import AppKit
import CryptoKit
import Foundation
import Security

class SpotifyAuthManager: ObservableObject {
    static let shared = SpotifyAuthManager()

    private var clientID: String? {
        UserDefaults.standard.string(forKey: "spotify.clientID")
    }
    private let redirectURI = "com.github.kmikiy.spotmenu://callback"
    private let tokenURL = "https://accounts.spotify.com/api/token"
    private let authURL = "https://accounts.spotify.com/authorize"

    private let keychainService = "com.github.kmikiy.spotmenu.spotify.auth"
    private let accessTokenKey = "accessToken"
    private let refreshTokenKey = "refreshToken"
    private let expiryDateKey = "tokenExpiry"

    @Published var didAuthenticate = false
    /// Why the last request failed, shown in the login window.
    @Published var errorMessage: String?

    // MARK: - Public Interface

    func startAuthentication() {
        guard let clientID = clientID, !clientID.isEmpty else {
            print("Missing Spotify Client ID")
            return
        }

        errorMessage = nil
        let codeVerifier = generateCodeVerifier()
        UserDefaults.standard.set(codeVerifier, forKey: "spotify.codeVerifier")
        let codeChallenge = codeChallengeSHA256(codeVerifier)

        var components = URLComponents(string: authURL)!
        components.queryItems = [
            .init(name: "client_id", value: clientID),
            .init(name: "response_type", value: "code"),
            .init(name: "redirect_uri", value: redirectURI),
            .init(
                name: "scope",
                value: "user-library-read user-library-modify"
            ),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "code_challenge", value: codeChallenge),
        ]

        if let url = components.url {
            NSWorkspace.shared.open(url)
        }
    }

    /// A login only works with the Client ID it was made with.
    func logOut() {
        deleteKeychain(key: accessTokenKey)
        deleteKeychain(key: refreshTokenKey)
        UserDefaults.standard.removeObject(forKey: expiryDateKey)
        errorMessage = nil
        didAuthenticate = false
    }

    func handleRedirect(url: URL) {
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems
        if let error = query?.first(where: { $0.name == "error" })?.value {
            report("Spotify did not log you in: \(error)")
        }
        guard
            url.scheme == "com.github.kmikiy.spotmenu",
            let code = query?.first(where: { $0.name == "code" })?.value,
            let codeVerifier = UserDefaults.standard.string(
                forKey: "spotify.codeVerifier"
            )
        else { return }

        // Clean up after use
        UserDefaults.standard.removeObject(forKey: "spotify.codeVerifier")

        requestAccessToken(code: code, codeVerifier: codeVerifier)
    }

    func getAccessToken(completion: @escaping (String?) -> Void) {
        guard let expiry = loadDate(key: expiryDateKey),
            expiry > Date(),
            let token = loadKeychain(key: accessTokenKey)
        else {
            refreshAccessToken(completion: completion)
            return
        }

        completion(token)
    }

    func checkAuthenticationStatus(completion: @escaping (Bool) -> Void) {
        getAccessToken { token in
            completion(token != nil)
        }
    }

    // MARK: - Spotify Liked Songs API

    func checkIfTrackIsLiked(
        trackID: String,
        completion: @escaping (Bool?) -> Void
    ) {
        library("GET", "/contains", trackID: trackID) { data in
            completion(
                data.flatMap { try? JSONDecoder().decode([Bool].self, from: $0) }?
                    .first
            )
        }
    }

    func addTrackToLiked(trackID: String, completion: ((Bool) -> Void)? = nil) {
        library("PUT", trackID: trackID) { completion?($0 != nil) }
    }

    func removeTrackFromLiked(
        trackID: String,
        completion: ((Bool) -> Void)? = nil
    ) {
        library("DELETE", trackID: trackID) { completion?($0 != nil) }
    }

    /// Answers with the response body, or nil when not logged in or refused.
    private func library(
        _ method: String,
        _ path: String = "",
        trackID: String,
        completion: @escaping (Data?) -> Void
    ) {
        getAccessToken { token in
            var components = URLComponents(
                string: "https://api.spotify.com/v1/me/library\(path)"
            )!
            components.queryItems = [
                .init(name: "uris", value: "spotify:track:\(trackID)")
            ]
            guard let token = token, let url = components.url else {
                completion(nil)
                return
            }

            var request = URLRequest(url: url)
            request.httpMethod = method
            request.setValue(
                "Bearer \(token)",
                forHTTPHeaderField: "Authorization"
            )

            URLSession.shared.dataTask(with: request) { data, response, error in
                let status = (response as? HTTPURLResponse)?.statusCode
                // Revoked early: the next call gets a new token.
                if status == 401 {
                    UserDefaults.standard.removeObject(
                        forKey: self.expiryDateKey
                    )
                }
                let succeeded = status == 200
                self.report(
                    succeeded ? nil : Self.reason(data, response, error)
                )
                completion(succeeded ? data ?? Data() : nil)
            }.resume()
        }
    }

    private func report(_ message: String?) {
        DispatchQueue.main.async { self.errorMessage = message }
    }

    /// What Spotify said went wrong, in its own words when it gives any.
    static func reason(_ data: Data?, _ response: URLResponse?, _ error: Error?)
        -> String
    {
        if let error = error { return error.localizedDescription }

        let body = data ?? Data()
        let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
        let text = String(decoding: body.prefix(200), as: UTF8.self)
        let message =
            (json?["error"] as? [String: Any])?["message"] as? String
            ?? json?["error_description"] as? String
            ?? json?["error"] as? String
            ?? (text.isEmpty || text.hasPrefix("<") || json != nil
                ? "No reason given" : text)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        return "Spotify refused the request (\(status)): \(message)"
    }

    // MARK: - Private Logic

    private func requestAccessToken(code: String, codeVerifier: String) {
        guard let clientID = clientID, !clientID.isEmpty else {
            print("Missing Spotify Client ID")
            return
        }

        var request = URLRequest(url: URL(string: tokenURL)!)
        request.httpMethod = "POST"

        let bodyParams = [
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": redirectURI,
            "client_id": clientID,
            "code_verifier": codeVerifier,
        ]

        request.httpBody =
            bodyParams
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: "&")
            .data(using: .utf8)

        request.setValue(
            "application/x-www-form-urlencoded",
            forHTTPHeaderField: "Content-Type"
        )

        URLSession.shared.dataTask(with: request) { data, response, error in
            guard let data = data,
                let json = try? JSONSerialization.jsonObject(with: data)
                    as? [String: Any],
                let accessToken = json["access_token"] as? String,
                let refreshToken = json["refresh_token"] as? String,
                let expiresIn = json["expires_in"] as? Double
            else {
                self.report(Self.reason(data, response, error))
                DispatchQueue.main.async { self.didAuthenticate = false }
                return
            }

            self.saveKeychain(key: self.accessTokenKey, value: accessToken)
            self.saveKeychain(key: self.refreshTokenKey, value: refreshToken)
            self.saveDate(
                key: self.expiryDateKey,
                value: Date().addingTimeInterval(expiresIn)
            )

            DispatchQueue.main.async {
                self.errorMessage = nil
                self.didAuthenticate = true
            }
        }.resume()
    }

    private func refreshAccessToken(completion: @escaping (String?) -> Void) {
        guard let refreshToken = loadKeychain(key: refreshTokenKey),
            let clientID = clientID, !clientID.isEmpty
        else {
            completion(nil)
            return
        }

        var request = URLRequest(url: URL(string: tokenURL)!)
        request.httpMethod = "POST"

        let bodyParams = [
            "grant_type": "refresh_token",
            "refresh_token": refreshToken,
            "client_id": clientID,
        ]

        request.httpBody =
            bodyParams
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: "&")
            .data(using: .utf8)

        request.setValue(
            "application/x-www-form-urlencoded",
            forHTTPHeaderField: "Content-Type"
        )

        URLSession.shared.dataTask(with: request) { data, response, error in
            guard let data = data,
                let json = try? JSONSerialization.jsonObject(with: data)
                    as? [String: Any],
                let accessToken = json["access_token"] as? String
            else {
                self.report(Self.reason(data, response, error))
                completion(nil)
                return
            }

            self.saveKeychain(key: self.accessTokenKey, value: accessToken)

            if let newRefreshToken = json["refresh_token"] as? String {
                self.saveKeychain(
                    key: self.refreshTokenKey,
                    value: newRefreshToken
                )
            }

            if let expiresIn = json["expires_in"] as? Double {
                self.saveDate(
                    key: self.expiryDateKey,
                    value: Date().addingTimeInterval(expiresIn)
                )
            }

            DispatchQueue.main.async {
                completion(accessToken)
            }
        }.resume()
    }

    // MARK: - PKCE Utility

    private func generateCodeVerifier() -> String {
        let bytes = [UInt8].random(count: 64)
        return Data(bytes).base64URLEncodedString()
    }

    private func codeChallengeSHA256(_ verifier: String) -> String {
        let data = Data(verifier.utf8)
        let hash = SHA256.hash(data: data)
        return Data(hash).base64URLEncodedString()
    }
}

// MARK: - Secure Storage Helpers

extension SpotifyAuthManager {
    private func saveKeychain(key: String, value: String) {
        #if DEBUG
            UserDefaults.standard.set(value, forKey: "dev.\(key)")
        #else
            deleteKeychain(key: key)
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: keychainService,
                kSecAttrAccount as String: key,
                kSecValueData as String: Data(value.utf8),
                kSecAttrAccessible as String:
                    kSecAttrAccessibleAfterFirstUnlock,
            ]
            SecItemAdd(query as CFDictionary, nil)
        #endif
    }

    private func deleteKeychain(key: String) {
        #if DEBUG
            UserDefaults.standard.removeObject(forKey: "dev.\(key)")
        #else
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: keychainService,
                kSecAttrAccount as String: key,
            ]
            SecItemDelete(query as CFDictionary)
        #endif
    }

    private func loadKeychain(key: String) -> String? {
        #if DEBUG
            return UserDefaults.standard.string(forKey: "dev.\(key)")
        #else
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: keychainService,
                kSecAttrAccount as String: key,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne,
            ]

            var result: AnyObject?
            let status = SecItemCopyMatching(query as CFDictionary, &result)

            if status == errSecSuccess,
                let data = result as? Data,
                let string = String(data: data, encoding: .utf8)
            {
                return string
            } else {
                return nil
            }
        #endif
    }

    private func saveDate(key: String, value: Date) {
        UserDefaults.standard.set(value, forKey: key)
    }

    private func loadDate(key: String) -> Date? {
        UserDefaults.standard.object(forKey: key) as? Date
    }
}

// MARK: - Utility Extensions

extension Data {
    func base64URLEncodedString() -> String {
        return self.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

extension Array where Element == UInt8 {
    static func random(count: Int) -> [UInt8] {
        (0..<count).map { _ in UInt8.random(in: 0...255) }
    }
}
