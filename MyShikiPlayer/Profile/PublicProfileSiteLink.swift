//
//  PublicProfileSiteLink.swift
//  MyShikiPlayer
//
//  Resolves the loaded profile.url into a safe Shikimori website link.
//  The app never mutates friendship/ignore state itself.
//

import Foundation

enum PublicProfileSiteLink {
    private static let reservedSegments: Set<String> = [
        "about", "animes", "api", "characters", "clubs", "collections", "critiques", "dmca",
        "favorites", "favourites", "favicon.ico", "forum", "friends", "history", "ignores",
        "login", "logout", "mangas", "messages", "notifications", "oauth", "people", "privacy",
        "profile", "profiles", "ranobe", "register", "reviews", "robots.txt", "search", "settings",
        "sign_in", "sign_up", "signup", "support", "terms", "topics", "user", "users",
    ]

    static func manageURL(
        profile: UserProfile?,
        userId: Int,
        currentUserId: Int?,
        configuration: ShikimoriConfiguration
    ) -> URL? {
        guard let profile, userId > 0, profile.id == userId,
              currentUserId != userId,
              let raw = profile.url?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        guard !raw.contains("?"), !raw.contains("#"), !raw.contains("\\"),
              !raw.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            return nil
        }

        let encodedPath: String
        if raw.lowercased().hasPrefix("https://") {
            guard let components = URLComponents(string: raw),
                  components.scheme?.lowercased() == "https",
                  components.user == nil, components.password == nil,
                  components.port == nil || components.port == 443,
                  components.query == nil, components.fragment == nil,
                  let rawHost = components.host?.lowercased(),
                  ShikimoriHostsStore.knownMirrors.contains(rawHost) else {
                return nil
            }
            encodedPath = components.percentEncodedPath
        } else if raw.hasPrefix("/") {
            guard !raw.hasPrefix("//") else { return nil }
            encodedPath = raw
        } else {
            return nil
        }

        guard let segment = safeSegment(from: encodedPath, nickname: profile.nickname) else { return nil }

        return ShikimoriURL.publicWeb(path: "/\(segment)", configuration: configuration)
    }

    private static func safeSegment(from encodedPath: String, nickname: String) -> String? {
        guard encodedPath.hasPrefix("/"), !encodedPath.hasPrefix("//") else { return nil }
        let remainder = String(encodedPath.dropFirst())
        guard !remainder.isEmpty, !remainder.contains("/"),
              let decoded = remainder.replacingOccurrences(of: "+", with: " ").removingPercentEncoding,
              decoded.caseInsensitiveCompare(nickname) == .orderedSame,
              !decoded.isEmpty,
              decoded == decoded.trimmingCharacters(in: .whitespacesAndNewlines),
              decoded != ".", decoded != "..",
              !decoded.contains("/"), !decoded.contains("\\"),
              !decoded.contains("?"), !decoded.contains("#"),
              !decoded.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
              !reservedSegments.contains(decoded.lowercased()) else { return nil }

        let allowed = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
        )

        return decoded.addingPercentEncoding(withAllowedCharacters: allowed)?.replacingOccurrences(of: "%20", with: "+")
    }
}
