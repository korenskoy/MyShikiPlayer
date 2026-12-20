//
//  EpisodeUnavailableReasonTests.swift
//  MyShikiPlayerTests
//

import XCTest
@testable import MyShikiPlayer

@MainActor
final class EpisodeUnavailableReasonTests: XCTestCase {
    private func unavailableAvailability() -> EpisodeAvailability {
        EpisodeAvailability(isKnown: true, episodes: [])
    }

    func testDistinguishesNotAiredNoTranslationAndServiceFailure() {
        let aired = EpisodeGridAvailability(
            airedEpisodeCount: 2, nextRelease: nil, failedEpisodes: [], kodikFailed: false
        )
        XCTAssertEqual(
            aired.reason(for: 2, availability: unavailableAvailability()),
            .noTranslation
        )
        XCTAssertEqual(EpisodeAccessReason.noTranslation.explanation, "Перевода пока нет")
        XCTAssertEqual(EpisodeAccessReason.noTranslation.compactLabel, "нет перевода")
        XCTAssertEqual(EpisodeAccessReason.noTranslation.cardLabel, "НЕТ ПЕРЕВОДА")

        let anime365Failed = EpisodeGridAvailability(
            airedEpisodeCount: 2, nextRelease: nil, failedEpisodes: [2], kodikFailed: false
        )
        XCTAssertEqual(
            anime365Failed.reason(for: 2, availability: unavailableAvailability()),
            .serviceFailed
        )
        XCTAssertEqual(anime365Failed.failedService(for: 2), "Anime365")
        XCTAssertTrue(EpisodeAccessReason.serviceFailed.explanation.contains("Сервис"))

        let kodikFailed = EpisodeGridAvailability(
            airedEpisodeCount: 2, nextRelease: nil, failedEpisodes: [], kodikFailed: true
        )
        XCTAssertEqual(
            kodikFailed.reason(for: 2, availability: unavailableAvailability()),
            .serviceFailed
        )
        XCTAssertEqual(kodikFailed.failedService(for: 2), "Kodik")

        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let release = EpisodeRelease(episode: 3, date: date)
        let future = EpisodeGridAvailability(
            airedEpisodeCount: 2, nextRelease: release, failedEpisodes: [3], kodikFailed: true
        )
        XCTAssertEqual(
            future.reason(for: 3, availability: unavailableAvailability()),
            .notAired
        )
        XCTAssertEqual(future.release(for: 3), release)
        XCTAssertNil(future.release(for: 2))
        XCTAssertNil(future.release(for: 4))
        XCTAssertEqual(future.displayedEpisodeCount(2), 3)
        XCTAssertEqual(future.displayedEpisodeCount(5), 5)
        XCTAssertEqual(EpisodeAccessReason.notAired.explanation, "Серия ещё не вышла")
    }

    func testAvailableAlternativesStayPlayableAndHaveNoUnavailableReason() {
        let alternatives = EpisodeAvailability(isKnown: true, episodes: [], alternatives: [2])
        let info = EpisodeGridAvailability(
            airedEpisodeCount: 3, nextRelease: nil, failedEpisodes: [2], kodikFailed: true
        )

        XCTAssertNil(info.reason(for: 2, availability: alternatives))
        XCTAssertNil(info.reason(for: 1, availability: EpisodeAvailability(isKnown: true, episodes: [1])))
    }

    func testReleaseTextIncludesDateAndTime() {
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.timeZone = TimeZone(secondsFromGMT: 0)
        components.year = 2026
        components.month = 12
        components.day = 25
        components.hour = 18
        components.minute = 0
        let date = components.date!

        let text = EpisodeReleaseText.string(from: date, timeZone: TimeZone(secondsFromGMT: 0)!)

        XCTAssertTrue(text.contains("25"))
        XCTAssertTrue(text.contains("18:00"))
    }

    func testViewModelReadsDetailOrStatsReleaseDateAndKnownAiredCount() async throws {
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2099-12-25T15:00:00Z"))
        let detail = try decodeDetail(
            episodes: 5, aired: 2, ongoing: true,
            nextEpisodeAt: "2099-12-25T15:00:00Z"
        )
        let detailVM = await loadVM(detail: detail)

        XCTAssertEqual(detailVM.airedEpisodeCount, 2)
        XCTAssertEqual(detailVM.nextEpisodeRelease, EpisodeRelease(episode: 3, date: date))
        XCTAssertEqual(detailVM.episodeGridAvailability.displayedEpisodeCount(2), 3)

        let noDateDetail = try decodeDetail(episodes: 5, aired: 2, ongoing: true, nextEpisodeAt: nil)
        let stats = try ShikimoriJSON.decoder().decode(
            GraphQLAnimeStatsEntry.self, from: Data(#"{"nextEpisodeAt":"2099-12-25T15:00:00Z"}"#.utf8)
        )
        let statsVM = await loadVM(detail: noDateDetail, stats: stats)
        XCTAssertEqual(statsVM.nextEpisodeRelease, EpisodeRelease(episode: 3, date: date))
    }

    func testGridIncludesAiredEpisodesAndSkipsExpiredOrInvalidNextDates() async throws {
        let detail = try decodeDetail(episodes: 12, aired: 8, ongoing: true, nextEpisodeAt: "2001-01-01T10:00:00Z")
        let viewModel = await loadVM(detail: detail)
        XCTAssertNil(viewModel.nextEpisodeRelease)
        XCTAssertEqual(viewModel.episodeGridAvailability.displayedEpisodeCount(3), 8)

        let invalid = try decodeDetail(episodes: 0, aired: .max, ongoing: true, nextEpisodeAt: "2099-12-25T15:00:00Z")
        let invalidVM = await loadVM(detail: invalid)
        XCTAssertNil(invalidVM.nextEpisodeRelease)
        XCTAssertEqual(invalidVM.gridEpisodeCount, 10_000)
    }

    func testReleasedTitleWithoutAiredCounterUsesPlannedCount() async throws {
        let detail = try decodeDetail(episodes: 12, aired: 0, ongoing: false, nextEpisodeAt: nil)
        let viewModel = await loadVM(detail: detail)

        XCTAssertEqual(viewModel.airedEpisodeCount, 12)
        XCTAssertNil(viewModel.nextEpisodeRelease)
    }

    // MARK: - Helpers

    private func decodeDetail(
        episodes: Int,
        aired: Int,
        ongoing: Bool,
        nextEpisodeAt: String?
    ) throws -> AnimeDetail {
        let next = nextEpisodeAt.map { #","nextEpisodeAt":"\#($0)""# } ?? ""
        let json = """
        {"id":400,"name":"Test","status":"\(ongoing ? "ongoing" : "released")",
        "episodes":\(episodes),"episodesAired":\(aired),"ongoing":\(ongoing)\(next)}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(AnimeDetail.self, from: Data(json.utf8))
    }

    private func loadVM(
        detail: AnimeDetail,
        stats: GraphQLAnimeStatsEntry? = nil
    ) async -> AnimeDetailsViewModel {
        let repo = StubAnimeDetailsRepository()
        repo.snapshotResult = .success(AnimeDetailRepo.Snapshot(
            detail: detail, stats: stats, kodikCatalog: [], screenshots: [], videos: [],
            related: [], franchiseItems: []
        ))
        let viewModel = AnimeDetailsViewModel(
            shikimoriId: detail.id,
            configuration: .testing(),
            currentUserId: nil,
            repository: repo
        )
        await viewModel.load()
        return viewModel
    }
}
