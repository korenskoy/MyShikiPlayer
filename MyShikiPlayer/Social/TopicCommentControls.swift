import SwiftUI

struct TopicCommentsHeader: View {
    @Environment(\.appTheme) private var theme
    @ObservedObject var vm: TopicDetailViewModel
    let configuration: ShikimoriConfiguration

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 10) {
            Text("КОММЕНТАРИИ")
                .font(.dsLabel(10, weight: .bold))
                .tracking(1.8)
                .foregroundStyle(theme.accent)
            if let total = vm.topic?.commentsCount, total > 0 {
                Text("\(total)")
                    .font(.dsMono(12, weight: .semibold))
                    .foregroundStyle(theme.fg)
            }
            Spacer()
            Text(commentsCounterText)
                .font(.dsMono(12))
                .foregroundStyle(theme.fg3)
            Button {
                Task { await vm.load(configuration: configuration, forceRefresh: true) }
            } label: {
                DSIcon(name: .refresh, size: 12, weight: .semibold)
                    .foregroundStyle(theme.fg2)
                    .padding(6)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(theme.chipBg)
                    )
            }
            .buttonStyle(.plain)
            .disabled(vm.isLoading || vm.isLoadingMore)
            .help("Обновить топик и комментарии")
        }
    }

    private var commentsCounterText: String {
        if let total = vm.topic?.commentsCount, total > vm.comments.count {
            return "\(vm.comments.count) из \(total)"
        }
        return "\(vm.comments.count)"
    }
}

struct TopicOlderCommentsButton: View {
    @Environment(\.appTheme) private var theme
    @ObservedObject var vm: TopicDetailViewModel
    let configuration: ShikimoriConfiguration
    let proxy: ScrollViewProxy

    /// Shown above the comments list (matches Shikimori's web layout where
    /// older history is reached by walking up). Mirrors the wording on the
    /// site: "Загрузить ещё N из M комментариев". The button captures the
    /// id of the currently-topmost comment before triggering `loadMore` and,
    /// after the older batch is prepended, asks `proxy` to scroll back to
    /// that id with a `.top` anchor — without the re-anchor SwiftUI keeps
    /// the user's pixel offset and the previously-visible row jumps down by
    /// 30 rows' worth of height. The spinner state lives inside the same
    /// button shell with a fixed inner height so the row's vertical
    /// footprint is identical in both states (no layout shift).
    var body: some View {
        if vm.canLoadMore || vm.isLoadingMore {
            Button {
                let anchorId = vm.comments.first?.id
                Task {
                    await vm.loadMore(configuration: configuration)
                    guard let anchorId else { return }
                    // Hand off one frame so the prepended rows are laid out
                    // and registered with the scroll proxy before the
                    // animated scroll runs. Plain `Task.yield()` stays on
                    // the actor and doesn't wait for SwiftUI's layout pass.
                    try? await Task.sleep(nanoseconds: 16_000_000)
                    await MainActor.run {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            proxy.scrollTo(anchorId, anchor: .top)
                        }
                    }
                }
            } label: {
                Group {
                    if vm.isLoadingMore {
                        ProgressView()
                            .controlSize(.small)
                            .tint(theme.accent)
                    } else {
                        Text(loadMoreButtonText)
                            .font(.dsMono(11, weight: .semibold))
                            .tracking(1)
                            .foregroundStyle(theme.accent)
                    }
                }
                .frame(height: 16)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(theme.chipBg)
                )
            }
            .buttonStyle(.plain)
            .disabled(vm.isLoading || vm.isLoadingMore)
        }
    }

    private var loadMoreButtonText: String {
        let total = vm.topic?.commentsCount ?? 0
        let remaining = max(0, total - vm.comments.count)
        let nextBatch = min(30, remaining)
        if total > 0, remaining > 0 {
            return "Загрузить ещё \(nextBatch) из \(total) комментариев"
        }
        return "Загрузить ещё"
    }
}
