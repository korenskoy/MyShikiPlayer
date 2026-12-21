import SwiftUI

struct SettingsHostsSection: View {
    @Environment(\.appTheme) private var theme
    @StateObject private var hostsModel = SettingsHostsModel()
    @AppStorage("settings.hostsSectionCollapsed") private var hostsSectionCollapsed = true

    var body: some View {
        SettingsSection(
            title: "Домены",
            description: "Свои хосты для Shikimori и Kodik и токен Kodik. Изменения применятся при следующем запросе.",
            isCollapsed: $hostsSectionCollapsed
        ) {
            VStack(alignment: .leading, spacing: 12) {
                hostField(
                    title: "Shikimori API",
                    placeholder: hostsModel.placeholder(.shikimoriAPI),
                    text: $hostsModel.shikimoriAPIDraft,
                    isValid: hostsModel.isValid(.shikimoriAPI),
                    onCommit: { hostsModel.commit(.shikimoriAPI) }
                )
                hostField(
                    title: "Shikimori OAuth",
                    placeholder: hostsModel.placeholder(.shikimoriOAuth),
                    text: $hostsModel.shikimoriOAuthDraft,
                    isValid: hostsModel.isValid(.shikimoriOAuth),
                    onCommit: { hostsModel.commit(.shikimoriOAuth) }
                )
                kodikAPIField
                hostField(
                    title: "Kodik Referer",
                    placeholder: hostsModel.placeholder(.kodikReferer),
                    text: $hostsModel.kodikRefererDraft,
                    isValid: hostsModel.isValid(.kodikReferer),
                    onCommit: { hostsModel.commit(.kodikReferer) }
                )

                // Reserve a constant-height row for the autosave feedback so
                // the section never reflows when a field is committed.
                HStack(spacing: 6) {
                    if hostsModel.savedFlash {
                        Label("Сохранено", systemImage: "checkmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(.green)
                    }
                }
                .frame(height: 18, alignment: .leading)

                Divider()
                    .padding(.vertical, 4)

                SettingsKodikTokenField()
            }
        }
        .onAppear { hostsModel.reloadFromDefaults() }
    }

    private var kodikAPIField: some View {
        VStack(alignment: .leading, spacing: 4) {
            hostField(
                title: "Kodik API",
                placeholder: hostsModel.placeholder(.kodikAPI),
                text: $hostsModel.kodikAPIDraft,
                isValid: hostsModel.isValid(.kodikAPI),
                onCommit: { hostsModel.commit(.kodikAPI) }
            )
            HStack(spacing: 8) {
                ForEach(SettingsHostsModel.kodikAPIPresets, id: \.self) { host in
                    Button(host) { hostsModel.selectKodikAPIHost(host) }
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    @ViewBuilder
    private func hostField(
        title: String,
        placeholder: String,
        text: Binding<String>,
        isValid: Bool,
        onCommit: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.dsLabel(11, weight: .semibold))
                .foregroundStyle(theme.fg2)
            TextField(placeholder, text: text)
                .accessibilityLabel(title)
                .textFieldStyle(.roundedBorder)
                .disableAutocorrection(true)
                .onSubmit(onCommit)
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(isValid ? Color.clear : Color.red, lineWidth: 1)
                )
                .overlay(alignment: .trailing) {
                    if !text.wrappedValue.isEmpty {
                        Button {
                            text.wrappedValue = ""
                            onCommit()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 14, weight: .regular))
                                .foregroundStyle(theme.fg3)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.trailing, 6)
                        .help("Сбросить к значению по умолчанию")
                    }
                }
            // Reserve a constant-height row for the validation label so the
            // section never reflows when the user mistypes a host.
            Text(isValid ? " " : "Невалидный домен")
                .font(.footnote)
                .foregroundStyle(isValid ? Color.clear : .red)
                .frame(height: 14, alignment: .leading)
        }
    }

}
