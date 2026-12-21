//
//  GuestCatalogModel.swift
//  MyShikiPlayer
//
//  In-memory state for the signed-out guest catalog and the lightweight
//  ContentView transition state around it.
//

import Combine
import Foundation

struct GuestEntryState: Equatable {
    private(set) var isBrowsingCatalog: Bool = false
    private(set) var pendingDetailId: Int?

    mutating func enterGuestCatalog() {
        isBrowsingCatalog = true
        pendingDetailId = nil
    }

    mutating func leaveGuestCatalog() {
        isBrowsingCatalog = false
        pendingDetailId = nil
    }

    mutating func requestSignIn(returnToDetailId: Int?) {
        pendingDetailId = returnToDetailId
    }

    mutating func signInEnded(success: Bool) {
        if success {
            isBrowsingCatalog = false
        } else {
            pendingDetailId = nil
        }
    }

    mutating func consumePendingDetailId() -> Int? {
        let id = pendingDetailId
        pendingDetailId = nil
        return id
    }

    mutating func signedOut() {
        isBrowsingCatalog = false
        pendingDetailId = nil
    }
}

@MainActor
final class GuestCatalogModel: ObservableObject {
    @Published private(set) var items: [AnimeListItem] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var loadMoreErrorMessage: String?
    @Published private(set) var reachedEnd = false
    @Published private(set) var submittedSearch: String = ""
    @Published private(set) var selectedItem: AnimeListItem?
    @Published private(set) var detail: AnimeDetail?
    @Published private(set) var isDetailLoading = false
    @Published private(set) var detailErrorMessage: String?

    /// Only a fully validated detail may be reopened after sign-in.
    var confirmedDetailId: Int? { detail?.id }

    private let service: GuestCatalogServing
    private var didAttemptInitialLoad = false
    private var nextPage = 1
    private var listGeneration = 0
    private var detailGeneration = 0
    private var listTask: Task<Void, Never>?
    private var detailTask: Task<Void, Never>?

    init(service: GuestCatalogServing) {
        self.service = service
    }

    func loadInitialIfNeeded() {
        guard !didAttemptInitialLoad else { return }
        didAttemptInitialLoad = true
        startFirstPage()
    }

    func search(_ text: String) {
        submittedSearch = text.trimmingCharacters(in: .whitespacesAndNewlines)
        startFirstPage()
    }

    func retry() {
        startFirstPage()
    }

    func loadNextPage() {
        guard !reachedEnd, !isLoading, !isLoadingMore, nextPage > 1 else { return }
        load(page: nextPage)
    }

    func select(_ item: AnimeListItem) {
        guard item.id > 0 else { return }
        detailTask?.cancel()
        detailGeneration += 1
        let generation = detailGeneration
        selectedItem = item
        detail = nil
        detailErrorMessage = nil
        isDetailLoading = true
        detailTask = Task { [weak self] in
            guard let self else { return }
            do {
                let value = try await self.service.fetchDetail(id: item.id)
                guard !Task.isCancelled, generation == self.detailGeneration else { return }
                guard value.id == item.id else { throw GuestCatalogError.invalidID }
                guard GuestCatalogPolicy.isAllowedRating(value.rating) else {
                    throw GuestCatalogError.restrictedRating
                }
                self.detail = value
            } catch {
                guard !Task.isCancelled, generation == self.detailGeneration else { return }
                self.detail = nil
                self.detailErrorMessage = error.localizedDescription
            }
            guard generation == self.detailGeneration else { return }
            self.isDetailLoading = false
            self.detailTask = nil
        }
    }

    func retryDetail() {
        if let selectedItem { select(selectedItem) }
    }

    func closeDetail() {
        detailTask?.cancel()
        detailTask = nil
        detailGeneration += 1
        selectedItem = nil
        detail = nil
        detailErrorMessage = nil
        isDetailLoading = false
    }

    func cancelAll() {
        listTask?.cancel()
        listTask = nil
        detailTask?.cancel()
        detailTask = nil
        listGeneration += 1
        detailGeneration += 1
        isLoading = false
        isLoadingMore = false
        isDetailLoading = false
    }

    private func startFirstPage() {
        items = []
        errorMessage = nil
        reachedEnd = false
        nextPage = 1
        load(page: 1)
    }

    private func load(page: Int) {
        listTask?.cancel()
        listGeneration += 1
        let generation = listGeneration
        let query = GuestCatalogPolicy.makeQuery(search: submittedSearch, page: page)

        isLoading = page == 1
        isLoadingMore = page > 1
        loadMoreErrorMessage = nil

        listTask = Task { [weak self, service] in
            do {
                let chunk = try await service.fetchCatalog(query: query)
                guard let self, !Task.isCancelled, generation == listGeneration else { return }

                var known = Set(items.map(\.id))
                items.append(contentsOf: chunk.filter { $0.id > 0 && known.insert($0.id).inserted })
                nextPage = page + 1
                reachedEnd = chunk.count < GuestCatalogPolicy.pageSize
            } catch {
                guard let self, !Task.isCancelled, generation == listGeneration else { return }

                if page == 1 {
                    errorMessage = error.localizedDescription
                } else {
                    loadMoreErrorMessage = error.localizedDescription
                }
            }

            guard let self, generation == listGeneration else { return }

            isLoading = false
            isLoadingMore = false
            listTask = nil
        }
    }
}
