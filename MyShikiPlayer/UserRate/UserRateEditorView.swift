//
//  UserRateEditorView.swift
//  MyShikiPlayer
//
//  Shared Russian form for editing an existing Shikimori list entry, opened
//  from the Library context menu and from the anime details screen.
//

import SwiftUI

extension View {
    func userRateEditor(
        _ editor: Binding<UserRateEditorViewModel?>,
        currentUserId: Int?,
        onSaved: @escaping (UserRateEditorViewModel, UserRateMutationResult) -> Void
    ) -> some View {
        sheet(item: editor) { model in
            UserRateEditorView(model: model) { result in
                guard editor.wrappedValue === model else { return }

                editor.wrappedValue = nil
                onSaved(model, result)
            }
        }
        .onChange(of: currentUserId) { _, userId in
            if editor.wrappedValue?.userId != userId { editor.wrappedValue = nil }
        }
    }
}

struct UserRateEditorView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var model: UserRateEditorViewModel
    let onSaved: (UserRateMutationResult) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Редактировать запись")
                    .dsMonoLabel(size: 10, tracking: 1.4)
                    .foregroundStyle(theme.fg2)
                    .accessibilityIdentifier("rateEditor.title")
                Text(model.title)
                    .font(.dsTitle(20))
                    .foregroundStyle(theme.fg)
                    .lineLimit(2)
            }

            if let error = model.loadError {
                loadErrorView(error)
            } else if model.hasLoaded {
                form
                if let error = model.validationError ?? model.saveError {
                    Text(error)
                        .font(.dsBody(12))
                        .foregroundStyle(theme.fg)
                        .accessibilityIdentifier("rateEditor.error")
                }
            } else {
                loadingView
            }

            footer
        }
        .padding(24)
        .frame(width: 480, alignment: .leading)
        .background(theme.bg)
        .interactiveDismissDisabled(model.isSaving)
        .task { await model.load() }
    }

    private var loadingView: some View {
        VStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text("Загружаем запись из Shikimori…")
                .font(.dsBody(13))
                .foregroundStyle(theme.fg2)
        }
        .frame(maxWidth: .infinity, minHeight: 180)
    }

    private func loadErrorView(_ message: String) -> some View {
        DSSurface(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Text(message)
                    .font(.dsBody(13))
                    .foregroundStyle(theme.fg)
                DSButton("Повторить", variant: .secondary, size: .small) {
                    Task { await model.load() }
                }
                .accessibilityIdentifier("rateEditor.retryLoad")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var form: some View {
        DSSurface(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                statusRow
                scoreRow
                numberRow(
                    title: "Просмотрено серий",
                    input: $model.episodesInput,
                    range: 0...model.episodeLimit,
                    identifier: "rateEditor.episodes"
                )
                numberRow(
                    title: "Пересмотры",
                    input: $model.rewatchesInput,
                    range: 0...Int.max,
                    identifier: "rateEditor.rewatches"
                )
                noteField
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .disabled(model.isSaving)
    }

    private var statusRow: some View {
        HStack {
            Text("Статус")
                .font(.dsBody(13))
                .foregroundStyle(theme.fg2)
            Spacer()
            Picker("Статус", selection: $model.status) {
                ForEach(statusOptions, id: \.self) { value in
                    Text(statusTitle(value)).tag(value)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: 210, alignment: .trailing)
            .accessibilityIdentifier("rateEditor.status")
        }
    }

    private var scoreRow: some View {
        HStack {
            Text("Личная оценка")
                .font(.dsBody(13))
                .foregroundStyle(theme.fg2)
            Spacer()
            Picker("Личная оценка", selection: $model.score) {
                Text("Без оценки").tag(0)
                ForEach(1...10, id: \.self) { value in
                    Text("\(value)").tag(value)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: 210, alignment: .trailing)
            .accessibilityIdentifier("rateEditor.score")
        }
    }

    private func numberRow(
        title: String,
        input: Binding<String>,
        range: ClosedRange<Int>,
        identifier: String
    ) -> some View {
        HStack {
            Text(title)
                .font(.dsBody(13))
                .foregroundStyle(theme.fg2)
            Spacer()
            TextField(title, text: input)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .frame(width: 72)
                .accessibilityIdentifier(identifier)
            Stepper(title, value: Binding(
                get: { Int(input.wrappedValue) ?? 0 },
                set: { input.wrappedValue = String($0) }
            ), in: range)
                .labelsHidden()
                .accessibilityIdentifier("\(identifier).stepper")
        }
    }

    private var noteField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Заметка")
                .font(.dsBody(13))
                .foregroundStyle(theme.fg2)
            TextEditor(text: $model.note)
                .font(.dsBody(13))
                .foregroundStyle(theme.fg)
                .scrollContentBackground(.hidden)
                .padding(6)
                .frame(height: 88)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(theme.bg)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(theme.line, lineWidth: 1)
                )
                .accessibilityIdentifier("rateEditor.note")
            Text("Заметка сохранится в вашем списке на Shikimori.")
                .font(.dsBody(12))
                .foregroundStyle(theme.fg2)
                .accessibilityIdentifier("rateEditor.noteHint")
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Spacer()
            DSButton("Отмена", variant: .ghost, size: .small) { dismiss() }
                .keyboardShortcut(.cancelAction)
                .disabled(model.isSaving)
                .accessibilityIdentifier("rateEditor.cancel")

            if model.hasLoaded {
                DSButton(
                    model.saveError == nil ? "Сохранить" : "Повторить",
                    variant: .primary,
                    size: .small,
                    isLoading: model.isSaving
                ) {
                    Task {
                        if let result = await model.save() { onSaved(result) }
                    }
                }
                .disabled(!model.hasChanges || model.validationError != nil || model.isSaving)
                .accessibilityIdentifier("rateEditor.save")
            }
        }
    }

    private var statusOptions: [String] {
        var values = MyListStatus.allCases.map(\.rawValue)
        if !values.contains(model.status) {
            values.append(model.status)
        }
        return values
    }

    private func statusTitle(_ raw: String) -> String {
        MyListStatus(rawValue: raw)?.displayName ?? raw
    }
}
