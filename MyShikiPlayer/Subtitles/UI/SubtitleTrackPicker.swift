//
//  SubtitleTrackPicker.swift
//  MyShikiPlayer
//
//  Grouped picker: tracks listed under their language section, with the
//  user's preferred language pinned to the top. Pure presenter.
//

import SwiftUI

struct SubtitleTrackPicker: View {
  let store: SubtitleStore
  /// Preferred language. Group with this language is rendered first; nil keeps the API order.
  let preferredLanguage: SubtitleLanguage?

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      offRow
      ForEach(orderedGroups, id: \.language) { group in
        languageGroup(group)
      }
    }
  }

  // MARK: - Off row

  private var offRow: some View {
    PlayerChoiceRow(
      title: "Выкл",
      subtitle: nil,
      isSelected: store.selectedTrack == nil,
      onSelect: { Task { await store.selectTrack(nil) } }
    )
  }

  // MARK: - Language group

  @ViewBuilder
  private func languageGroup(_ group: TrackGroup) -> some View {
    Text(group.language.groupTitle)
      .font(.dsLabel(10, weight: .bold))
      .tracking(1.5)
      .foregroundStyle(Color.white.opacity(0.5))
      .padding(.horizontal, 10)
      .padding(.top, 8)
      .padding(.bottom, 2)

    ForEach(group.tracks) { track in
      trackRow(track)
    }
  }

  @ViewBuilder private func trackRow(_ track: SubtitleTrack) -> some View {
    let selected = track.id == store.selectedTrack?.id
    PlayerChoiceRow(
      title: track.studioName,
      subtitle: selected && store.isLoadingTrackContent ? "Загрузка субтитров…" : nil,
      isSelected: selected && !store.trackLoadFailed,
      onSelect: { Task { await store.selectTrack(track) } }
    )
    .help(track.fullTitle ?? track.studioName)

    if selected && store.trackLoadFailed {
      HStack {
        Text("Не удалось загрузить субтитры.")
          .foregroundStyle(Color.white.opacity(0.8))
        Spacer()
        Button("Повторить") {
          Task { await store.selectTrack(track) }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.white)
        .accessibilityLabel("Повторить загрузку субтитров \(track.studioName)")
      }
      .font(.dsBody(12, weight: .medium))
      .padding(.horizontal, 10)
      .padding(.bottom, 8)
    }
  }

  // MARK: - Grouping

  private struct TrackGroup {
    let language: SubtitleLanguage
    let tracks: [SubtitleTrack]
  }

  /// Groups tracks by `language` preserving API order within each group.
  /// The preferred-language group is moved to the top.
  private var orderedGroups: [TrackGroup] {
    var bucket: [SubtitleLanguage: [SubtitleTrack]] = [:]
    var insertionOrder: [SubtitleLanguage] = []

    for track in store.availableTracks {
      let key = track.language
      if bucket[key] == nil {
        bucket[key] = []
        insertionOrder.append(key)
      }
      bucket[key]?.append(track)
    }

    var orderedKeys = insertionOrder
    if let preferred = preferredLanguage,
       let index = orderedKeys.firstIndex(of: preferred) {
      let pinned = orderedKeys.remove(at: index)
      orderedKeys.insert(pinned, at: 0)
    }

    return orderedKeys.compactMap { key in
      guard let tracks = bucket[key], !tracks.isEmpty else { return nil }
      return TrackGroup(language: key, tracks: tracks)
    }
  }
}
