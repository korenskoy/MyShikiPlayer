//
//  GenreStudio.swift
//  MyShikiPlayer
//

import Foundation

/// Reference entry returned by `GET /api/genres`.
struct Genre: Codable, Sendable, Equatable, Identifiable {
    let id: Int
    let name: String
    let russian: String?
    let kind: String?
    let entryType: String?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case russian
        case kind
        case entryType = "entry_type"
    }

    var displayName: String {
        if let russian, !russian.isEmpty { return russian }
        return name
    }
}

enum GenreV2Category: String, CaseIterable, Hashable, Sendable {
    case genre
    case theme
    case demographic

    var title: String {
        switch self {
        case .genre: return "Жанры"
        case .theme: return "Темы"
        case .demographic: return "Аудитория"
        }
    }

    var exclusionNoun: String {
        switch self {
        case .genre: return "жанра"
        case .theme: return "темы"
        case .demographic: return "аудитории"
        }
    }
}

/// Reference entry returned by GraphQL `genres(entryType: Anime)`.
/// Its string id lives in a separate namespace from the legacy REST `Genre` id.
struct GenreV2: Codable, Sendable, Equatable, Identifiable {
    let id: String
    let name: String
    let russian: String?
    let kind: String?

    var displayName: String {
        if let russian, !russian.isEmpty { return russian }
        return name
    }

    var category: GenreV2Category {
        GenreV2Category(rawValue: kind?.lowercased() ?? "") ?? .genre
    }

    var exclusionLabel: String {
        "Без \(category.exclusionNoun) «\(displayName)»"
    }
}

/// Reference entry returned by `GET /api/studios`.
struct Studio: Codable, Sendable, Equatable, Identifiable {
    let id: Int
    let name: String
    let filteredName: String?
    let real: Bool?
    let image: String?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case filteredName = "filtered_name"
        case real
        case image
    }

    var displayName: String {
        if let filteredName, !filteredName.isEmpty { return filteredName }
        return name
    }
}
