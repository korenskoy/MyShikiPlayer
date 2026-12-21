#if DEBUG
import Foundation

extension ShikicinemaFixture {
  @MainActor static func loadFranchise(animeId: Int) async throws -> AnimeFranchiseREST? {
    let arguments = ProcessInfo.processInfo.arguments
    guard arguments.contains("-franchise-ui-test") else {
      return (enabled || LibraryFixture.detailsEnabled)
        ? AnimeFranchiseREST(currentId: animeId, links: [], nodes: []) : nil
    }
    if arguments.contains("-franchise-error-ui-test") {
      throw URLError(.notConnectedToInternet)
    }
    let current = AnimeListItem(
      id: animeId, name: "Offline", russian: "Тестовый сериал", image: nil, url: nil,
      kind: "tv", score: "7.5", status: "released", episodes: 12, episodesAired: 12,
      airedOn: "2020-01-01", releasedOn: "2020-01-01"
    )
    return AnimeFranchiseREST(
      currentId: animeId,
      links: [
        AnimeFranchiseLinkREST(sourceId: animeId, targetId: 201, relation: "sequel"),
        AnimeFranchiseLinkREST(sourceId: 201, targetId: animeId, relation: "prequel"),
        AnimeFranchiseLinkREST(sourceId: 201, targetId: 203, relation: "sequel"),
        AnimeFranchiseLinkREST(sourceId: animeId, targetId: 202, relation: "side story"),
      ],
      nodes: [current, Self.franchisePart2, Self.franchiseSide, Self.franchisePart3]
    )
  }

  static let actor601 = AnimeRolePersonREST(
    id: 601, name: "Junko Takeuchi", russian: "Дзюнко Такэути", image: nil, url: nil
  )

  static let actor602 = AnimeRolePersonREST(
    id: 602, name: "Chie Nakamura", russian: "Тиэ Накамура", image: nil, url: nil
  )

  @MainActor static func loadCharacter(characterId: Int) async throws -> AnimeCharacterREST? {
    let arguments = ProcessInfo.processInfo.arguments
    if arguments.contains("-character-error-ui-test") {
      throw URLError(.notConnectedToInternet)
    }
    guard arguments.contains("-roles-ui-test") || arguments.contains("-entity-ui-test") else {
      return nil
    }
    let name: String?
    let russian: String?
    let seyu: [AnimeRolePersonREST]
    let animes: [AnimeListItem]
    switch characterId {
    case 501:
      name = "Naruto Uzumaki"
      russian = "Наруто Узумаки"
      seyu = [Self.actor601]
      animes = [Self.franchisePart2]
    case 502:
      name = "Sasuke Uchiha"
      russian = "Саске Учиха"
      seyu = []
      animes = [Self.franchisePart3]
    case 503:
      name = "Hayato Date"
      russian = "Хаято Датэ"
      seyu = []
      animes = [Self.franchisePart2]
    case 504:
      name = "Sakura Haruno"
      russian = "Сакура Харуно"
      seyu = [Self.actor602]
      animes = []
    default:
      name = nil
      russian = nil
      seyu = []
      animes = []
    }
    return AnimeCharacterREST(
      id: characterId, name: name, russian: russian, image: nil, url: nil,
      seyu: seyu, animes: animes
    )
  }

  @MainActor static func loadPerson(personId: Int) async throws -> AnimePersonREST? {
    let arguments = ProcessInfo.processInfo.arguments
    if arguments.contains("-person-error-ui-test") {
      throw URLError(.notConnectedToInternet)
    }
    guard arguments.contains("-roles-ui-test") || arguments.contains("-entity-ui-test") else {
      return nil
    }
    switch personId {
    case 601:
      let character = AnimeRolePersonREST(
        id: 501, name: "Naruto Uzumaki", russian: "Наруто Узумаки", image: nil, url: nil
      )
      return AnimePersonREST(
        id: 601, name: "Junko Takeuchi", russian: "Дзюнко Такэути", image: nil, url: nil,
        roles: [AnimePersonRoleREST(
          characters: [character],
          animes: [Self.franchisePart2, Self.franchisePart3]
        )],
        works: [
          AnimePersonWorkREST(anime: Self.franchisePart3, role: "Сэйю", manga: nil),
          AnimePersonWorkREST(
            anime: nil,
            role: "Автор",
            manga: AnimePersonWorkMangaREST(
              id: 70, name: "Manga Offline", russian: "Манга офлайн", kind: "manga"
            )
          ),
        ]
      )
    case 503:
      return AnimePersonREST(
        id: 503, name: "Hayato Date", russian: "Хаято Датэ", image: nil, url: nil,
        roles: [AnimePersonRoleREST(characters: [], animes: [Self.franchisePart2])],
        works: [AnimePersonWorkREST(anime: Self.franchisePart2, role: "Режиссёр", manga: nil)]
      )
    default:
      return AnimePersonREST(
        id: personId, name: "Person \(personId)", russian: nil, image: nil, url: nil,
        roles: [], works: []
      )
    }
  }

  static let franchisePart2 = AnimeListItem(
    id: 201, name: "Main Line 2", russian: "Основная линия 2", image: nil, url: nil,
    kind: "tv", score: "8.0", status: "released", episodes: 12, episodesAired: 12,
    airedOn: "2021-01-01", releasedOn: "2021-01-01"
  )

  static let franchiseSide = AnimeListItem(
    id: 202, name: "Side Story", russian: "Побочная ветка", image: nil, url: nil,
    kind: "special", score: "7.0", status: "released", episodes: 1, episodesAired: 1,
    airedOn: "2021-06-01", releasedOn: "2021-06-01"
  )

  static let franchisePart3 = AnimeListItem(
    id: 203, name: "Main Line 3", russian: "Основная линия 3", image: nil, url: nil,
    kind: "tv", score: "8.2", status: "released", episodes: 12, episodesAired: 12,
    airedOn: "2022-01-01", releasedOn: "2022-01-01"
  )
}
#endif
