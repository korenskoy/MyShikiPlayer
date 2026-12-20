//
//  UserRateEditorViewModel.swift
//  MyShikiPlayer
//
//  Shared editor for an existing Shikimori user_rate. Loads the latest server
//  copy first and patches only fields the user actually changed.
//

import Foundation
import Combine

private struct UserRateEditorBaseline: Equatable, Sendable {
    let status: String
    let score: Int
    let episodesWatched: Int
    let rewatches: Int
    let text: String
}

@MainActor
final class UserRateEditorViewModel: ObservableObject, Identifiable {
    let animeId: Int
    let rateId: Int
    let userId: Int
    let title: String
    let episodeLimit: Int

    @Published private(set) var isLoading = false
    @Published private(set) var isSaving = false
    @Published private(set) var loadError: String?
    @Published private(set) var saveError: String?
    @Published private var baseline: UserRateEditorBaseline?
    @Published var status: String = "planned"
    @Published var score: Int = 0
    @Published var episodesInput = "0"
    @Published var rewatchesInput = "0"
    @Published var note: String = ""

    private let configuration: ShikimoriConfiguration
    private let mutations: UserRateEditing

    init(
        configuration: ShikimoriConfiguration,
        userId: Int,
        animeId: Int,
        rateId: Int,
        title: String,
        episodeLimit: Int? = nil,
        mutations: UserRateEditing
    ) {
        self.configuration = configuration
        self.userId = userId
        self.animeId = animeId
        self.rateId = rateId
        self.title = title
        self.episodeLimit = max(0, episodeLimit ?? Int.max)
        self.mutations = mutations
    }

    var hasLoaded: Bool { baseline != nil }

    var validationError: String? {
        guard let episodes = Int(episodesInput), episodes >= 0 else {
            return "Введите целое число серий от нуля."
        }

        if episodes != baseline?.episodesWatched, episodes > episodeLimit {
            return "Число серий не может превышать \(episodeLimit)."
        }

        guard let rewatches = Int(rewatchesInput), rewatches >= 0 else {
            return "Введите целое число пересмотров от нуля."
        }

        return nil
    }

    var changes: UserRatePatch {
        guard let baseline else { return UserRatePatch() }

        let episodesWatched = Int(episodesInput)
        let rewatches = Int(rewatchesInput)
        return UserRatePatch(
            status: status != baseline.status ? status : nil,
            score: score != baseline.score ? score : nil,
            episodesWatched: episodesWatched != baseline.episodesWatched ? episodesWatched : nil,
            rewatches: rewatches != baseline.rewatches ? rewatches : nil,
            text: note != baseline.text ? note : nil
        )
    }

    var hasChanges: Bool {
        hasLoaded && !changes.isEmpty
    }

    func load() async {
        guard !isLoading, !isSaving, !hasLoaded else { return }
        isLoading = true
        loadError = nil
        defer { isLoading = false }

        do {
            let rate = try await mutations.fetchUserRate(configuration: configuration, rateId: rateId)
            guard rate.id == rateId,
                  rate.userId == userId,
                  rate.targetId == animeId,
                  rate.targetType == "Anime" else {
                loadError = "Запись не соответствует выбранному тайтлу или аккаунту."
                return
            }

            apply(rate)
            saveError = nil
        } catch is CancellationError {
            return
        } catch {
            loadError = "Не удалось загрузить актуальную запись с Shikimori. "
                + "Проверьте подключение и попробуйте ещё раз."
        }
    }

    func save() async -> UserRateMutationResult? {
        guard hasLoaded, !isSaving, !isLoading, validationError == nil else { return nil }

        let patch = changes
        guard !patch.isEmpty else { return nil }

        isSaving = true
        saveError = nil
        defer { isSaving = false }

        do {
            let result = try await mutations.updateUserRate(
                configuration: configuration,
                animeId: animeId,
                userId: userId,
                rateId: rateId,
                changes: patch
            )
            apply(UserRateEditorBaseline(
                status: result.status,
                score: result.score ?? score,
                episodesWatched: result.episodesWatched,
                rewatches: result.rewatches ?? Int(rewatchesInput) ?? 0,
                text: result.text ?? ""
            ))

            return result
        } catch {
            saveError = "Не удалось сохранить запись. "
                + "Проверьте подключение и попробуйте ещё раз."
            return nil
        }
    }

    private func apply(_ rate: UserRateV2) {
        apply(UserRateEditorBaseline(
            status: rate.status,
            score: rate.score,
            episodesWatched: rate.episodes,
            rewatches: rate.rewatches,
            text: rate.text ?? ""
        ))
    }

    private func apply(_ values: UserRateEditorBaseline) {
        baseline = values
        status = values.status
        score = values.score
        episodesInput = String(values.episodesWatched)
        rewatchesInput = String(values.rewatches)
        note = values.text
    }
}
