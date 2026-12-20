//
//  MangaREST.swift
//  MyShikiPlayer
//
//  REST model for `/api/mangas` and `/api/ranobe` search results and shared
//  kind-aware Shikimori links.
//

import Foundation

enum ShikimoriMangaKind {
    static func isRanobe(_ kind: String?) -> Bool {
        switch normalized(kind) {
        case "novel", "light_novel": return true
        default: return false
        }
    }

    static func displayName(kind: String?, fallback: String) -> String {
        switch normalized(kind) {
        case "manga": return "Манга"
        case "manhwa": return "Манхва"
        case "manhua": return "Маньхуа"
        case "one_shot": return "Ваншот"
        case "doujin": return "Додзинси"
        case "novel", "light_novel": return "Ранобэ"
        default: return fallback
        }
    }

    static func path(kind: String?, id: Int, source: String?) -> String? {
        guard id > 0 else { return nil }

        // Shikimori can require a letter prefix, e.g. /ranobe/z21479.
        let base = isRanobe(kind) ? "/ranobe/" : "/mangas/"
        let fallback = base + String(id)
        guard let source, source.hasPrefix(base) else { return fallback }

        let key = source.dropFirst(base.count).prefix { $0 != "-" }
        let prefix = key.prefix { $0.isASCII && $0.isLowercase && $0.isLetter }
        guard key.dropFirst(prefix.count) == String(id) else { return fallback }

        return base + key
    }

    private static func normalized(_ value: String?) -> String {
        guard let value else { return "" }
        return value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: "-", with: "_")
    }
}

struct MangaREST: Codable, Sendable, Equatable, Identifiable, BilingualTitleModel {
    let id: Int
    let name: String
    let russian: String?
    let image: AnimeImageURLs?
    let url: String?
    let kind: String?
    let volumes: Int?
    let chapters: Int?

    var titleRussian: String? { russian }
    var titleRomaji: String? { name }

    func typeLabel(fallback: String) -> String {
        ShikimoriMangaKind.displayName(kind: kind, fallback: fallback)
    }

    var countsLabel: String? {
        var parts: [String] = []
        if let chapters, chapters > 0 {
            parts.append("Глав: \(chapters)")
        }
        if let volumes, volumes > 0 {
            parts.append("Томов: \(volumes)")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    func metaText(fallbackType: String) -> String {
        let type = typeLabel(fallback: fallbackType)
        guard let countsLabel else { return type }
        return "\(type) · \(countsLabel)"
    }

    func publicURL(
        configuration: ShikimoriConfiguration,
        fallbackIsRanobe: Bool = false
    ) -> URL? {
        let resolvedKind = kind ?? (fallbackIsRanobe ? "light_novel" : nil)
        guard let path = ShikimoriMangaKind.path(kind: resolvedKind, id: id, source: url) else { return nil }
        return ShikimoriURL.publicWeb(path: path, configuration: configuration)
    }
}
