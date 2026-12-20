//
//  AnimeRoleREST.swift
//  MyShikiPlayer
//
//  REST models for `/api/animes/{id}/roles` and `/api/characters/{id}`.
//

import Foundation

struct AnimeRoleREST: Codable, Sendable, Equatable {
    let roles: [String]?
    let rolesRussian: [String]?
    let character: AnimeRolePersonREST?
    let person: AnimeRolePersonREST?
}

struct AnimeRolePersonREST: Codable, Sendable, Equatable {
    let id: Int
    let name: String
    let russian: String?
    let image: AnimeImageURLs?
    let url: String?
}

struct AnimeCharacterREST: Codable, Sendable, Equatable {
    let id: Int?
    let name: String?
    let russian: String?
    let image: AnimeImageURLs?
    let url: String?
    let seyu: [AnimeRolePersonREST]?
    /// Works where the character appears (returned by `/api/characters/{id}`).
    var animes: [AnimeListItem]? = nil
}

extension AnimeRoleREST {
    var identityKey: String? {
        if let character { return "c\(character.id)" }
        if let person { return "p\(person.id)" }
        return nil
    }

    var stableID: String { identityKey ?? "empty" }

    var isMainCharacter: Bool {
        character != nil && roles?.contains("Main") == true
    }

    var isDirector: Bool {
        person != nil && roles?.contains("Director") == true
    }

    var displayPerson: AnimeRolePersonREST? { character ?? person }

    var displayName: String { displayPerson?.displayName ?? "—" }

    var originalName: String { displayPerson?.name ?? "" }

    var roleLabels: [String] {
        let russian = (rolesRussian ?? []).filter {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        if !russian.isEmpty {
            return russian.map { role in
                switch role {
                case "Main": return "Главный герой"
                case "Supporting": return "Второй план"
                default: return role
                }
            }
        }
        return (roles ?? []).filter {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    var roleLabelsText: String { roleLabels.joined(separator: ", ") }
}

extension AnimeRolePersonREST {
    var displayName: String {
        if let russian = russian?.trimmingCharacters(in: .whitespacesAndNewlines), !russian.isEmpty {
            return russian
        }
        return name
    }

    var avatarURL: URL? {
        let raw = image?.preview ?? image?.x96 ?? image?.original ?? image?.x48
        guard let raw, !raw.isEmpty, !raw.contains("missing_") else { return nil }
        guard let url = raw.shikimoriResolvedURL, url.scheme == "https" else { return nil }
        return url
    }
}
