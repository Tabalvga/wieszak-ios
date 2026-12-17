import Foundation
import SwiftUI
import UIKit
import BackgroundTasks
import UserNotifications

@MainActor
final class AppModel: ObservableObject {
    static let shared: AppModel = AppModel(demo: UserDefaults.standard.bool(forKey: "wieszakDemo"))
    static let bgTaskIdentifier = "pl.wieszak.app.refresh"

    let store: WieszakStore
    let vinted = VintedClient()
    let olx = OlxClient()
    let isDemo: Bool

    // MARK: Published state

    @Published var hunts: [SearchHunt] = []
    @Published var counts = Counts()
    @Published var feedItems: [Item] = []
    @Published var feedTotal = 0
    @Published var favouriteItems: [Item] = []
    @Published var finance: FinanceData = .empty()
    @Published var posts: [Post] = []
    @Published var logs: [LogLine] = []
    @Published var dataVersion = 0
    @Published var toast: ToastMessage?
    @Published var checkingIds: Set<String> = []
    @Published var analyzingPostIds: Set<String> = []
    @Published var lastFoundAt: Double?
    @Published var notificationsAuthorized = false

    // Today filters
    @Published var platformFilter = "all"
    @Published var searchQuery = ""
    @Published var sortMode = "newest"
    @Published var onlyNew = false
    @Published var onlyFavourites = false
    @Published var feedLimit = 160

    // Logs
    @Published var logSource = "all"

    // MARK: Private

    private var monitorTask: Task<Void, Never>?
    private var enrichTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var enrichPausedUntil: Double = 0
    private var logHeartbeats: [String: Double] = [:]

    // MARK: Init

    init(demo: Bool = false, directory: URL? = nil) {
        self.isDemo = demo
        let fm = FileManager.default
        let dir: URL
        if let directory = directory {
            dir = directory
        } else if demo {
            let tmp = fm.temporaryDirectory.appendingPathComponent("WieszakDemo-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
            try? fm.removeItem(at: tmp)
            dir = tmp
        } else {
            let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
            dir = support.appendingPathComponent("Wieszak", isDirectory: true)
        }
        do {
            store = try WieszakStore(directory: dir)
        } catch {
            let fallback = fm.temporaryDirectory.appendingPathComponent("WieszakFallback-\(UUID().uuidString)", isDirectory: true)
            store = try! WieszakStore(directory: fallback)
        }
        NotificationManager.shared.configure()
        if demo {
            seedDemoData()
        } else {
            store.prune()
            store.log("app", "Wieszak 1.0.0 (iPhone) — uruchomiono", "info")
        }
        refreshAll()
    }

    // MARK: - Refresh

    func refreshAll() {
        hunts = store.hunts()
        counts = store.counts()
        lastFoundAt = counts.lastFound
        refreshFeed(reset: true)
        refreshFavourites()
        finance = store.financeDeals()
        posts = store.posts()
        loadLogs()
        dataVersion += 1
    }

    func refreshHunts() {
        hunts = store.hunts()
    }

    func refreshFeed(reset: Bool = false) {
        if reset { feedLimit = 160 }
        let result = store.feed(platform: platformFilter, query: searchQuery, sort: sortMode,
                                onlyNew: onlyNew, favourites: onlyFavourites, limit: feedLimit, offset: 0)
        feedItems = result.items
        feedTotal = result.total
        counts = store.counts()
        lastFoundAt = counts.lastFound
    }

    func refreshFavourites() {
        let result = store.feed(favourites: true, sort: "newest", limit: 2000, offset: 0)
        favouriteItems = result.items
        counts = store.counts()
    }

    func loadMoreFeed() {
        guard feedItems.count < feedTotal else { return }
        feedLimit = min(feedLimit + 160, 400)
        refreshFeed()
    }

    // MARK: - Today filters

    func setPlatform(_ value: String) {
        platformFilter = value
        refreshFeed(reset: true)
    }

    func setSort(_ value: String) {
        sortMode = value
        refreshFeed(reset: true)
    }

    func setOnlyNew(_ value: Bool) {
        onlyNew = value
        refreshFeed(reset: true)
    }

    func setOnlyFavourites(_ value: Bool) {
        onlyFavourites = value
        refreshFeed(reset: true)
    }

    func setSearchQuery(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == searchQuery { return }
        searchQuery = trimmed
        refreshFeed(reset: true)
    }

    func toggleFavourite(_ item: Item) {
        let next = !item.favourite
        store.itemFlags(id: item.id, favourite: next)
        store.log("app", next ? "Zapisano rzecz: \(item.title)" : "Usunięto z zapisanych: \(item.title)", "debug")
        refreshFeed()
        refreshFavourites()
        dataVersion += 1
        showToast(next ? "Zapisano rzecz" : "Usunięto z zapisanych", item.title)
    }

    func markAllSeen() {
        let marked = store.markAllSeen()
        onlyNew = false
        refreshFeed(reset: true)
        dataVersion += 1
        let subtitle = marked > 0 ? "\(marked) \(Fmt.plural(marked, "rzecz", "rzeczy", "rzeczy"))" : "Wszystko było już przeczytane."
        showToast("Oznaczono jako przeczytane", subtitle)
    }

    func markSeen(_ item: Item) {
        guard item.isNew && !item.seen else { return }
        store.itemFlags(id: item.id, seen: true)
        refreshFeed()
        refreshFavourites()
        dataVersion += 1
    }

    func hideItem(_ item: Item) {
        store.itemFlags(id: item.id, hidden: true)
        refreshFeed()
        refreshFavourites()
        dataVersion += 1
        showToast("Ukryto rzecz", item.title)
    }

    func item(id: String) -> Item? {
        store.item(id: id)
    }

    // MARK: - Toast

    func showToast(_ title: String, _ subtitle: String = "", kind: String = "info") {
        let message = ToastMessage(title: title, subtitle: subtitle, kind: kind)
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            let delay: UInt64 = kind == "error" ? 5_000_000_000 : 3_000_000_000
            try? await Task.sleep(nanoseconds: delay)
            if Task.isCancelled { return }
            if let self = self, self.toast?.id == message.id {
                self.toast = nil
            }
        }
    }

    // MARK: - Hunts

    func addHunt(url: String, platform: String, name: String, options: HuntOptions) -> SearchHunt? {
        do {
            let preview = try HuntLogic.preview(url: url, requestedPlatform: platform, existing: store.hunts())
            if let duplicate = preview.duplicateName {
                showToast("To polowanie już jest na liście", duplicate, kind: "error")
                return nil
            }
            let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let finalName = cleanName.isEmpty ? preview.suggestedName : cleanName
            let params = options.applied(to: preview.params)
            guard let hunt = store.addHunt(platform: preview.platform, name: finalName, url: preview.canonicalURL,
                                           params: params, intervalS: options.clampedInterval, enabled: true) else {
                showToast("Nie udało się dodać polowania", "", kind: "error")
                return nil
            }
            store.log("app", "Dodano polowanie: \(finalName) (\(preview.platform))", "info")
            refreshHunts()
            loadLogs()
            dataVersion += 1
            showToast("Polowanie dodane", finalName)
            if !isDemo { startMonitoring() }
            return hunt
        } catch {
            showToast("Nie udało się dodać", error.localizedDescription, kind: "error")
            return nil
        }
    }

    func updateHunt(id: String, name: String, enabled: Bool, options: HuntOptions) {
        guard let existing = store.hunt(id: id) else { return }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = cleanName.isEmpty ? existing.name : cleanName
        let params = options.applied(to: existing.params)
        store.updateHunt(id: id, name: finalName, enabled: enabled, intervalS: options.clampedInterval, params: params)
        if existing.enabled != enabled {
            store.log("app", "Polowanie „\(finalName)” \(enabled ? "włączone" : "wstrzymane")", "info")
        } else {
            store.log("app", "Zapisano ustawienia polowania: \(finalName)", "info")
        }
        refreshHunts()
        loadLogs()
        dataVersion += 1
        showToast("Polowanie zapisane", finalName)
    }

    func toggleHunt(_ hunt: SearchHunt, enabled: Bool) {
        store.setHuntEnabled(id: hunt.id, enabled: enabled)
        store.log("app", "Polowanie „\(hunt.name)” \(enabled ? "włączone" : "wstrzymane")", "info")
        refreshHunts()
        loadLogs()
        dataVersion += 1
    }

    func deleteHunt(_ hunt: SearchHunt) {
        store.deleteHunt(id: hunt.id)
        store.log("app", "Usunięto polowanie: \(hunt.name)", "info")
        refreshHunts()
        refreshFeed()
        refreshFavourites()
        loadLogs()
        dataVersion += 1
        showToast("Polowanie usunięte", hunt.name)
    }

    func checkNow(_ hunt: SearchHunt) {
        guard hunt.enabled else {
            showToast("To polowanie jest wstrzymane", "Najpierw je włącz.", kind: "error")
            return
        }
        if isDemo {
            refreshHunts()
            return
        }
        store.requestHuntCheck(id: hunt.id)
        store.log("app", "Sprawdzam teraz: \(hunt.name)", "info")
        loadLogs()
        refreshHunts()
        showToast("Sprawdzam teraz", "Wynik pojawi się w Dzienniku.")
        if monitorTask == nil { startMonitoring() }
    }

    func setSpeed(_ key: String) {
        store.setSpeed(key)
        refreshHunts()
        loadLogs()
        dataVersion += 1
        let mode = SpeedMode.mode(key)
        showToast("Szybkość zmieniona", mode.label)
    }

    func manualRefresh() async {
        if !isDemo {
            for hunt in store.hunts(enabledOnly: true) {
                store.requestHuntCheck(id: hunt.id)
            }
            if monitorTask == nil { startMonitoring() }
            try? await Task.sleep(nanoseconds: 700_000_000)
        }
        refreshAll()
    }

    // MARK: - Monitoring (foreground)

    func startMonitoring() {
        guard !isDemo, monitorTask == nil else { return }
        monitorTask = Task { [weak self] in
            await self?.monitorLoop()
        }
    }

    func stopMonitoring() {
        monitorTask?.cancel()
        monitorTask = nil
        enrichTask?.cancel()
        enrichTask = nil
    }

    private func monitorLoop() async {
        while !Task.isCancelled {
            let now = Date().timeIntervalSince1970
            let enabled = store.hunts(enabledOnly: true)
            let speed = store.speedMode()
            var didWork = false
            for hunt in enabled {
                if Task.isCancelled { break }
                let fallback = hunt.platform == "olx" ? speed.olx : speed.vinted
                let interval = Double(hunt.intervalS > 0 ? hunt.intervalS : fallback)
                let last = hunt.lastCheck ?? 0
                let due = hunt.forceCheck || last == 0 || now - last >= max(1, interval)
                if due {
                    didWork = true
                    await performCheck(hunt, notifyOnNew: false)
                }
            }
            let nap: UInt64 = didWork ? 150_000_000 : 400_000_000
            try? await Task.sleep(nanoseconds: nap)
        }
    }

    private func globalCountries() -> Set<String> {
        let raw = store.stringSetting("countries", WieszakStore.defaultCountries)
        return Set(raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }.filter { !$0.isEmpty })
    }

    @discardableResult
    func performCheck(_ hunt: SearchHunt, notifyOnNew: Bool) async -> [Item] {
        if checkingIds.contains(hunt.id) { return [] }
        checkingIds.insert(hunt.id)
        defer { checkingIds.remove(hunt.id) }

        let initial = !hunt.initialDone
        let started = Date().timeIntervalSince1970
        do {
            var items: [Item]
            if hunt.platform == "vinted" {
                items = try await vinted.search(params: hunt.params)
            } else {
                items = try await olx.fetch(params: hunt.params, url: hunt.url)
            }
            if Task.isCancelled { return [] }

            let globalEnabled = store.boolSetting("country_filter", false)
            let globalSet = globalCountries()
            let targetCountries = FilterEngine.effectiveCountries(params: hunt.params, globalEnabled: globalEnabled, globalCountries: globalSet)

            if hunt.platform == "vinted" && !initial && !targetCountries.isEmpty {
                var checkedSellers = Set<String>()
                for index in items.indices {
                    if Task.isCancelled { return [] }
                    if !items[index].sellerCountry.isEmpty { continue }
                    let sellerId = items[index].sellerId
                    if sellerId.isEmpty || checkedSellers.contains(sellerId) { continue }
                    if let cached = store.sellerCountry(sellerId: sellerId) {
                        items[index].sellerCountry = cached
                        continue
                    }
                    if checkedSellers.count >= 8 { continue }
                    checkedSellers.insert(sellerId)
                    if let country = await vinted.sellerCountry(sellerId: sellerId) {
                        store.saveSellerCountry(sellerId: sellerId, country: country)
                        items[index].sellerCountry = country
                    } else {
                        store.saveSellerCountry(sellerId: sellerId, country: "")
                    }
                }
            }

            let filtered = FilterEngine.filter(params: hunt.params, items: items, initial: initial,
                                               globalCountryEnabled: globalEnabled, globalCountries: globalSet,
                                               countryLookup: { [store] sellerId in store.sellerCountry(sellerId: sellerId) })
            let known = store.existingItemIds(platform: hunt.platform, ids: filtered.map { $0.itemId })
            let result = store.ingest(hunt: hunt, items: filtered, initial: initial)
            let elapsedMs = Int((Date().timeIntervalSince1970 - started) * 1000)
            store.markHuntChecked(id: hunt.id, status: "ok", error: "", found: filtered.count, inserted: result.inserted, initial: initial)

            if initial {
                let unit = hunt.platform == "olx" ? "ofert" : "rzeczy"
                store.log(hunt.platform, "Pierwsze sprawdzenie „\(hunt.name)”: \(filtered.count) \(unit)", "info")
            }
            let now = Date().timeIntervalSince1970
            if now - (logHeartbeats[hunt.id] ?? 0) >= 45 {
                logHeartbeats[hunt.id] = now
                store.log(hunt.platform, "Sprawdzono „\(hunt.name)”: \(filtered.count) ofert, \(result.inserted) nowych · \(elapsedMs) ms", "debug")
            }

            refreshHunts()
            refreshFeed()
            refreshFavourites()
            loadLogs()
            dataVersion += 1

            let newItems = filtered.filter { !known.contains($0.itemId) }
            if !newItems.isEmpty {
                if notifyOnNew {
                    NotificationManager.shared.sendNewItems(count: newItems.count, sampleTitle: newItems.first?.title ?? "")
                } else if !initial {
                    let title = newItems.count == 1 ? "Nowa rzecz" : "\(newItems.count) nowych rzeczy"
                    showToast(title, newItems.first?.title ?? "")
                }
            }
            if !isDemo && !store.pendingEnrichment(limit: 1).isEmpty {
                scheduleEnrichment()
            }
            return newItems
        } catch let error as WieszakError {
            if Task.isCancelled { return [] }
            let status: String
            switch error.kind {
            case "blocked": status = "blocked"
            case "rate_limited": status = "limited"
            default: status = "error"
            }
            store.markHuntChecked(id: hunt.id, status: status, error: error.message, found: 0, inserted: 0, initial: initial)
            store.log(hunt.platform, "„\(hunt.name)”: \(error.message)", "error")
            refreshHunts()
            loadLogs()
            dataVersion += 1
            if error.kind == "blocked" || error.kind == "rate_limited" {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
            }
            return []
        } catch {
            if Task.isCancelled { return [] }
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return [] }
            store.markHuntChecked(id: hunt.id, status: "error", error: error.localizedDescription, found: 0, inserted: 0, initial: initial)
            store.log(hunt.platform, "Nieoczekiwany błąd: \(error.localizedDescription)", "error")
            refreshHunts()
            loadLogs()
            dataVersion += 1
            return []
        }
    }

    // MARK: - Enrichment (shipping + seller country)

    private func scheduleEnrichment() {
        guard !isDemo else { return }
        if let task = enrichTask, !task.isCancelled { return }
        enrichTask = Task { [weak self] in
            await self?.runEnrichment()
            self?.enrichTask = nil
        }
    }

    private func runEnrichment() async {
        var processed = 0
        while !Task.isCancelled && processed < 30 {
            if Date().timeIntervalSince1970 < enrichPausedUntil { return }
            let pending = store.pendingEnrichment(limit: 4)
            if pending.isEmpty { return }
            for item in pending {
                if Task.isCancelled { return }
                var shipping: (Double, String)? = nil
                do {
                    shipping = try await vinted.itemShipping(itemId: item.itemId)
                } catch let error as WieszakError {
                    if error.kind == "rate_limited" || error.kind == "blocked" {
                        enrichPausedUntil = Date().timeIntervalSince1970 + 300
                        store.log("app", "Wysyłka: \(error.message). Pauza 5 min.", "warn")
                        loadLogs()
                        return
                    }
                } catch {
                    if Task.isCancelled { return }
                }
                var country = item.sellerCountry.uppercased()
                if country.isEmpty && !item.sellerId.isEmpty {
                    if let cached = store.sellerCountry(sellerId: item.sellerId) {
                        country = cached
                    } else if let fetched = await vinted.sellerCountry(sellerId: item.sellerId) {
                        store.saveSellerCountry(sellerId: item.sellerId, country: fetched)
                        country = fetched
                    } else {
                        store.saveSellerCountry(sellerId: item.sellerId, country: "")
                    }
                }
                if shipping == nil && !country.isEmpty, let cached = store.countryShipping(country: country) {
                    shipping = cached
                }
                if let shipping = shipping, !country.isEmpty, shipping.0 > 0 {
                    store.saveCountryShipping(country: country, price: shipping.0, currency: shipping.1)
                }
                store.setItemEnrichment(id: item.id, shippingPrice: shipping?.0, shippingCurrency: shipping?.1 ?? "", sellerCountry: country)
                processed += 1
                refreshFeed()
                refreshFavourites()
                dataVersion += 1
                try? await Task.sleep(nanoseconds: 450_000_000)
            }
        }
    }

    // MARK: - Settings

    func hasAIKey() -> Bool {
        !store.stringSetting("ai_key", "").isEmpty
    }

    func aiModel() -> String {
        store.stringSetting("ai_model", "gemini-flash-lite-latest")
    }

    func setCountryFilter(_ enabled: Bool) {
        store.setSetting("country_filter", enabled)
        dataVersion += 1
    }

    func setCountries(_ text: String) {
        store.setSetting("countries", String(text.prefix(300)))
        dataVersion += 1
    }

    func setRetentionDays(_ days: Int) {
        store.setSetting("retention_days", days)
        store.prune()
        refreshFeed()
        refreshFavourites()
        loadLogs()
        dataVersion += 1
    }

    func saveAIKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.setSetting("ai_key", trimmed)
        store.log("app", "Zapisano klucz Gemini", "debug")
        dataVersion += 1
        showToast("Klucz Gemini zapisany")
    }

    func clearAIKey() {
        store.setSetting("ai_key", "")
        store.log("app", "Usunięto klucz Gemini", "debug")
        dataVersion += 1
        showToast("Klucz Gemini usunięty")
    }

    func setAIModel(_ model: String) {
        store.setSetting("ai_model", String(model.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)))
        dataVersion += 1
    }

    func refreshNotificationStatus() async {
        let status = await NotificationManager.shared.authorizationStatus()
        notificationsAuthorized = (status == .authorized || status == .provisional || status == .ephemeral)
    }

    func setNotificationsEnabled(_ enabled: Bool) async {
        if enabled {
            let granted = await NotificationManager.shared.requestAuthorization()
            notificationsAuthorized = granted
            if !granted {
                store.setSetting("notifications", false)
                showToast("Brak zgody na powiadomienia", "Włącz je w Ustawieniach iPhone'a dla Wieszaka.", kind: "error")
                dataVersion += 1
                return
            }
        }
        store.setSetting("notifications", enabled)
        dataVersion += 1
    }

    func exportCSV() -> URL? {
        let csv = store.exportFeedCSV()
        let stamp = Fmt.dayKey(Date().timeIntervalSince1970) + "-" + Fmt.clockSeconds(Date().timeIntervalSince1970).replacingOccurrences(of: ":", with: "")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("wieszak-znaleziska-\(stamp).csv")
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(Data(csv.utf8))
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            showToast("Nie udało się wyeksportować", error.localizedDescription, kind: "error")
            return nil
        }
    }

    // MARK: - Logs

    func loadLogs() {
        logs = store.logs(source: logSource, limit: 400)
    }

    func setLogSource(_ source: String) {
        logSource = source
        loadLogs()
    }

    func clearLogs() {
        store.clearLogs()
        store.log("app", "Dziennik wyczyszczony", "info")
        loadLogs()
        dataVersion += 1
        showToast("Dziennik wyczyszczony")
    }

    // MARK: - Sketches (drafts)

    @discardableResult
    func importPhoto(data: Data) async -> Post? {
        guard let image = UIImage(data: data) else {
            showToast("Nieobsługiwany plik zdjęcia", "", kind: "error")
            return nil
        }
        let normalized = image.normalizedForUpload(maxSide: 1600)
        guard let jpeg = normalized.jpegData(compressionQuality: 0.88) else {
            showToast("Nie udało się przetworzyć zdjęcia", "", kind: "error")
            return nil
        }
        let file = "\(Int(Date().timeIntervalSince1970))-\(JSONValue.randomHex(8)).jpg"
        let url = store.postsDirectory.appendingPathComponent(file)
        do {
            try jpeg.write(to: url, options: .atomic)
        } catch {
            showToast("Nie udało się zapisać zdjęcia", error.localizedDescription, kind: "error")
            return nil
        }
        var post = ContentEngine.heuristicPost(filename: "")
        post.file = file
        post.sourceName = "zdjęcie.jpg"
        store.savePost(post)
        posts = store.posts()
        dataVersion += 1
        if hasAIKey() {
            _ = await analyzePost(id: post.id)
        }
        return store.post(id: post.id)
    }

    @discardableResult
    func analyzePost(id: String) async -> Bool {
        guard let post = store.post(id: id) else { return false }
        let key = store.stringSetting("ai_key", "")
        guard !key.isEmpty else {
            showToast("Najpierw klucz Gemini", "Dodaj go w Ustawieniach, żeby czytać zdjęcia.", kind: "error")
            return false
        }
        guard let imageURL = store.postImageURL(post), let data = try? Data(contentsOf: imageURL) else {
            showToast("Zdjęcie szkicu zniknęło", "", kind: "error")
            return false
        }
        analyzingPostIds.insert(id)
        defer { analyzingPostIds.remove(id) }
        do {
            let result = try await GeminiClient.analyzePost(imageData: data, mimeType: "image/jpeg", key: key, model: aiModel())
            guard var updated = store.post(id: id) else { return false }
            ContentEngine.applyAnalysis(result, to: &updated)
            store.savePost(updated)
            posts = store.posts()
            dataVersion += 1
            showToast("Szkic uzupełniony", updated.title)
            return true
        } catch {
            showToast("Gemini: \(error.localizedDescription)", "", kind: "error")
            return false
        }
    }

    /// Zapisuje szkic z polami z karty (normalizuje tagi i dopasowuje tytuł).
    @discardableResult
    func savePost(_ post: Post) -> Post {
        var updated = post
        updated.tags = ContentEngine.normalizeTags(updated.tags)
        let draft: [String: Any] = ["brand": updated.brand, "color": updated.color, "category": updated.category,
                                    "size": updated.size, "condition": updated.condition, "tags": updated.tags]
        updated.title = ContentEngine.fitTitle(updated.title, draft: draft)
        store.savePost(updated)
        posts = store.posts()
        dataVersion += 1
        return updated
    }

    func togglePostStatus(id: String) {
        guard var post = store.post(id: id) else { return }
        post.status = post.status == "posted" ? "draft" : "posted"
        store.savePost(post)
        posts = store.posts()
        dataVersion += 1
    }

    func deletePost(id: String) {
        if let removed = store.deletePost(id: id), !removed.file.isEmpty {
            try? FileManager.default.removeItem(at: store.postsDirectory.appendingPathComponent(removed.file))
        }
        posts = store.posts()
        dataVersion += 1
        showToast("Szkic usunięty")
    }

    // MARK: - Finance

    func financeAddPurchase(title: String, price: Double, shipping: Double, fee: Double, date: Double?) {
        finance = store.addManualPurchase(title: title, price: price, shipping: shipping, fee: fee, date: date)
        store.log("app", "Dodano zakup: \(title)", "info")
        loadLogs()
        dataVersion += 1
        showToast("Zakup dodany", title)
    }

    func financeAddSale(title: String, price: Double, shipping: Double, fee: Double, date: Double?, purchaseId: String) {
        finance = store.addManualSale(title: title, price: price, shipping: shipping, fee: fee, date: date, purchaseId: purchaseId)
        store.log("app", "Dodano sprzedaż: \(title)", "info")
        loadLogs()
        dataVersion += 1
        showToast("Sprzedaż dodana", title)
    }

    func financeAddBundle(kind: String, items: [(title: String, price: Double)], shipping: Double, fee: Double, date: Double?) -> Bool {
        do {
            finance = try store.addBundle(kind: kind, items: items, shipping: shipping, fee: fee, date: date)
            store.log("app", "Dodano zestaw (\(kind == "purchase" ? "zakup" : "sprzedaż")): \(items.count) pozycji", "info")
            loadLogs()
            dataVersion += 1
            showToast("Zestaw dodany")
            return true
        } catch {
            showToast("Nie udało się dodać zestawu", error.localizedDescription, kind: "error")
            return false
        }
    }

    func financeLink(purchaseId: String, saleId: String) {
        store.financeLink(purchaseId: purchaseId, saleId: saleId, method: "manual")
        finance = store.financeDeals()
        store.log("app", "Połączono sprzedaż z zakupem", "debug")
        loadLogs()
        dataVersion += 1
        showToast("Połączono")
    }

    func financeUnlink(saleId: String) {
        store.financeUnlink(saleId: saleId)
        finance = store.financeDeals()
        dataVersion += 1
    }

    func financeDelete(kind: String, id: String) {
        store.financeDelete(kind: kind, recordId: id)
        finance = store.financeDeals()
        dataVersion += 1
        showToast("Pozycja usunięta")
    }

    func financeSuggestions(saleId: String) -> [(purchase: FinanceRecord, score: Double)] {
        store.financeSuggestions(saleId: saleId)
    }

    // MARK: - Scene phase and background refresh

    func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .active:
            if !isDemo { startMonitoring() }
            Task { await refreshNotificationStatus() }
        case .background:
            stopMonitoring()
            scheduleBackgroundRefresh()
        default:
            break
        }
    }

    func scheduleBackgroundRefresh() {
        guard !isDemo else { return }
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: AppModel.bgTaskIdentifier)
        let request = BGAppRefreshTaskRequest(identifier: AppModel.bgTaskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // Symulator i środowiska bez uprawnień: BGAppRefresh nie jest dostępny — ignorujemy.
        }
    }

    func handleBackgroundRefresh(task: BGAppRefreshTask) {
        scheduleBackgroundRefresh()
        let work = Task { [weak self] in
            guard let self = self else {
                task.setTaskCompleted(success: false)
                return
            }
            _ = await self.runBackgroundChecks()
            task.setTaskCompleted(success: true)
        }
        task.expirationHandler = {
            work.cancel()
        }
    }

    func runBackgroundChecks() async -> Int {
        guard store.boolSetting("notifications", true) else { return 0 }
        let enabled = store.hunts(enabledOnly: true)
        var totalNew = 0
        var sampleTitle = ""
        var vintedCount = 0
        var olxCount = 0
        for hunt in enabled {
            if Task.isCancelled { break }
            if hunt.platform == "vinted" {
                vintedCount += 1
                if vintedCount > 4 { continue }
            } else {
                olxCount += 1
                if olxCount > 2 { continue }
            }
            let fresh = await performCheck(hunt, notifyOnNew: false)
            totalNew += fresh.count
            if sampleTitle.isEmpty, let first = fresh.first { sampleTitle = first.title }
        }
        if totalNew > 0 {
            NotificationManager.shared.sendNewItems(count: totalNew, sampleTitle: sampleTitle)
        }
        return totalNew
    }
}
