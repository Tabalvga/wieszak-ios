import SwiftUI

struct LogsView: View {
    @EnvironmentObject var model: AppModel
    @State private var searchText = ""
    @State private var levelFilter = "all"
    @State private var showClearConfirm = false

    private let sources: [(id: String, label: String)] = [
        ("all", "Wszystko"), ("vinted", "Vinted"), ("olx", "OLX"), ("app", "Aplikacja"),
    ]
    private let levels: [(id: String, label: String)] = [
        ("all", "Wszystko"), ("info", "Info"), ("warn", "Ostrzeżenia"), ("error", "Błędy"), ("debug", "Debug"),
    ]

    private var filteredLogs: [LogLine] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return model.logs.filter { line in
            if levelFilter != "all" && line.level != levelFilter { return false }
            if query.isEmpty { return true }
            return (line.source + " " + line.level + " " + line.message).lowercased().contains(query)
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 11) {
                header
                SearchField(placeholder: "Szukaj w dzienniku…", text: $searchText)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(Array(sources.enumerated()), id: \.offset) { _, source in
                            ChipToggle(title: source.label, active: model.logSource == source.id) {
                                model.setLogSource(source.id)
                            }
                        }
                    }
                    .padding(.vertical, 1)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                            ChipToggle(title: level.label, active: levelFilter == level.id) {
                                levelFilter = level.id
                            }
                        }
                    }
                    .padding(.vertical, 1)
                }

                if filteredLogs.isEmpty {
                    EmptyStateView(
                        icon: "list.bullet.rectangle",
                        title: "Brak wpisów",
                        message: model.logs.isEmpty
                            ? "Dziennik jest pusty. Radar zapisze tu każde sprawdzenie."
                            : "Brak wpisów dla tego filtra."
                    )
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(filteredLogs.enumerated()), id: \.element.id) { index, line in
                            if index > 0 {
                                Divider().overlay(Theme.line).padding(.horizontal, 10)
                            }
                            logRow(line)
                        }
                    }
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.line, lineWidth: 1))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background(Theme.canvas.ignoresSafeArea())
        .navigationTitle("Dziennik")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Wyczyść") { showClearConfirm = true }
                    .foregroundStyle(Theme.danger)
                    .disabled(model.logs.isEmpty)
            }
        }
        .confirmationDialog("Wyczyścić dziennik?", isPresented: $showClearConfirm, titleVisibility: .visible) {
            Button("Wyczyść", role: .destructive) { model.clearLogs() }
            Button("Anuluj", role: .cancel) { }
        }
        .onAppear { model.loadLogs() }
        .toastOverlay()
    }

    private var header: some View {
        Text("\(model.logs.count) wpisów · widoczne \(filteredLogs.count) · najnowsze na górze")
            .font(.system(size: 12.5))
            .foregroundStyle(Theme.ink2)
    }

    private func logColor(_ level: String) -> Color {
        switch level {
        case "error": return Theme.danger
        case "warn": return Theme.warn
        case "debug": return Theme.ink3
        default: return Theme.accent
        }
    }

    private func logRow(_ line: LogLine) -> some View {
        let color = logColor(line.level)
        return HStack(alignment: .top, spacing: 9) {
            VStack(alignment: .leading, spacing: 1) {
                Text(Fmt.clockSeconds(line.at))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.ink2)
                Text(Fmt.dayMonth(line.at))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(Theme.ink3)
            }
            .frame(width: 62, alignment: .leading)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Text(line.sourceLabel)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Theme.ink2)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    Text(line.levelLabel)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(color)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
                Text(line.message)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
    }
}
