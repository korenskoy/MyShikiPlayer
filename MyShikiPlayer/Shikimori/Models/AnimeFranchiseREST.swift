//
//  AnimeFranchiseREST.swift
//  MyShikiPlayer
//
//  REST model for `/api/animes/{id}/franchise` (snake_case decoded by the
//  REST client's decoder).
//

import Foundation

struct AnimeFranchiseREST: Codable, Sendable, Equatable {
    let currentId: Int?
    let links: [AnimeFranchiseLinkREST]?
    let nodes: [AnimeListItem]?
}

struct AnimeFranchiseLinkREST: Codable, Sendable, Equatable {
    let sourceId: Int?
    let targetId: Int?
    let relation: String?
}
