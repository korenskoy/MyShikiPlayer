//
//  AnimePersonREST.swift
//  MyShikiPlayer
//
//  REST model for `/api/people/{id}` (roles and works).
//

import Foundation

struct AnimePersonREST: Codable, Sendable, Equatable {
    let id: Int
    let name: String
    let russian: String?
    let image: AnimeImageURLs?
    let url: String?
    let roles: [AnimePersonRoleREST]?
    let works: [AnimePersonWorkREST]?
}

struct AnimePersonRoleREST: Codable, Sendable, Equatable {
    let characters: [AnimeRolePersonREST]?
    let animes: [AnimeListItem]?
}

struct AnimePersonWorkREST: Codable, Sendable, Equatable {
    let anime: AnimeListItem?
    let role: String?
    let manga: AnimePersonWorkMangaREST?
}

struct AnimePersonWorkMangaREST: Codable, Sendable, Equatable {
    let id: Int?
    let name: String?
    let russian: String?
    let kind: String?
    var url: String?

    var displayTitle: String? {
        if let russian = russian?.trimmingCharacters(in: .whitespacesAndNewlines), !russian.isEmpty {
            return russian
        }
        if let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return name
        }
        if let id { return "\(typeLabel) #\(id)" }
        return nil
    }

    var isRanobe: Bool { ShikimoriMangaKind.isRanobe(kind) }
    var typeLabel: String { ShikimoriMangaKind.displayName(kind: kind, fallback: "Манга") }

    func publicURL(configuration: ShikimoriConfiguration) -> URL? {
        guard let id, let path = ShikimoriMangaKind.path(kind: kind, id: id, source: url) else { return nil }
        return ShikimoriURL.publicWeb(path: path, configuration: configuration)
    }
}

extension AnimePersonREST {
    var displayName: String {
        if let russian = russian?.trimmingCharacters(in: .whitespacesAndNewlines), !russian.isEmpty {
            return russian
        }
        return name
    }
}
