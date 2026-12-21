import AppKit
import SwiftUI

struct NetworkLogPanel: View {
    @ObservedObject private var logs = NetworkLogStore.shared
    @Binding var isExpanded: Bool
    @State private var filter: String = ""

    private var trimmedFilter: String {
        filter.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredEntries: [NetworkLogStore.Entry] {
        let needle = trimmedFilter
        guard !needle.isEmpty else { return logs.entries }
        return logs.entries.filter { entry in
            entry.line.range(of: needle, options: .caseInsensitive) != nil
        }
    }

    private func counterLabel(shown: Int) -> String {
        let total = logs.entries.count
        if shown == total {
            return "Сетевые логи (\(total))"
        }
        return "Сетевые логи (\(shown)/\(total))"
    }

    var body: some View {
        let entries = filteredEntries
        VStack(spacing: 0) {
            headerRow(entries)
            if isExpanded {
                Divider()
                filterRow
                Divider()
                logList(entries)
            }
        }
        .background(.regularMaterial)
        .overlay(alignment: .top) {
            Divider()
        }
    }

    private func headerRow(_ entries: [NetworkLogStore.Entry]) -> some View {
        HStack(spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "network")
                    Text(counterLabel(shown: entries.count))
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.up")
                        .font(.caption2)
                }
            }
            .buttonStyle(.plain)

            Spacer()

            Button("Copy") {
                let text = entries.map(\.line).joined(separator: "\n")
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
            .disabled(entries.isEmpty)
            .help(trimmedFilter.isEmpty ? "Copy all log entries" : "Copy entries matching the filter")

            if isExpanded {
                Button("Clear") {
                    logs.clear()
                }
                .disabled(logs.entries.isEmpty)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
    }

    private var filterRow: some View {
        HStack(spacing: 6) {
            Image(systemName: "line.3.horizontal.decrease.circle")
                .foregroundStyle(.secondary)
            TextField("Фильтр (подстрока, без учёта регистра)", text: $filter)
                .textFieldStyle(.plain)
                .font(.system(size: 11, design: .monospaced))
            if !filter.isEmpty {
                Button {
                    filter = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Очистить фильтр")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 28)
    }

    private func logList(_ entries: [NetworkLogStore.Entry]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(entries) { entry in
                        Text(entry.line)
                            .font(.system(size: 11, weight: .regular, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(entry.id)
                    }
                }
                .padding(8)
            }
            .onChange(of: logs.entries.last?.id) {
                // Stick to the bottom only when the newest entry is visible
                // under the current filter; otherwise the user is likely
                // inspecting a filtered slice and a sudden jump is jarring.
                guard let last = logs.entries.last,
                      entries.last?.id == last.id
                else { return }
                withAnimation(.linear(duration: 0.1)) {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
        .frame(height: 170)
    }
}
