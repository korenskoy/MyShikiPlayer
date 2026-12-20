import SwiftUI

struct AutoWatchSyncBanner: View {
    @Environment(\.appTheme) private var theme
    let failure: AutoWatchSyncFailure
    let accessibilityPrefix: String
    let onRetry: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(failure.message)
                .font(.dsBody(12))
                .foregroundStyle(theme.fg)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("\(accessibilityPrefix).message")
            Spacer(minLength: 8)
            DSButton("Повторить", variant: .secondary, size: .small, action: onRetry)
                .accessibilityIdentifier("\(accessibilityPrefix).retry")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(theme.card, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(theme.line, lineWidth: 1)
        )
    }
}

struct AutoWatchSyncBannerHost: View {
    @ObservedObject var status: AutoWatchSyncStatus
    let accessibilityPrefix: String
    let onRetry: () -> Void

    var body: some View {
        if let failure = status.failure {
            AutoWatchSyncBanner(
                failure: failure,
                accessibilityPrefix: accessibilityPrefix,
                onRetry: onRetry
            )
        }
    }
}
