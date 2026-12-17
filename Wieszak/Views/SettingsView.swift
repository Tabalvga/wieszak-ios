import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var aiKeyInput = ""
    @State private var aiModelInput = ""
    @State private var countriesInput = ""
    @State private var loaded = false
    @State private var exportURL: URL?
    @State private var showClearLogsConfirm = false

    var body: some View {
        NavigationStack {
            Form {
                radarSection
                countriesSection
                geminiSection
                notificationsSection
                dataSection
                toolsSection
                aboutSection
            }
            .scrollContentBackground(.hidden)
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle("Ustawienia")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Gotowe") {
                        commitAll()
                        dismiss()
                    }
                    .font(.system(size: 15, weight: .semibold))
                }
            }
            .confirmationDialog("Wyczyścić dziennik?", isPresented: $showClearLogsConfirm, titleVisibility: .visible) {
                Button("Wyczyść", role: .destructive) { model.clearLogs() }
                Button("Anuluj", role: .cancel) { }
            }
            .toastOverlay()
        }
        .onAppear { loadIfNeeded() }
        .onDisappear { commitAll() }
    }

    // MARK: Sections

    private var radarSection: some View {
        Section {
            Picker("Tryb szybkości", selection: Binding(
                get: { model.store.speedMode().key },
                set: { newValue in
                    if newValue != model.store.speedMode().key { model.setSpeed(newValue) }
                }
            )) {
                ForEach(SpeedMode.all, id: \.key) { mode in
                    Text("\(mode.label) · Vinted \(mode.vinted) s, OLX \(mode.olx) s").tag(mode.key)
                }
            }
            Picker("Historia rzeczy", selection: Binding(
                get: { model.store.intSetting("retention_days", 30) },
                set: { model.setRetentionDays($0) }
            )) {
                ForEach([7, 14, 30, 90, 180], id: \.self) { days in
                    Text("\(days) dni").tag(days)
                }
            }
        } header: {
            Text("Radar")
        } footer: {
            Text("Aplikacja trzyma 400 najnowszych rzeczy; starsze są usuwane. Ulubione nigdy nie znikają.")
        }
    }

    private var countriesSection: some View {
        Section {
            Toggle("Tylko wybrane kraje", isOn: Binding(
                get: { model.store.boolSetting("country_filter", false) },
                set: { model.setCountryFilter($0) }
            ))
            .tint(Theme.accent)
            TextField("Kraje, oddzielone przecinkami", text: $countriesInput)
                .font(.system(size: 14, design: .monospaced))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.characters)
            Button("Zapisz kraje") {
                model.setCountries(countriesInput)
                model.showToast("Kraje zapisane")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        } header: {
            Text("Kraje sprzedawców")
        } footer: {
            Text("Domyślnie pokazywane są wszystkie oferty z vinted.pl. Filtr działa przy nowych rzeczach, nie przy pierwszym pobraniu.")
        }
    }

    private var geminiSection: some View {
        Section {
            HStack(spacing: 7) {
                LampDot(color: model.hasAIKey() ? Theme.live : Theme.ink3, size: 8)
                Text(model.hasAIKey() ? "Klucz zapisany lokalnie" : "Brak klucza")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.ink2)
            }
            SecureField(model.hasAIKey() ? "Wklej nowy klucz, żeby zmienić" : "Wklej darmowy klucz Gemini", text: $aiKeyInput)
                .font(.system(size: 13, design: .monospaced))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Button("Zapisz klucz") {
                model.saveAIKey(aiKeyInput)
                aiKeyInput = ""
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(aiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            Button("Usuń zapisany klucz", role: .destructive) {
                model.clearAIKey()
                aiKeyInput = ""
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(!model.hasAIKey())

            TextField("Model", text: $aiModelInput)
                .font(.system(size: 13, design: .monospaced))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onSubmit { model.setAIModel(aiModelInput) }

            Link("Darmowy klucz Gemini (aistudio.google.com)", destination: URL(string: "https://aistudio.google.com/app/apikey")!)
                .font(.system(size: 13))
        } header: {
            Text("Gemini · czytanie zdjęć")
        } footer: {
            Text("Klucz jest zapisany lokalnie na iPhonie. Zdjęcia wychodzą do Gemini tylko po kliknięciu „Analizuj”.")
        }
    }

    private var notificationsSection: some View {
        Section {
            Toggle("Powiadamiaj o nowych rzeczach", isOn: Binding(
                get: { model.store.boolSetting("notifications", true) },
                set: { newValue in
                    Task { await model.setNotificationsEnabled(newValue) }
                }
            ))
            .tint(Theme.accent)

            if model.store.boolSetting("notifications", true) && !model.notificationsAuthorized {
                Button("Otwórz ustawienia powiadomień iPhone'a") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .font(.system(size: 13))
            }
        } header: {
            Text("Powiadomienia")
        } footer: {
            Text("Gdy aplikacja jest otwarta, nowe rzeczy pojawiają się na żywo. Gdy jest w tle, iOS pozwala odświeżać radar okresowo (BGAppRefresh) i wtedy przychodzi powiadomienie — dokładny moment zależy od systemu.")
        }
    }

    private var dataSection: some View {
        Section {
            if let url = exportURL {
                ShareLink(item: url) {
                    Label("Udostępnij / zapisz CSV", systemImage: "square.and.arrow.up")
                }
            }
            Button {
                exportURL = model.exportCSV()
            } label: {
                Label("Przygotuj eksport znalezisk (CSV)", systemImage: "tablecells")
            }
            Button(role: .destructive) {
                showClearLogsConfirm = true
            } label: {
                Label("Wyczyść dziennik", systemImage: "trash")
            }
        } header: {
            Text("Dane")
        } footer: {
            Text("Wszystko jest przechowywane lokalnie na iPhonie: baza wieszak.db i zdjęcia szkiców. Kopia zapasowa całego telefonu obejmuje też dane Wieszaka.")
        }
    }

    private var toolsSection: some View {
        Section {
            NavigationLink {
                LogsView().environmentObject(model)
            } label: {
                Label("Dziennik", systemImage: "list.bullet.rectangle")
            }
        } header: {
            Text("Narzędzia")
        }
    }

    private var aboutSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 7) {
                Text("Wieszak 1.0.0 · lokalny radar secondhandu na iPhone")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text("Projekt oparty o zasady unslop (Damir Sokolovsky, CC BY 4.0) i apple-design (bowen31337). Vinted i OLX są znakami ich właścicieli. Aplikacja nie kupuje i nie wysyła wiadomości — czyta oferty i zapisuje wszystko lokalnie.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                Link("github.com/heydamir/unslop", destination: URL(string: "https://github.com/heydamir/unslop")!)
                    .font(.system(size: 12))
                Link("github.com/bowen31337/apple-design", destination: URL(string: "https://github.com/bowen31337/apple-design")!)
                    .font(.system(size: 12))
            }
            .padding(.vertical, 2)
        } header: {
            Text("O aplikacji")
        }
    }

    // MARK: Loading/saving

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        countriesInput = model.store.stringSetting("countries", WieszakStore.defaultCountries)
        aiModelInput = model.aiModel()
    }

    private func commitAll() {
        guard loaded else { return }
        let modelTrimmed = aiModelInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if !modelTrimmed.isEmpty && modelTrimmed != model.aiModel() {
            model.setAIModel(modelTrimmed)
        }
        let countriesTrimmed = countriesInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if countriesTrimmed != model.store.stringSetting("countries", WieszakStore.defaultCountries) {
            model.setCountries(countriesTrimmed)
        }
    }
}
