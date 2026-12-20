import SwiftUI

private extension SourceProvider {
  var sourceTitle: String {
    switch self {
    case .anime365: return "Anime365"
    case .kodik: return "Kodik"
    default: return rawValue.capitalized
    }
  }
}

extension TranslationOption {
  var sourceTitle: String { provider.sourceTitle }

  var fullTitle: String {
    [title, kind, Locale.translationMenu.translationLanguageName(language), edition, sourceTitle]
      .compactMap { $0 }.joined(separator: " · ")
  }

  fileprivate var variantKey: [String] {
    [title, kind, edition ?? ""]
  }
}

struct TranslationChoiceList: View {
  @Environment(\.appTheme) private var appTheme
  @FocusState private var listFocused: Bool
  @State private var highlight: TranslationOption.ID?
  @State private var tab: SourceProvider?
  @State private var studio = ""
  @State private var kind = ""

  let options: [TranslationOption]
  let selected: TranslationOption?
  let loading: Bool
  let failed: Bool
  let kodikLoading: Bool
  let kodikFailed: Bool
  let onRetry: () -> Void
  let onRetryKodik: () -> Void
  let onSelect: (TranslationOption) -> Void
  var inPlayer = false

  private var theme: AppTheme { inPlayer ? .midnight : appTheme }

  var body: some View {
    let providers = SourceProvider.allCases.filter { provider in options.contains { $0.provider == provider } }
    let active = providers.first { $0 == (tab ?? selected?.provider) } ?? providers.first

    return VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text("ПЕРЕВОД")
          .dsMonoLabel(size: 10, tracking: 1.4)
        Spacer()
        if let active, providers.count > 1 {
          Picker("Сервис перевода", selection: Binding(get: { active }, set: { tab = $0 })) {
            ForEach(providers, id: \.self) { provider in
              Text(provider.sourceTitle).tag(provider)
            }
          }
          .pickerStyle(.segmented)
          .labelsHidden()
          .fixedSize()
          .accessibilityIdentifier("translation.service")
        } else if let active {
          Text(active.sourceTitle)
            .font(.dsBody(12, weight: .medium))
        }
        if loading || kodikLoading {
          ProgressView()
            .controlSize(.mini)
            .accessibilityLabel("Поиск переводов")
        }
      }
      .foregroundStyle(theme.fg2)
      .padding(.horizontal, 16)
      .padding(.vertical, 12)

      if let active {
        let currentOptions = options.filter { $0.provider == active }
        if currentOptions.count > 1 || !studio.isEmpty || !kind.isEmpty {
          filters(for: currentOptions)
        }
        Divider()
        choices(for: active)
          .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
            guard let index = providers.firstIndex(of: active) else { return .ignored }
            let next = index + (press.key == .rightArrow ? 1 : -1)
            guard providers.indices.contains(next) else { return .handled }

            tab = providers[next]
            return .handled
          }
      } else if !failed && !kodikFailed {
        Text(loading || kodikLoading ? "Поиск переводов…" : "Переводов этой серии пока нет")
          .font(.dsBody(13))
          .foregroundStyle(theme.fg2)
          .padding([.horizontal, .bottom], 16)
      }

      if kodikFailed {
        retryRow(
          "Не удалось загрузить переводы Kodik",
          loading: kodikLoading,
          identifier: "translation.kodikRetry",
          action: onRetryKodik
        )
      }
      if failed {
        retryRow(
          "Не удалось загрузить переводы Anime365",
          loading: loading,
          identifier: "translation.retry",
          action: onRetry
        )
      }
    }
    .frame(width: inPlayer ? 330 : 360)
    .onChange(of: active) { resetFilters() }
    .background(inPlayer ? theme.bg2 : theme.card)
    .appTheme(theme)
    .task { await Anime365Subscription.shared.refresh() }
  }

  private func retryRow(
    _ title: String, loading: Bool, identifier: String, action: @escaping () -> Void
  ) -> some View {
    HStack {
      Text(title)
        .font(.dsBody(12))
        .foregroundStyle(theme.fg2)
      Spacer()
      DSButton("Повторить", variant: .secondary, size: .small, action: action)
        .disabled(loading)
        .accessibilityIdentifier(identifier)
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 8)
  }

  private func resetFilters() {
    studio = ""
    kind = ""
    highlight = nil
  }

  private func filters(for entries: [TranslationOption]) -> some View {
    let kinds = Set(entries.map(\.kind)).sorted()
    return HStack(spacing: 8) {
      TextField("Поиск по студии", text: $studio)
        .textFieldStyle(.roundedBorder)
        .accessibilityIdentifier("translation.search")
        .onSubmit { listFocused = true }
      if kinds.count > 1 || !kind.isEmpty {
        Picker("Вид перевода", selection: $kind) {
          Text("Все типы").tag("")
          ForEach(kinds, id: \.self) { Text($0.capitalized).tag($0) }
        }
        .labelsHidden()
        .fixedSize()
        .accessibilityIdentifier("translation.kind")
      }
    }
    .padding(.horizontal, 14)
    .padding(.bottom, 10)
  }

  private var emptyFilter: some View {
    VStack(spacing: 6) {
      Text("Переводы не найдены").font(.dsBody(13)).foregroundStyle(theme.fg2)
      DSButton("Сбросить", variant: .ghost, size: .small, action: resetFilters)
        .accessibilityIdentifier("translation.reset")
    }
  }

  @ViewBuilder
  private func section(_ group: TranslationGroup<TranslationOption>) -> some View {
    let variants = Dictionary(grouping: group.entries, by: \.variantKey)
    Section {
      ForEach(group.entries) { option in
        row(option, repeated: (variants[option.variantKey]?.count ?? 0) > 1)
          .id(option.id)
      }
    } header: {
      Text(group.title)
        .font(.dsBody(12, weight: .semibold))
        .foregroundStyle(theme.fg2)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
        .background(inPlayer ? theme.bg2 : theme.card)
        .accessibilityAddTraits(.isHeader)
    }
  }

  private func choices(for provider: SourceProvider) -> some View {
    let groups = TranslationGroup.grouped(options, provider: provider, locale: .translationMenu, studio: studio, kind: kind)
    let visible = groups.flatMap(\.entries)
    let initialFocus = visible.first { $0.id == selected?.id }?.id ?? visible.first?.id

    return ScrollViewReader { proxy in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 2, pinnedViews: .sectionHeaders) {
          ForEach(groups) { group in section(group) }
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 6)
      }
      .frame(height: visible.isEmpty ? 76 : min(330, CGFloat(groups.count * 28 + visible.count * 50 + 6)))
      .overlay { if visible.isEmpty { emptyFilter } }
      .focusable()
      .focusEffectDisabled()
      .focused($listFocused)
      .onChange(of: visible.map(\.id)) {
        highlight = nil
        if let initialFocus { proxy.scrollTo(initialFocus, anchor: .center) }
      }
      .onChange(of: provider, initial: true) {
        highlight = nil
        listFocused = true
        if let initialFocus { proxy.scrollTo(initialFocus, anchor: .center) }
      }
      .onKeyPress(keys: [.upArrow, .downArrow]) { press in
        let current = visible.firstIndex { $0.id == (highlight ?? initialFocus) } ?? 0
        let next = current + (press.key == .downArrow ? 1 : -1)
        guard visible.indices.contains(next) else { return .handled }

        proxy.scrollTo(visible[next].id, anchor: .center)
        highlight = visible[next].id
        return .handled
      }
      .onKeyPress(.return) {
        guard let option = visible.first(where: { $0.id == (highlight ?? initialFocus) }) else { return .ignored }
        onSelect(option)
        return .handled
      }
    }
  }

  private func row(_ option: TranslationOption, repeated: Bool) -> some View {
    let isSelected = selected?.id == option.id
    let summary = repeated ? "\(option.fullTitle) · №\(option.studioId)" : option.fullTitle
    let subtitle = [option.kind.capitalized, option.edition, repeated ? "№\(option.studioId)" : nil]
      .compactMap { $0 }.joined(separator: " · ")

    return Button {
      onSelect(option)
    } label: {
      HStack(spacing: 10) {
        VStack(alignment: .leading, spacing: 2) {
          Text(option.title)
            .font(.dsBody(13, weight: isSelected ? .semibold : .medium))
            .foregroundStyle(theme.fg)
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
          Text(subtitle)
            .font(.dsBody(11))
            .foregroundStyle(theme.fg2)
        }
        Spacer(minLength: 0)
        DSIcon(name: .check, size: 13, weight: .bold)
          .foregroundStyle(theme.accent)
          .opacity(isSelected ? 1 : 0)
          .accessibilityHidden(true)
      }
      .padding(.horizontal, 10)
      .padding(.vertical, 7)
      .frame(minHeight: 48)
      .background(isSelected ? theme.chipBg : .clear, in: RoundedRectangle(cornerRadius: 6))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .modifier(TranslationRowHover(theme: theme))
    .overlay {
      if listFocused && highlight == option.id {
        RoundedRectangle(cornerRadius: 6).stroke(theme.accent, lineWidth: 1)
          .allowsHitTesting(false)
      }
    }
    .accessibilityLabel(summary)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .accessibilityIdentifier("translation.option.\(option.provider.rawValue).\(option.studioId)")
    .help(summary)
  }
}

private struct TranslationRowHover: ViewModifier {
  let theme: AppTheme
  @State private var hovering = false

  func body(content: Content) -> some View {
    content
      .background(hovering ? theme.accent.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 6))
      .onHover { hovering = $0 }
  }
}
