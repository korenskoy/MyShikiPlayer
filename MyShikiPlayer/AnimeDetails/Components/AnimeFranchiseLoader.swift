//
//  AnimeFranchiseLoader.swift
//  MyShikiPlayer
//
//  Lazy franchise graph loader and pure mainline/release-order planner.
//

import Combine
import Foundation

struct AnimeFranchisePlan: Equatable {
    let currentId: Int
    let mainlineItems: [AnimeListItem]
    let chainIds: [Int]
    let isTrustedChain: Bool

    func nextUnwatched(status: (Int) -> MyListStatus?) -> AnimeListItem? {
        guard isTrustedChain, let index = chainIds.firstIndex(of: currentId) else { return nil }
        let itemsByID = Dictionary(uniqueKeysWithValues: mainlineItems.map { ($0.id, $0) })
        for id in chainIds.dropFirst(index + 1) {
            if status(id) == .completed { continue }
            if let item = itemsByID[id] { return item }
        }
        return nil
    }

    static func build(
        currentId requestedId: Int,
        response: AnimeFranchiseREST?,
        fallbackItems: [AnimeListItem]
    ) -> AnimeFranchisePlan {
        var nodesByID: [Int: AnimeListItem] = [:]
        for item in fallbackItems { nodesByID[item.id] = item }
        let currentId = requestedId

        // A graph node can lack the poster, date and rating of the catalog entry.
        if response?.currentId == currentId {
            for node in response?.nodes ?? [] where node.id == currentId || fallbackItems.isEmpty {
                nodesByID[node.id] = nodesByID[node.id] ?? node
            }
        }

        guard let response, response.currentId == currentId,
              let chain = mainline(through: currentId, links: response.links ?? [], items: nodesByID) else {
            return fallback(currentId: currentId, items: sortedByRelease(Array(nodesByID.values)))
        }

        let orderIndex = Dictionary(uniqueKeysWithValues: chain.enumerated().map { ($1, $0) })
        let chainItems = sortedByRelease(
            chain.compactMap { nodesByID[$0] },
            tieBreak: orderIndex
        )
        return AnimeFranchisePlan(
            currentId: currentId,
            mainlineItems: chainItems,
            chainIds: chain,
            isTrustedChain: true
        )
    }

    private static func mainline(
        through currentId: Int,
        links: [AnimeFranchiseLinkREST],
        items: [Int: AnimeListItem]
    ) -> [Int]? {
        var before: [Int: Set<Int>] = [:]
        var after: [Int: Set<Int>] = [:]

        for link in links {
            let relation = link.relation?.lowercased()
            guard relation == "sequel" || relation == "prequel" else { continue }
            guard let source = link.sourceId, let target = link.targetId else { return nil }

            let (from, to) = relation == "sequel" ? (source, target) : (target, source)
            after[from, default: []].insert(to)
            before[to, default: []].insert(from)
        }

        // Check only the chain through this title. Spin-offs can have their own branches.
        var seen = Set<Int>()
        var first = currentId
        while let previous = before[first]?.first {
            guard seen.insert(first).inserted else { return nil }
            first = previous
        }

        var chain: [Int] = []
        seen.removeAll()
        var next: Int? = first
        while let id = next {
            guard id > 0, items[id] != nil, seen.insert(id).inserted,
                  (before[id]?.count ?? 0) <= 1, (after[id]?.count ?? 0) <= 1 else { return nil }

            chain.append(id)
            next = after[id]?.first
        }

        return chain.count > 1 && seen.contains(currentId) ? chain : nil
    }

    private static func fallback(
        currentId: Int,
        items: [AnimeListItem]
    ) -> AnimeFranchisePlan {
        AnimeFranchisePlan(
            currentId: currentId,
            mainlineItems: items,
            chainIds: [],
            isTrustedChain: false
        )
    }

    static func sortedByRelease(
        _ items: [AnimeListItem],
        tieBreak: [Int: Int] = [:]
    ) -> [AnimeListItem] {
        items.sorted { lhs, rhs in
            let l = releaseKey(lhs)
            let r = releaseKey(rhs)
            switch (l, r) {
            case let (l?, r?):
                if l != r { return l < r }
            case (.some, .none):
                return true
            case (.none, .some):
                return false
            case (.none, .none):
                break
            }
            let li = tieBreak[lhs.id] ?? Int.max
            let ri = tieBreak[rhs.id] ?? Int.max
            if li != ri { return li < ri }
            return lhs.id < rhs.id
        }
    }

    private static func releaseKey(_ item: AnimeListItem) -> String? {
        if let aired = item.airedOn, !aired.isEmpty { return aired }
        if let released = item.releasedOn, !released.isEmpty { return released }
        return nil
    }
}

@MainActor
final class AnimeFranchiseLoader: ObservableObject {
    enum State: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var response: AnimeFranchiseREST?

    private let session: URLSession
    private var activeAnimeId: Int?
    private var requestGeneration = 0

    init(session: URLSession = .shared) {
        self.session = session
    }

    func load(animeId: Int, configuration: ShikimoriConfiguration) async {
        if activeAnimeId == animeId, state == .loaded || state == .loading { return }
        await performLoad(animeId: animeId, configuration: configuration)
    }

    func retry(animeId: Int, configuration: ShikimoriConfiguration) async {
        await performLoad(animeId: animeId, configuration: configuration)
    }

    private func performLoad(animeId: Int, configuration: ShikimoriConfiguration) async {
        activeAnimeId = animeId
        requestGeneration += 1
        let generation = requestGeneration
        state = .loading
        response = nil
        do {
            let value = try await fetchFranchise(animeId: animeId, configuration: configuration)
            guard generation == requestGeneration, activeAnimeId == animeId else { return }
            if Task.isCancelled {
                state = .idle
                activeAnimeId = nil
                return
            }
            response = value
            state = .loaded
        } catch {
            guard generation == requestGeneration, activeAnimeId == animeId else { return }
            if Task.isCancelled || error is CancellationError {
                state = .idle
                activeAnimeId = nil
                return
            }
            response = nil
            state = .failed("Не удалось уточнить основную линию.")
        }
    }

    private func fetchFranchise(
        animeId: Int,
        configuration: ShikimoriConfiguration
    ) async throws -> AnimeFranchiseREST {
        #if DEBUG
        if let fixture = try await ShikicinemaFixture.loadFranchise(animeId: animeId) {
            return fixture
        }
        #endif
        let client = ShikimoriRESTClient(configuration: configuration, session: session)
        return try await client.animeFranchise(id: animeId)
    }
}
