import SwiftUI

struct SocialFeedPlaceholder: View {
    @Environment(\.appTheme) private var theme
    let isLoading: Bool
    let error: String?
    let errorTitle: String
    let emptyMessage: String
    let retry: () -> Void

    var body: some View {
        Group {
            if isLoading {
                ProgressView().controlSize(.small)
            } else if let error {
                VStack(spacing: 10) {
                    Text(errorTitle)
                        .font(.dsTitle(16, weight: .semibold))
                        .foregroundStyle(theme.fg)
                    Text(error)
                        .font(.dsBody(12))
                        .foregroundStyle(theme.fg3)
                        .multilineTextAlignment(.center)
                    Button("Повторить", action: retry)
                        .buttonStyle(.bordered)
                }
            } else {
                Text(emptyMessage)
                    .font(.dsBody(13))
                    .foregroundStyle(theme.fg3)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 80)
    }
}

extension SocialTab {
    var feedErrorTitle: String {
        switch self {
        case .reviews:     return "Не удалось загрузить обзоры"
        case .discussions: return "Не удалось загрузить ленту"
        case .friends:     return "Не удалось загрузить"
        }
    }

    var emptyFeedMessage: String {
        switch self {
        case .reviews:     return "Обзоров пока нет."
        case .discussions: return "В ленте пока пусто."
        case .friends:     return "Нет друзей."
        }
    }
}
