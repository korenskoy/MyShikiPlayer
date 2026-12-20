import SwiftUI

struct Anime365SettingsSection: View {
  @State private var showConnection = false
  let onConnected: (() -> Void)?

  var body: some View {
    SettingsSection(title: "Видео Anime365") {
      if let onConnected {
        Anime365ConnectionSheet(onConnected: onConnected)
      } else {
        DSButton("Подключить или проверить подписку", variant: .secondary, size: .small) {
          showConnection = true
        }
        .accessibilityIdentifier("anime365.settings")
        .sheet(isPresented: $showConnection) { Anime365ConnectionSheet() }
      }
    }
  }
}

struct Anime365ConnectionSheet: View {
  private enum Mode {
    case connect, saved, replace
  }

  @Environment(\.appTheme) private var theme
  @Environment(\.dismiss) private var dismiss
  @State private var draft = ""
  @State private var mode: Mode = .connect
  @State private var checking = false
  @State private var message = ""
  @State private var showRenewal = false

  private let subscription = Anime365Subscription.shared
  private var access: Anime365Subscription.Access { subscription.access }
  var onConnected: (() -> Void)?

  var body: some View {
    if onConnected != nil {
      form
    } else {
      VStack(alignment: .leading, spacing: 18) {
        HStack {
          Text("Видео Anime365")
            .font(.dsTitle(20))
            .foregroundStyle(theme.fg)
          Spacer()
          DSButton("Закрыть", variant: .ghost, size: .small) { dismiss() }
            .keyboardShortcut(.cancelAction)
            .accessibilityIdentifier("anime365.close")
        }

        Divider()
        form
      }
      .padding(24)
      .frame(width: 520)
      .background(theme.bg)
    }
  }

  private var form: some View {
    VStack(alignment: .leading, spacing: 18) {
      if mode == .saved {
        HStack {
          Text("Токен сохранён на этом Mac")
            .font(.dsBody(15, weight: .semibold))
            .accessibilityIdentifier("anime365.saved")
          Spacer()
          DSButton("Сменить токен", variant: .secondary, size: .small) {
            switchMode(.replace)
          }
          .accessibilityIdentifier("anime365.replace")
          .disabled(checking)
        }
      } else {
        connectionSteps
      }

      if !message.isEmpty {
        VStack(alignment: .leading, spacing: 8) {
          Text(message)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("anime365.result")

          if showRenewal && mode != .connect {
            subscribeLink
          }
        }
      }

      HStack {
        if mode == .saved {
          DSButton("Отключить на этом Mac", variant: .secondary, size: .small, role: .destructive, action: disconnect)
            .disabled(checking)
            .accessibilityIdentifier("anime365.disconnect")
        } else if mode == .replace {
          DSButton("Отменить", variant: .secondary) { switchMode(.saved) }
            .disabled(checking)
            .accessibilityIdentifier("anime365.cancel")
        }

        Spacer()
        DSButton(checkTitle, isLoading: checking) { checking = true }
          .accessibilityIdentifier("anime365.check")
      }
    }
    .font(.dsBody(13))
    .foregroundStyle(theme.fg)
    .onAppear {
      mode = access.load() == nil ? .connect : .saved
      if mode == .saved, onConnected != nil {
        message = "Проверьте подписку Anime365 или смените токен."
        showRenewal = true
      }
    }
    .task(id: checking) {
      if checking { await check() }
    }
  }

  private var checkTitle: String {
    if onConnected != nil { return "Проверить и смотреть" }
    return mode == .saved ? "Проверить подписку" : "Проверить и сохранить"
  }

  private var subscribeLink: some View {
    Link(destination: Anime365PlaybackClient.subscriptionURL) {
      Text("Оформить подписку ↗").underline()
    }
    .accessibilityIdentifier("anime365.subscribe")
  }

  @ViewBuilder private var connectionSteps: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("1. Войдите в аккаунт Anime365")
        .font(.dsBody(15, weight: .semibold))
      Text("Если вы уже оплатили подписку, войдите в тот же аккаунт.")
      HStack(spacing: 18) {
        Link(destination: Anime365PlaybackClient.loginURL) {
          Text("Войти на сайте ↗").underline()
        }

        if mode == .connect { subscribeLink }
      }
    }

    VStack(alignment: .leading, spacing: 8) {
      Text("2. Подключите MyShikiPlayer")
        .font(.dsBody(15, weight: .semibold))
      Link(destination: Anime365PlaybackClient.authorizationURL) {
        Text("Получить токен на Anime365 ↗").underline()
      }
      .accessibilityIdentifier("anime365.authorize")
      Text("Вставьте ответ сайта целиком или только токен.")
        .fixedSize(horizontal: false, vertical: true)
      SecureField("Токен или ответ сайта", text: $draft)
        .textFieldStyle(.roundedBorder)
        .privacySensitive()
        .accessibilityIdentifier("anime365.token")
        .onSubmit { checking = true }
        .disabled(checking)
      Text(mode == .replace
        ? "Приложение заменит сохранённый токен только после успешной проверки."
        : "После проверки приложение сохранит токен в Связке ключей на этом Mac.")
        .font(.dsBody(12))
        .foregroundStyle(theme.fg2)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private func switchMode(_ next: Mode) {
    draft = ""
    mode = next
    message = ""
    showRenewal = false
  }

  private func check() async {
    defer { checking = false }
    message = ""
    showRenewal = false
    let useSaved = mode == .saved
    let token = useSaved ? access.load() : Self.token(from: draft)
    guard let token else {
      message = useSaved ? "Не удалось прочитать токен. Попробуйте ещё раз или смените токен."
        : "Вставьте токен или ответ со страницы Anime365."
      return
    }

    do {
      let active = try await access.hasSubscription(token)
      try Task.checkCancellation()
      guard active else {
        if useSaved { subscription.record(false) }
        showRenewal = true
        message = "Подписка неактивна. Оформите её на сайте и повторите проверку."
        return
      }

      guard useSaved || access.save(token) else {
        message = "Не удалось сохранить токен в Связке ключей."
        return
      }

      subscription.record(true)
      switchMode(.saved)
      message = "Подписка активна. Видео Anime365 подключено."

      onConnected?()
    } catch Anime365PlaybackClient.Failure.denied {
      guard !Task.isCancelled else { return }
      if useSaved { subscription.record(false) }
      message = useSaved ? "Токен больше не подходит. Нажмите «Сменить токен»." : "Токен не подошёл. Получите новый на сайте."
    } catch {
      if !Task.isCancelled { message = "Не удалось проверить подписку. Попробуйте ещё раз." }
    }
  }

  private func disconnect() {
    guard access.clear() else {
      message = "Не удалось удалить токен из Связки ключей."
      return
    }

    subscription.record(false)
    switchMode(.connect)
    message = "Токен удалён с этого Mac. Подписка на сайте продолжает действовать."
  }

  static func token(from input: String) -> String? {
    let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return nil }
    let value: String
    if text.hasPrefix("{") {
      guard let response = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return nil }
      let data = response["data"] as? [String: Any] ?? response
      guard let token = data["access_token"] as? String else { return nil }
      value = token
    } else {
      value = text.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    }

    guard !value.isEmpty, !value.hasPrefix("app-"), !value.contains("://"), !value.contains(where: \.isWhitespace) else { return nil }
    return value
  }
}
