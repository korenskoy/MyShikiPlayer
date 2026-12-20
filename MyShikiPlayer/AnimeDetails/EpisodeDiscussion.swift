//
//  EpisodeDiscussion.swift
//  MyShikiPlayer
//
//  Exact-match lookup for an anime's per-episode discussion topic. Only the
//  topic id is trusted from the response; text, titles and spoilers are ignored.
//

import Foundation

enum EpisodeDiscussionOutcome: Equatable {
    case found(topicId: Int)
    case notFound(generalTopicId: Int?)
    case failed
}

enum EpisodeDiscussionMatcher {
    static func episodeTopicId(in topics: [EpisodeTopic], animeId: Int, episode: Int) -> Int? {
        guard animeId > 0, episode > 0 else { return nil }
        return topics.first { topic in
            topic.id > 0
                && topic.linkedId == animeId
                && topic.linkedType == "Anime"
                && topic.event == "episode"
                && topic.episode == episode
        }?.id
    }
}

enum EpisodeDiscussionTitle {
    static func make(animeTitle: String, episode: Int) -> String {
        let safeTitle = animeTitle
            .components(separatedBy: .newlines)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return "Обсуждение серии \(episode) — \(safeTitle)"
    }
}
