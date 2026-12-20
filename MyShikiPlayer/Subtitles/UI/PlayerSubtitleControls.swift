//
//  PlayerSubtitleControls.swift
//  MyShikiPlayer
//
//  CC button and its popover. Lives in the player bottom bar.
//

import SwiftUI

struct PlayerSubtitleControls: View {
  @Environment(\.subtitlesAssembly) private var assembly
  @State private var isPopoverShown = false

  var body: some View {
    if let assembly {
      DSPlayerIconButton(icon: .cc) {
        isPopoverShown.toggle()
      }
      .accessibilityLabel("Субтитры")
      .help("Субтитры")
      .popover(isPresented: $isPopoverShown, arrowEdge: .top) {
        SubtitleMenu(store: assembly.store, preferredLanguage: assembly.settings.resolvedLanguage)
          .task {
            let store = assembly.store
            if !store.availableTracks.isEmpty && !store.didRequestTracks {
              await store.requestTracks()
            }
          }
      }
    }
  }
}

struct SubtitleMenu: View {
  let store: SubtitleStore
  let preferredLanguage: SubtitleLanguage?

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      header
      Divider()
        .background(Color.white.opacity(0.08))

      if store.availableTracks.isEmpty {
        transientContent
          .padding(.horizontal, 6)
          .padding(.vertical, 8)
      } else {
        ViewThatFits(in: .vertical) {
          picker.fixedSize(horizontal: false, vertical: true)
          ScrollView { picker }
        }
        .frame(maxHeight: 480)

        if store.isLoadingTracks {
          ProgressView("Поиск других дорожек…")
            .controlSize(.small)
            .foregroundStyle(.white)
            .padding(12)
        } else if store.errorMessage != nil {
          errorView("Не удалось найти другие дорожки.")
        }

        Divider()
          .background(Color.white.opacity(0.08))
        SubtitleOffsetControls(store: store, disabled: store.selectedTrack == nil || store.trackLoadFailed)
          .padding(.horizontal, 6)
          .padding(.vertical, 8)
      }
    }
    .frame(width: store.availableTracks.isEmpty ? 280 : 380)
    .background(Color(hex: 0x141218))
  }

  private var picker: some View {
    SubtitleTrackPicker(store: store, preferredLanguage: preferredLanguage)
      .padding(.horizontal, 6)
      .padding(.vertical, 8)
  }

  private var header: some View {
    Text("Субтитры")
      .font(.dsMono(10, weight: .semibold))
      .tracking(1.2)
      .foregroundStyle(Color.white.opacity(0.5))
      .padding(.horizontal, 14)
      .padding(.top, 12)
      .padding(.bottom, 10)
  }

  @ViewBuilder
  private var transientContent: some View {
    if store.isLoadingTracks {
      loadingView
    } else if let errorMsg = store.errorMessage {
      errorView(errorMsg)
    } else if store.didRequestTracks {
      unavailableView
    } else {
      findButton
    }
  }

  private var loadingView: some View {
    HStack(spacing: 10) {
      ProgressView()
        .controlSize(.small)
        .tint(.white)
      Text("Загрузка треков…")
        .font(.dsBody(12, weight: .regular))
        .foregroundStyle(Color.white.opacity(0.6))
    }
    .frame(maxWidth: .infinity, alignment: .center)
    .padding(.vertical, 24)
  }

  private func errorView(_ message: String) -> some View {
    VStack(spacing: 10) {
      Text(message)
        .font(.dsBody(11, weight: .regular))
        .foregroundStyle(Color(hex: 0xFF4D5E))
        .multilineTextAlignment(.center)
        .padding(.horizontal, 8)
      Button("Повторить") {
        let shouldSelect = store.availableTracks.isEmpty
        Task {
          await store.requestTracks()
          if shouldSelect { autoSelectPreferredTrack() }
        }
      }
      .font(.dsBody(11, weight: .semibold))
      .foregroundStyle(Color.white)
      .buttonStyle(.plain)
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 16)
  }

  private var unavailableView: some View {
    Text("Субтитры недоступны для этого эпизода")
      .font(.dsBody(11, weight: .regular))
      .foregroundStyle(Color.white.opacity(0.5))
      .multilineTextAlignment(.center)
      .frame(maxWidth: .infinity)
      .padding(.vertical, 24)
      .padding(.horizontal, 8)
  }

  private var findButton: some View {
    Button {
      Task {
        await store.requestTracks()
        autoSelectPreferredTrack()
      }
    } label: {
      Text("Найти субтитры")
        .font(.dsBody(12, weight: .semibold))
        .foregroundStyle(Color(hex: 0x0B0A0D))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(
          RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(Color(hex: 0xFF4D5E))
        )
    }
    .buttonStyle(.plain)
    .padding(.horizontal, 8)
    .padding(.vertical, 16)
  }

  // MARK: - Auto-select

  private func autoSelectPreferredTrack() {
    guard store.selectedTrack == nil else { return }
    guard let targetLang = preferredLanguage else { return }
    guard let match = store.availableTracks.first(where: { $0.language == targetLang }) else { return }
    Task { await store.selectTrack(match) }
  }
}
