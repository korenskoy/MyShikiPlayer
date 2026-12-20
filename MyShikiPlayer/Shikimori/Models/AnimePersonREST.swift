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

    var displayTitle: String? {
        if let russian = russian?.trimmingCharacters(in: .whitespacesAndNewlines), !russian.isEmpty {
            return russian
        }
        if let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return name
        }
        if let id { return "Манга #\(id)" }
        return nil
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
