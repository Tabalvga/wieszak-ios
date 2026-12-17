import SwiftUI

// MARK: - Hunts list

struct HuntsView: View {
    @EnvironmentObject var model: AppModel
    @State private var showAdd = false
    @State private var editingHunt: SearchHunt?
    @State private var deletingHunt: SearchHunt?
    @State private var handledLaunch = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    header
                    speedPanel
                    radarsPanel
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 28)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showAdd) { AddHuntView().environmentObject(model) }
            .sheet(item: $editingHunt) { hunt in EditHuntView(hunt: hunt).environmentObject(model) }
            .confirmationDialog(
                "Usunąć polowanie?",
                isPresented: Binding(get: { deletingHunt != nil }, set: { if !$0 { deletingHunt = nil } }),
                titleVisibility: .visible,
                presenting: deletingHunt
            ) { hunt in
                Button("Usuń", role: .destructive) { model.deleteHunt(hunt) }
                Button("Anuluj", role: .cancel) { }
            } message: { hunt in
                Text("„\(hunt.name)” zniknie z listy. Rzeczy już znalezione zostaną w feedzie.")
            }
        }
        .onAppear {
            guard !handledLaunch else { return }
            handledLaunch = true
            if UserDefaults.standard.string(forKey: "wieszakScreen") == "add-hunt" {
                showAdd = true
            }
        }
    }

    private func intervalLabel(_ platform: String) -> String {
        let speed = model.store.speedMode()
        let fallback = platform == "olx" ? speed.olx : speed.vinted
        let active = model.hunts.filter { $0.enabled && $0.platform == platform }
        let intervals = active.map { $0.intervalS > 0 ? $0.intervalS : fallback }
        guard let low = intervals.min(), let high = intervals.max() else { return "co \(fallback) s" }
        return low == high ? "co \(low) s" : "co \(low)-\(high) s"
    }

    private var activeCount: Int {
        model.hunts.filter { $0.enabled }.count
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Polowania")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(Theme.ink)
                Text("\(model.hunts.count) \(Fmt.plural(model.hunts.count, "polowanie", "polowania", "polowań")) · \(activeCount) \(Fmt.plural(activeCount, "aktywne", "aktywne", "aktywnych")) · Vinted \(intervalLabel("vinted")), OLX \(intervalLabel("olx"))")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            Button {
                showAdd = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.primaryInk)
                    .frame(width: 40, height: 40)
                    .background(Theme.primaryBg, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dodaj polowanie")
            .padding(.top, 4)
        }
    }

    private var speedPanel: some View {
        let mode = model.store.speedMode()
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Szybkość sprawdzania")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text("Ustawia domyślny interwał wszystkim polowaniom. Każde możesz nadpisać w edycji.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.ink2)
            }
            PillSegmented(options: SpeedMode.all.map { SegmentOption(id: $0.key, label: $0.label) }, selected: mode.key) { key in
                if key != model.store.speedMode().key { model.setSpeed(key) }
            }
            Text("Vinted co \(mode.vinted) s · OLX co \(mode.olx) s")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.ink3)
        }
        .card(padding: 14)
    }

    private var radarsPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Aktywne radary")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Spacer()
                Text("\(activeCount) z \(model.hunts.count)")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.ink3)
            }
            if model.hunts.isEmpty {
                EmptyStateView(icon: "scope", title: "Nie ma jeszcze polowań",
                               message: "Wklej link z Vinted albo OLX. Filtry, cena i marki zostaną odczytane z adresu.",
                               buttonTitle: "Dodaj pierwsze polowanie") { showAdd = true }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(model.hunts.enumerated()), id: \.element.id) { index, hunt in
                        if index > 0 {
                            Divider().overlay(Theme.line).padding(.vertical, 12)
                        }
                        HuntRowView(
                            hunt: hunt,
                            isChecking: model.checkingIds.contains(hunt.id),
                            onCheck: { model.checkNow(hunt) },
                            onEdit: { editingHunt = hunt },
                            onDelete: { deletingHunt = hunt },
                            onToggle: { model.toggleHunt(hunt, enabled: $0) }
                        )
                    }
                }
            }
        }
        .card(padding: 14)
    }
}

struct HuntRowView: View {
    let hunt: SearchHunt
    let isChecking: Bool
    let onCheck: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onToggle: (Bool) -> Void
    @Environment(\.openURL) private var openURL

    private var statusColor: Color {
        switch hunt.lastStatus {
        case "ok": return Theme.live
        case "error", "blocked": return Theme.danger
        case "limited": return Theme.warn
        default: return Theme.ink3
        }
    }

    private var lastText: String {
        if !hunt.enabled { return "wstrzymane" }
        if let last = hunt.lastCheck { return "sprawdzone \(Fmt.timeAgo(last))" }
        return "czeka na start"
    }

    var body: some View {
        let chips = HuntChips.chips(for: hunt)
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 9) {
                Circle().fill(statusColor).frame(width: 8, height: 8).padding(.top, 6)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(hunt.name)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(hunt.enabled ? Theme.ink : Theme.ink2)
                            .lineLimit(2)
                        PlatformTag(platform: hunt.platform)
                        if !hunt.enabled { TagChip(text: "wstrzymane") }
                    }
                    Button {
                        if let url = URL(string: hunt.url) { openURL(url) }
                    } label: {
                        Text(HuntChips.prettyURL(hunt.url))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.ink3)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 2) {
                    HStack(spacing: 5) {
                        if isChecking { ProgressView().controlSize(.mini) }
                        Text("\(hunt.currentHits)")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Theme.ink)
                    }
                    Text(lastText)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.ink3)
                        .lineLimit(1)
                }
            }
            if !chips.isEmpty {
                FlowLayout(spacing: 5) {
                    ForEach(chips, id: \.self) { TagChip(text: $0) }
                }
                .padding(.leading, 17)
            }
            if !hunt.lastError.isEmpty {
                Text(hunt.lastError)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.danger)
                    .padding(.leading, 17)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Button(action: onCheck) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(SecondaryButtonStyle(small: true))
                .disabled(!hunt.enabled || isChecking)
                .opacity(hunt.enabled ? 1 : 0.45)
                .accessibilityLabel("Sprawdź teraz")

                Button(action: onEdit) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(SecondaryButtonStyle(small: true))
                .accessibilityLabel("Ustawienia polowania")

                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(SecondaryButtonStyle(tint: Theme.danger, small: true))
                .accessibilityLabel("Usuń")

                Spacer()
                Toggle("", isOn: Binding(get: { hunt.enabled }, set: { onToggle($0) }))
                    .labelsHidden()
                    .tint(Theme.live)
            }
            .padding(.leading, 17)
        }
    }
}

// MARK: - Shared options form

struct HuntOptionsForm: View {
    let platform: String
    @Binding var options: HuntOptions

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            FormField(
                label: "Co ile sprawdzać (sekundy)",
                placeholder: "np. 5",
                text: Binding(
                    get: { options.intervalS > 0 ? String(options.intervalS) : "" },
                    set: { options.intervalS = Int($0.filter { $0.isNumber }) ?? 0 }
                ),
                keyboard: .numberPad
            )
            HStack(alignment: .top, spacing: 10) {
                FormField(label: "Maks. cena z ochroną, PLN", placeholder: "bez limitu", text: $options.maxPrice, keyboard: .decimalPad)
                FormField(label: "Min. cena, PLN", placeholder: "bez limitu", text: $options.minPrice, keyboard: .decimalPad)
            }
            FormField(label: "Rozmiary", placeholder: "np. M, L, W30", text: $options.sizes)
            FormField(label: "Słowa wymagane (po przecinku)", placeholder: "np. bluza, hoodie", text: $options.required)
            FormField(label: "Słowa wykluczone (po przecinku)", placeholder: "np. uszkodzone, na części", text: $options.exclude)

            if platform == "vinted" {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Stan")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.ink2)
                    FlowLayout(spacing: 6) {
                        ForEach(Array(HuntConditions.all.enumerated()), id: \.offset) { _, item in
                            ChipToggle(title: item.label, active: options.conditions.contains(item.key)) {
                                if options.conditions.contains(item.key) {
                                    options.conditions.remove(item.key)
                                } else {
                                    options.conditions.insert(item.key)
                                }
                            }
                        }
                    }
                    Text("Puste = każdy stan. Filtruję tylko oferty, które mają podany stan.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.ink3)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Kraje sprzedawców")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.ink2)
                    HStack(spacing: 6) {
                        ChipToggle(title: "Wszystkie", active: options.countries.isEmpty) {
                            options.countries = []
                        }
                        ChipToggle(title: "Tylko Polska", active: options.countries == ["PL"]) {
                            options.countries = ["PL"]
                        }
                    }
                    FlowLayout(spacing: 6) {
                        ForEach(Array(CountryList.all.enumerated()), id: \.offset) { _, country in
                            ChipToggle(title: "\(country.name) · \(country.code)", active: options.countries.contains(country.code)) {
                                if options.countries.contains(country.code) {
                                    options.countries.remove(country.code)
                                } else {
                                    options.countries.insert(country.code)
                                }
                            }
                        }
                    }
                    Text("Kraje sprawdzam przy nowych rzeczach, żeby pierwsze pobranie nie zamulało Vinted.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.ink3)
                }
            }
        }
    }
}

// MARK: - Add hunt

struct AddHuntView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var platformChoice = "vinted"
    @State private var urlText = ""
    @State private var nameText = ""
    @State private var options = HuntOptions(intervalS: 2)
    @State private var preview: HuntPreview?
    @State private var previewError = ""
    @State private var optionsPlatform = ""
    @State private var didInitOptions = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Wklej adres wyszukiwania z Vinted albo OLX. Filtry, marki i cena zostaną odczytane z linku.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(alignment: .leading, spacing: 5) {
                        Text("Platforma")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Theme.ink2)
                        PillSegmented(
                            options: [SegmentOption(id: "vinted", label: "Vinted"), SegmentOption(id: "olx", label: "OLX")],
                            selected: platformChoice
                        ) { value in
                            platformChoice = value
                            runPreview(allowAutoDetect: false)
                        }
                    }

                    FormField(
                        label: "Link do wyszukiwania",
                        placeholder: platformChoice == "vinted" ? "https://www.vinted.pl/catalog?..." : "https://www.olx.pl/oferty/q-...?search%5Bfilter_float_price%3Ato%5D=...",
                        text: $urlText,
                        keyboard: .URL,
                        mono: true
                    )

                    previewBox

                    FormField(label: "Nazwa", placeholder: preview?.suggestedName ?? "np. Bluzy do 80 zł", text: $nameText)

                    if let preview = preview, preview.duplicateName == nil {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Ustawienia polowania")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.ink)
                            HuntOptionsForm(platform: preview.platform, options: $options)
                        }
                        .card(padding: 14)
                    }
                }
                .padding(16)
                .padding(.bottom, 24)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle("Nowe polowanie")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Anuluj") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Dodaj") { submit() }
                        .font(.system(size: 15, weight: .semibold))
                        .disabled(preview == nil || preview?.duplicateName != nil)
                }
            }
            .toastOverlay()
        }
        .task(id: urlText) {
            if urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                preview = nil
                previewError = ""
                return
            }
            try? await Task.sleep(nanoseconds: 350_000_000)
            if Task.isCancelled { return }
            runPreview(allowAutoDetect: true)
        }
        .onAppear {
            if !didInitOptions {
                didInitOptions = true
                options.intervalS = model.store.speedMode().vinted
            }
        }
    }

    @ViewBuilder
    private var previewBox: some View {
        if !previewError.isEmpty {
            Text(previewError)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.danger)
                .fixedSize(horizontal: false, vertical: true)
                .card(padding: 12, radius: 12)
        } else if let preview = preview {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    PlatformDot(platform: preview.platform)
                    Text("\(preview.platform == "olx" ? "OLX" : "Vinted") · gotowe do dodania")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                }
                if !preview.chips.isEmpty {
                    FlowLayout(spacing: 6) {
                        ForEach(preview.chips, id: \.self) { TagChip(text: $0) }
                    }
                }
                if let duplicate = preview.duplicateName {
                    Text("To polowanie już jest na liście: „\(duplicate)”.")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Theme.danger)
                }
                Text("Nazwa podpowiedziana: \(preview.suggestedName)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.ink3)
            }
            .card(padding: 12, radius: 12)
        } else {
            Text("Wklej link, żeby zobaczyć, co zostanie sprawdzane.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.ink3)
                .card(padding: 12, radius: 12)
        }
    }

    private func runPreview(allowAutoDetect: Bool) {
        let url = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else {
            preview = nil
            previewError = ""
            return
        }
        if allowAutoDetect, let detected = HuntLogic.platformOf(url), detected != platformChoice {
            platformChoice = detected
        }
        do {
            let result = try HuntLogic.preview(url: url, requestedPlatform: platformChoice, existing: model.hunts)
            preview = result
            previewError = ""
            if optionsPlatform != result.platform {
                optionsPlatform = result.platform
                let speed = model.store.speedMode()
                options = HuntOptions(intervalS: result.platform == "olx" ? speed.olx : speed.vinted)
            }
        } catch {
            preview = nil
            previewError = error.localizedDescription
        }
    }

    private func submit() {
        guard let preview = preview, preview.duplicateName == nil else { return }
        if model.addHunt(url: urlText, platform: preview.platform, name: nameText, options: options) != nil {
            dismiss()
        }
    }
}

// MARK: - Edit hunt

struct EditHuntView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    let hunt: SearchHunt

    @State private var name = ""
    @State private var enabled = true
    @State private var options = HuntOptions(intervalS: 5)
    @State private var showDeleteConfirm = false
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 6) {
                            PlatformTag(platform: hunt.platform)
                            Text("Link polowania")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(Theme.ink2)
                        }
                        Button {
                            if let url = URL(string: hunt.url) { openURL(url) }
                        } label: {
                            Text(hunt.url)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(Theme.accent)
                                .multilineTextAlignment(.leading)
                                .lineLimit(4)
                        }
                        .buttonStyle(.plain)
                    }
                    .card(padding: 12, radius: 12)

                    FormField(label: "Nazwa", placeholder: "Nazwa polowania", text: $name)

                    Toggle(isOn: $enabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Polowanie aktywne")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(Theme.ink)
                            Text("Wstrzymane nie pobiera nowych rzeczy.")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.ink3)
                        }
                    }
                    .tint(Theme.accent)
                    .card(padding: 13, radius: 12)

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Ustawienia polowania")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        HuntOptionsForm(platform: hunt.platform, options: $options)
                    }
                    .card(padding: 14)

                    Button {
                        showDeleteConfirm = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "trash")
                            Text("Usuń polowanie")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SecondaryButtonStyle(tint: Theme.danger))
                    .padding(.top, 4)
                }
                .padding(16)
                .padding(.bottom, 24)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle("Ustawienia polowania")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Anuluj") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Zapisz") { save() }
                        .font(.system(size: 15, weight: .semibold))
                }
            }
            .confirmationDialog("Usunąć polowanie?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("Usuń", role: .destructive) {
                    model.deleteHunt(hunt)
                    dismiss()
                }
                Button("Anuluj", role: .cancel) { }
            } message: {
                Text("„\(hunt.name)” zniknie z listy. Rzeczy już znalezione zostaną w feedzie.")
            }
            .toastOverlay()
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            name = hunt.name
            enabled = hunt.enabled
            options = HuntOptions.from(params: hunt.params, intervalS: hunt.intervalS)
        }
    }

    private func save() {
        model.updateHunt(id: hunt.id, name: name, enabled: enabled, options: options)
        dismiss()
    }
}
