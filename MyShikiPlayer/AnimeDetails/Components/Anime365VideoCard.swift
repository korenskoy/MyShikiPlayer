import SwiftUI

struct Anime365VideoCard: View {
  @Environment(\.appTheme) private var theme
  private let locale = Locale.translationMenu
  @State private var selectedId: Int?
  let model: ShikicinemaSelection
  let options: [ShikicinemaEntry]
  let playback: PlaybackTranslations
  let open: (ShikicinemaEntry) -> Void

  var body: some View {
    let entry = options.first(where: { $0.anime365TranslationId == selectedId }) ?? model.defaultVideo(in: options, locale: locale)
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("Anime365")
          .font(.dsBody(15, weight: .semibold))
          .foregroundStyle(theme.fg)
        Spacer()
        if let entry, let id = entry.anime365TranslationId {
          let description = "Anime365, \(entry.videoLabel), \(locale.translationLanguageName(entry.language))"
          DSButton(playback.switching ? "Загрузка…" : "В плеере", size: .small, icon: .play) {
            guard let option = TranslationOption(entry) else { return }
            playback.choose(option, episode: model.episode)
          }
          .accessibilityLabel("Смотреть \(description) в плеере")
          .accessibilityIdentifier("shikicinema.play.\(id)")

          if entry.url.scheme == "https" {
            DSButton("В браузере", variant: .secondary, size: .small, icon: .safari) { open(entry) }
              .accessibilityLabel("Открыть \(description) в браузере")
              .accessibilityIdentifier("shikicinema.open.anime365.\(id)")
          }
        } else if !model.videoEpisodeMissing {
          DSButton("Сбросить фильтр", variant: .secondary, size: .small) { model.kind = "" }
        }
      }

      if let entry {
        translationPicker(entry)
      } else {
        Text(model.videoEpisodeMissing ? "Эта серия пока недоступна." : "Нет переводов выбранного вида.")
          .font(.dsBody(13))
          .foregroundStyle(theme.fg2)
      }
    }
    .padding(14)
    .background(theme.card, in: RoundedRectangle(cornerRadius: 12))
  }

  private func translationPicker(_ entry: ShikicinemaEntry) -> some View {
    let groups = ShikicinemaSelection.videoGroups(options, locale: locale)
    let language = locale.translationLanguageName(entry.language)
    let variants = Dictionary(grouping: options, by: \.videoLabel)

    func title(_ option: ShikicinemaEntry) -> String {
      let label = option.videoLabel
      let repeated = variants[label]?.contains { $0.language == option.language && $0 != option } == true
      return repeated ? "\(label) · №\(option.id)" : label
    }

    return Picker(selection: Binding(get: { entry.anime365TranslationId }, set: { selectedId = $0 })) {
      ForEach(groups) { group in
        Section(group.title) {
          ForEach(group.entries, id: \.anime365TranslationId) { option in
            Text(title(option)).tag(option.anime365TranslationId)
          }
        }
      }
    } label: {
      Text("Перевод Anime365")
    } currentValueLabel: {
      Text("\(title(entry)) · \(language)")
    }
    .pickerStyle(.menu)
    .labelsHidden()
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityIdentifier("shikicinema.anime365")
  }
}

#if DEBUG
#Preview("Переводы") {
  ShikicinemaSheet(
    auth: ShikimoriAuthController(), catalog: TranslationCatalog(animeId: 1, userId: nil, client: ShikicinemaFixture()),
    session: PlaybackSession(), initialEpisode: 1, episodeCount: 3,
    onStarted: {}, open: { _ in false }
  )
    .appTheme(.paper)
}

#Preview("Серии нет в архиве") {
  ShikicinemaSheet(
    auth: ShikimoriAuthController(), catalog: TranslationCatalog(animeId: 1, userId: nil, client: ShikicinemaFixture()),
    session: PlaybackSession(), initialEpisode: 4, episodeCount: nil,
    onStarted: {}, open: { _ in false }
  )
    .appTheme(.midnight)
}
#endif
