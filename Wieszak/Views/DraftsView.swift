import SwiftUI
import PhotosUI
import UIKit

struct DraftsView: View {
    @EnvironmentObject var model: AppModel
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var isUploading = false
    @State private var uploadProgress = ""
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    header
                    aiStrip
                    uploadArea
                    if model.posts.isEmpty {
                        EmptyStateView(
                            icon: "photo.on.rectangle.angled",
                            title: "Jeszcze nie ma szkiców",
                            message: "Wybierz zdjęcia jednej rzeczy. Powstanie tytuł, opis, cena i tagi gotowe do wklejenia na Vinted."
                        )
                    } else {
                        ForEach(model.posts) { post in
                            DraftCard(post: post).environmentObject(model)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 28)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showSettings) { SettingsView().environmentObject(model) }
            .onChange(of: pickerItems) { _, newItems in
                guard !newItems.isEmpty else { return }
                Task { await handlePicked(newItems) }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Szkice")
                .font(.system(size: 32, weight: .bold))
                .foregroundStyle(Theme.ink)
            Text("\(model.posts.count) \(Fmt.plural(model.posts.count, "szkic", "szkice", "szkiców")) · zdjęcia zamienione w gotowe opisy")
                .font(.system(size: 13))
                .foregroundStyle(Theme.ink2)
        }
    }

    private var aiStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 7) {
                LampDot(color: model.hasAIKey() ? Theme.live : Theme.ink3, size: 8).padding(.top, 4)
                if model.hasAIKey() {
                    Text("Gemini gotowy · \(model.aiModel())")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Theme.ink)
                } else {
                    Text("Bez klucza Gemini opisy powstaną z nazw plików. Możesz je potem poprawić ręcznie.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Button(model.hasAIKey() ? "Zmień klucz" : "Dodaj klucz Gemini") {
                showSettings = true
            }
            .buttonStyle(SecondaryButtonStyle(small: true))
        }
        .card(padding: 12, radius: 13)
    }

    @ViewBuilder
    private var uploadArea: some View {
        if isUploading {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(uploadProgress)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(Theme.ink)
                Spacer()
            }
            .card(padding: 14, radius: 14)
        } else {
            PhotosPicker(selection: $pickerItems, maxSelectionCount: 10, matching: .images) {
                HStack(spacing: 11) {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 38, height: 38)
                        .background(Theme.surface2, in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Wybierz zdjęcia z biblioteki")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        Text("Jedna rzecz na raz · do 10 zdjęć")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.ink3)
                    }
                    Spacer()
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.ink3)
                }
                .card(padding: 12, radius: 14)
            }
        }
    }

    private func handlePicked(_ items: [PhotosPickerItem]) async {
        isUploading = true
        let total = items.count
        for (index, item) in items.enumerated() {
            uploadProgress = model.hasAIKey()
                ? "Analizuję zdjęcie… \(index + 1) z \(total)"
                : "Wgrywam zdjęcia… \(index + 1) z \(total)"
            do {
                if let data = try await item.loadTransferable(type: Data.self) {
                    _ = await model.importPhoto(data: data)
                }
            } catch {
                model.showToast("Nie udało się wczytać zdjęcia", error.localizedDescription, kind: "error")
            }
        }
        isUploading = false
        uploadProgress = ""
        pickerItems = []
        model.showToast("Szkice gotowe", "\(total) \(Fmt.plural(total, "rzecz", "rzeczy", "rzeczy")) do przejrzenia")
    }
}

struct DraftCard: View {
    @EnvironmentObject var model: AppModel
    let post: Post

    @State private var title = ""
    @State private var price = ""
    @State private var brand = ""
    @State private var size = ""
    @State private var color = ""
    @State private var condition = ""
    @State private var defects = ""
    @State private var description = ""
    @State private var tags = ""
    @State private var loaded = false
    @State private var savedFlash = false
    @State private var showDeleteConfirm = false
    @State private var flashTask: Task<Void, Never>?

    private var isAnalyzing: Bool { model.analyzingPostIds.contains(post.id) }

    private var imageURLString: String {
        model.store.postImageURL(post)?.absoluteString ?? ""
    }

    private var statusColor: Color {
        switch post.status {
        case "posted", "published": return Theme.live
        default: return Theme.ink2
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .topLeading) {
                RemoteImage(urlString: imageURLString)
                    .frame(height: 230)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                Text(post.statusLabel)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(statusColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.regularMaterial, in: Capsule())
                    .padding(9)
            }

            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title.isEmpty ? "Bez tytułu" : title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                    Text("\(post.sourceName) · \(Fmt.dateTime(post.created))")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.ink3)
                }
                Spacer(minLength: 4)
                Button {
                    Flashcopy.copy(post.description, model: model, message: "Opis skopiowany")
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 12.5, weight: .semibold))
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(SecondaryButtonStyle(small: true))
                .accessibilityLabel("Kopiuj opis")
                Button {
                    showDeleteConfirm = true
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12.5, weight: .semibold))
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(SecondaryButtonStyle(tint: Theme.danger, small: true))
                .accessibilityLabel("Usuń szkic")
            }

            HStack(spacing: 7) {
                Button {
                    Task { await analyze() }
                } label: {
                    HStack(spacing: 4) {
                        if isAnalyzing {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "sparkles")
                        }
                        Text(isAnalyzing ? "Analizuję…" : "Analizuj")
                    }
                }
                .buttonStyle(SecondaryButtonStyle(small: true))
                .disabled(isAnalyzing)

                Button(post.status == "posted" ? "Cofnij" : "Wystawione") {
                    model.togglePostStatus(id: post.id)
                }
                .buttonStyle(SecondaryButtonStyle(small: true))

                Spacer()

                Button(savedFlash ? "Zapisano" : "Zapisz") {
                    saveAndFlash()
                }
                .buttonStyle(SecondaryButtonStyle(tint: savedFlash ? Theme.live : Theme.accent, small: true))
            }

            FormField(label: "Tytuł · maks. 100", placeholder: "Tytuł oferty", text: $title)
                .onChange(of: title) { _, newValue in
                    if newValue.count > 100 { title = String(newValue.prefix(100)) }
                }

            HStack(alignment: .top, spacing: 10) {
                FormField(label: "Cena, PLN", placeholder: "0", text: $price, keyboard: .decimalPad)
                FormField(label: "Marka", placeholder: "Marka", text: $brand)
            }
            HStack(alignment: .top, spacing: 10) {
                FormField(label: "Rozmiar", placeholder: "np. M", text: $size)
                FormField(label: "Kolor", placeholder: "np. szary", text: $color)
            }
            FormField(label: "Stan", placeholder: "np. Bardzo dobry", text: $condition)

            VStack(alignment: .leading, spacing: 5) {
                Text("Opis")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.ink2)
                TextEditor(text: $description)
                    .font(.system(size: 13.5))
                    .frame(minHeight: 116)
                    .padding(8)
                    .scrollContentBackground(.hidden)
                    .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.line, lineWidth: 1))
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("Tagi")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.ink2)
                TextEditor(text: $tags)
                    .font(.system(size: 12, design: .monospaced))
                    .frame(minHeight: 64)
                    .padding(8)
                    .scrollContentBackground(.hidden)
                    .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.line, lineWidth: 1))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    Button("Kopiuj tytuł") {
                        Flashcopy.copy(title, model: model, message: "Tytuł skopiowany")
                    }
                    .buttonStyle(SecondaryButtonStyle(small: true))
                    Button("Kopiuj opis") {
                        Flashcopy.copy(description, model: model, message: "Opis skopiowany")
                    }
                    .buttonStyle(SecondaryButtonStyle(small: true))
                    Button("Odśwież opis") {
                        recompose()
                    }
                    .buttonStyle(SecondaryButtonStyle(small: true))
                }
                .padding(.vertical, 1)
            }
        }
        .card(padding: 13, radius: 16)
        .onAppear {
            if !loaded {
                loaded = true
                load(from: post)
            }
        }
        .onChange(of: post) { _, newPost in
            load(from: newPost)
        }
        .confirmationDialog("Usunąć szkic?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Usuń", role: .destructive) { model.deletePost(id: post.id) }
            Button("Anuluj", role: .cancel) { }
        } message: {
            Text("Zdjęcie i opis znikną z tego iPhone'a.")
        }
    }

    private func load(from source: Post) {
        title = source.title
        price = source.price
        brand = source.brand
        size = source.size
        color = source.color
        condition = source.condition
        defects = source.defects
        description = source.description
        tags = source.tags
    }

    private func currentPost() -> Post {
        var updated = post
        updated.title = title
        updated.price = price
        updated.brand = brand
        updated.size = size
        updated.color = color
        updated.condition = condition
        updated.defects = defects
        updated.description = description
        updated.tags = tags
        return updated
    }

    private func saveAndFlash() {
        let saved = model.savePost(currentPost())
        load(from: saved)
        savedFlash = true
        flashTask?.cancel()
        flashTask = Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if !Task.isCancelled { savedFlash = false }
        }
    }

    private func recompose() {
        let normalizedTags = ContentEngine.normalizeTags(tags)
        tags = normalizedTags
        description = ContentEngine.composePostDescription(size: size, defects: defects, tags: normalizedTags)
        saveAndFlash()
    }

    private func analyze() async {
        guard model.hasAIKey() else {
            model.showToast("Najpierw klucz Gemini", "Dodaj go w Ustawieniach, żeby czytać zdjęcia.", kind: "error")
            return
        }
        _ = await model.analyzePost(id: post.id)
        if let refreshed = model.store.post(id: post.id) {
            load(from: refreshed)
        }
    }
}

enum Flashcopy {
    @MainActor
    static func copy(_ text: String, model: AppModel, message: String) {
        UIPasteboard.general.string = text
        model.showToast(message, "", kind: "info")
    }
}
