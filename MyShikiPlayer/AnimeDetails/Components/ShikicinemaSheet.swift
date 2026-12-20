import SwiftUI

struct ShikicinemaSheet: View {
  @Environment(\.appTheme) private var theme
  @Environment(\.dismiss) private var dismiss
  @State private var model: ShikicinemaSelection
  @State private var draft: String?
  @State private var openFailed = false
  @State private var showingHosts = false
  @State private var playback: PlaybackTranslations
  let auth: ShikimoriAuthController
  let onStarted: () -> Void
  let open: (ShikicinemaEntry) -> Bool

  init(
    auth: ShikimoriAuthController,
    catalog: TranslationCatalog,
    session: PlaybackSession,
    initialEpisode: Int,
    episodeCount: Int?,
    onStarted: @escaping () -> Void,
    open: @escaping (ShikicinemaEntry) -> Bool
  ) {
    #if DEBUG
    let defaults = ShikicinemaFixture.enabled ? ShikicinemaFixture.hostDefaults : UserDefaults.standard
    #else
    let defaults = UserDefaults.standard
    #endif

    _model = State(initialValue: ShikicinemaSelection(
      animeId: catalog.animeId, initialEpisode: initialEpisode, episodeCount: episodeCount, client: catalog.client,
      preferred: ShikicinemaPreference.load(userId: auth.profile?.id, animeId: catalog.animeId),
      defaults: defaults
    ))
    _playback = State(initialValue: PlaybackTranslations(catalog: catalog, session: session, inPlayer: false))
    self.auth = auth
    self.onStarted = onStarted
    self.open = open
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      header
      HStack(spacing: 8) {
        Picker("Вид перевода", selection: $model.kind) {
          Text("Все").tag("")
          Text("Озвучка").tag("озвучка")
          Text("Субтитры").tag("субтитры")
          Text("Оригинал").tag("оригинал")
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .disabled(playback.switching)
        .accessibilityIdentifier("shikicinema.kind")
        hostsButton
          .disabled(playback.switching)
      }

      VStack(spacing: 16) {
        content
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .disabled(playback.switching)
    }
    .padding(24)
    .frame(width: 580, height: 520)
    .background(theme.bg)
    .task(id: model.videoRequest) { await model.loadVideo() }
    .task(id: model.request) { await model.load() }
    .modifier(TranslationPrompts(playback: playback, auth: auth, onSignOut: { dismiss() }, onStarted: didStart))
    .onExitCommand { dismiss() }
    .alert("Не удалось открыть браузер", isPresented: $openFailed) {
      Button("Закрыть", role: .cancel) {}
    }
  }

  private func didStart() {
    if let option = playback.request?.option, option.provider == .anime365,
       let entry = model.videoOptions.first(where: { $0.anime365TranslationId == option.studioId }) {
      ShikicinemaPreference(entry).save(userId: auth.profile?.id, animeId: playback.catalog.animeId)
    }

    onStarted()
    dismiss()
  }

  private var header: some View {
    HStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 4) {
        Text("SHIKICINEMA")
          .dsMonoLabel(size: 10, tracking: 1.4)
          .foregroundStyle(theme.fg2)
        Text("Другие переводы")
          .font(.dsTitle(20))
          .foregroundStyle(theme.fg)
          .accessibilityIdentifier("shikicinema.title")
      }
      Spacer()
      episodePicker
        .disabled(playback.switching)
      DSButton("Закрыть", variant: .ghost, size: .small) { dismiss() }
        .keyboardShortcut(.cancelAction)
        .accessibilityIdentifier("shikicinema.close")
    }
  }

  private var episodePicker: some View {
    HStack(spacing: 5) {
      Text("Серия")
      TextField("Номер серии", text: Binding(get: { draft ?? String(model.episode) }, set: { draft = $0 }))
        .frame(width: 64)
        .multilineTextAlignment(.center)
        .accessibilityIdentifier("shikicinema.episode")
        .onSubmit {
          if let number = validDraft { select(number) }
        }
        .onExitCommand { dismiss() }
      Stepper(
        "Серия",
        onIncrement: model.episode < (model.episodeCount ?? Int.max) ? { select(model.episode + 1) } : nil,
        onDecrement: model.episode > 1 ? { select(min(model.episode - 1, model.episodeCount ?? Int.max)) } : nil
      )
      .labelsHidden()
      if let count = model.episodeCount {
        Text("из \(String(count))")
      }
    }
    .font(.dsBody(13))
    .foregroundStyle(theme.fg)
    .disabled(model.episodeCount == 0 || (model.episodeCount == 1 && model.episode == 1 && draft == nil))
  }

  private var validDraft: Int? {
    guard let draft, let number = Int(draft), number > 0, number <= (model.episodeCount ?? Int.max) else { return nil }
    return number
  }

  private func select(_ episode: Int) {
    draft = nil
    model.selectEpisode(episode)
  }

  @ViewBuilder private var content: some View {
    if model.episodeCount != 0 && draft != nil && validDraft != model.episode {
      if let number = validDraft {
        DSButton("Показать серию \(number)") { select(number) }
      } else {
        Text(model.episodeCount.map { "Введите номер серии от 1 до \($0)" } ?? "Введите положительный номер серии")
          .foregroundStyle(theme.fg2)
      }
    } else {
      let groups = model.groups
      let options = model.videoOptions
      if groups.isEmpty && !model.hasAnime365 {
        listStatus(isEmpty: true)
      } else {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 12) {
            if model.hasAnime365 {
              Anime365VideoCard(model: model, options: options, playback: playback, open: openInBrowser)
            }

            ForEach(groups, id: \.key) { group in
              translation(group.key, entries: group.value)
            }

            listStatus(isEmpty: false)
          }
        }
        .id(model.episode)

        VStack(alignment: .leading, spacing: 4) {
          if !options.isEmpty && !playback.catalog.includesAnime365 {
            Text("Для просмотра видео Anime365 нужна подписка.")
              .accessibilityIdentifier("shikicinema.videoSubscription")
          }

          if !groups.isEmpty || options.contains(where: { $0.url.scheme == "https" }) {
            Text("При просмотре в браузере отмечайте серии вручную.")
          }
        }
        .font(.dsBody(12))
        .foregroundStyle(theme.fg2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private func listStatus(isEmpty: Bool) -> some View {
    VStack(spacing: 10) {
      if model.phase == .loading || model.videoPhase == .loading {
        ProgressView("Загрузка переводов…")
      }

      if model.hiddenByHostFilter && model.phase != .loading {
        Text(model.emptyMessage)
          .accessibilityIdentifier("shikicinema.hiddenFilter")
        DSButton("Показать все", variant: .secondary) { model.showAllHosts() }
          .accessibilityIdentifier("shikicinema.hosts.showAll")
      } else if isEmpty && model.phase == .ready && model.videoPhase == .ready {
        Text(model.emptyMessage)
        if !model.entries.isEmpty {
          DSButton("Сбросить фильтр", variant: .secondary) { model.kind = "" }
        }
      }

      if model.videoPhase == .failed {
        DSButton("Повторить поиск на Anime365", variant: .secondary, action: model.retryVideo)
      }

      if model.phase == .failed {
        DSButton("Повторить поиск на Shikicinema", variant: .secondary, action: model.loadMoreOrRetry)
      } else if model.phase == .ready && model.nextOffset != nil {
        DSButton("Ещё", variant: .secondary, action: model.loadMoreOrRetry)
          .accessibilityIdentifier("shikicinema.more")
      }
    }
    .foregroundStyle(theme.fg2)
    .frame(maxWidth: .infinity)
  }

  private func translation(_ group: ShikicinemaSelection.Group, entries: [ShikicinemaEntry]) -> some View {
    let variants = Dictionary(grouping: entries, by: \.host)
    let author = group.author ?? "Автор не указан · №\(group.anonymousId ?? 0)"
    let language = Locale.translationMenu.translationLanguageName(group.language)

    return VStack(alignment: .leading, spacing: 8) {
      Text(author)
        .font(.dsBody(15, weight: .semibold))
        .foregroundStyle(theme.fg)
      Text("\(group.kind.capitalized) · \(language)")
        .font(.dsBody(13))
        .foregroundStyle(theme.fg2)

      ForEach(entries) { entry in
        let repeated = (variants[entry.host]?.count ?? 0) > 1
        let label = [entry.host, entry.edition, repeated ? "№\(entry.id)" : nil].compactMap { $0 }.joined(separator: " · ")

        HStack {
          VStack(alignment: .leading, spacing: 2) {
            Text(label)
              .font(.dsMono(12))
              .foregroundStyle(theme.fg)

            if entry.host == "www.anilibria.tv" && model.episode > 1 {
              Text("Выберите серию на сайте")
            }
          }
          .font(.dsBody(12))
          .foregroundStyle(theme.fg2)
          Spacer()
          DSButton("В браузере", variant: .secondary, size: .small, icon: .safari) { openInBrowser(entry) }
            .accessibilityLabel("Открыть \(group.kind), \(author), \(language), \(label) в браузере")
            .accessibilityIdentifier("shikicinema.open.\(entry.id)")
        }
      }
    }
    .padding(14)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(theme.card, in: RoundedRectangle(cornerRadius: 12))
  }

  private func openInBrowser(_ entry: ShikicinemaEntry) {
    openFailed = !model.open(entry, using: open)
  }
}

private extension ShikicinemaSheet {
  var hostsButton: some View {
    Button { showingHosts.toggle() } label: {
      Label("Хостинги", systemImage: "line.3.horizontal.decrease.circle")
        .font(.dsBody(12, weight: .semibold))
        .foregroundStyle(model.hiddenHosts.isEmpty ? theme.fg2 : theme.accent)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(theme.chipBg, in: RoundedRectangle(cornerRadius: 8))
    }
    .buttonStyle(.plain)
    .help("Скрыть или вернуть хостинги переводов")
    .accessibilityLabel("Хостинги")
    .accessibilityValue(model.hiddenHosts.isEmpty ? "Все показаны" : "Скрыто: \(model.hiddenHosts.count)")
    .accessibilityIdentifier("shikicinema.hosts")
    .popover(isPresented: $showingHosts, arrowEdge: .bottom) { hostFilterPopover }
  }

  var hostFilterPopover: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Хостинги")
        .font(.dsBody(13, weight: .semibold))
        .foregroundStyle(theme.fg)
      if model.hostOptions.isEmpty {
        Text("Пока нет доступных хостингов.")
          .font(.dsBody(12))
          .foregroundStyle(theme.fg2)
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: 6) {
            ForEach(model.hostOptions, id: \.self) { host in
              hostRow(host)
            }
          }
        }
        .frame(height: min(180, CGFloat(model.hostOptions.count) * 25))
        HStack(spacing: 8) {
          if !model.hiddenHosts.isEmpty {
            DSButton("Показать все", variant: .secondary, size: .small) { model.showAllHosts() }
              .accessibilityIdentifier("shikicinema.hosts.reset")
          }
          Spacer(minLength: 0)
          DSButton("Готово", variant: .ghost, size: .small) { showingHosts = false }
            .accessibilityIdentifier("shikicinema.hosts.done")
        }
      }
    }
    .padding(12)
    .frame(width: 260)
    .foregroundStyle(theme.fg)
    .background(theme.bg)
  }

  func hostRow(_ host: String) -> some View {
    let hidden = model.isHostHidden(host)
    return Button { model.setHostHidden(host, !hidden) } label: {
      HStack(spacing: 8) {
        Image(systemName: hidden ? "square" : "checkmark.square.fill")
          .font(.system(size: 12, weight: .semibold))
          .foregroundStyle(hidden ? theme.fg3 : theme.accent)
        Text(host)
          .font(.dsMono(11))
          .foregroundStyle(hidden ? theme.fg3 : theme.fg)
          .lineLimit(1)
          .truncationMode(.middle)
        Spacer(minLength: 0)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("\(host), \(hidden ? "скрыт" : "показан")")
    .accessibilityAddTraits(hidden ? [] : .isSelected)
    .accessibilityIdentifier("shikicinema.host.\(host)")
  }
}

private struct Anime365VideoCard: View {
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
