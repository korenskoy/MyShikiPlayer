import Foundation

struct TranslationOption: Identifiable, Hashable, Sendable {
  struct Identifier: Hashable, Sendable {
    let provider: SourceProvider
    let studioId: Int
  }

  let provider: SourceProvider
  let studioId: Int
  let author: String?
  let language: String
  let kind: String
  let edition: String?
  private(set) var episodeType: String?
  var id: Identifier { Identifier(provider: provider, studioId: studioId) }
  var title: String { author ?? "Автор не указан · №\(studioId)" }

  init(provider: SourceProvider, studioId: Int, author: String?, language: String, kind: String, edition: String? = nil) {
    self.provider = provider
    self.studioId = studioId
    let name = author?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    self.author = name.isEmpty ? nil : name
    self.language = language
    self.kind = kind
    self.edition = edition
  }

  init(_ entry: KodikCatalogEntry) {
    let kind: String
    switch entry.translation.kind {
    case .voice: kind = "озвучка"
    case .subtitles: kind = "субтитры"
    case nil: kind = "перевод"
    }

    self.init(provider: .kodik, studioId: entry.translation.id, author: entry.translation.title, language: "ru", kind: kind)
  }

  init?(_ entry: ShikicinemaEntry) {
    guard let id = entry.anime365TranslationId else { return nil }
    self.init(provider: .anime365, studioId: id, author: entry.author, language: entry.language, kind: entry.kind, edition: entry.edition)
    episodeType = entry.episodeType
  }
}
