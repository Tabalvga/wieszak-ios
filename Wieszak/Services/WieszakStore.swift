import Foundation

/// Local data store: the same role as app/store.py on the desktop.
/// One SQLite file keeps hunts, finds, drafts, finance records, settings and logs.
final class WieszakStore {
    let directory: URL
    let postsDirectory: URL
    let db: SQLiteDB

    static let maxItems = 400
    static let defaultCountries = "PL,SE,LT,SK,HU,RO,CZ,DK,HR,FI,SI,LV,EE"

    static let defaultSettings: [String: Any] = [
        "speed": "fast",
        "ai_key": "",
        "ai_model": "gemini-flash-lite-latest",
        "country_filter": false,
        "countries": defaultCountries,
        "retention_days": 30,
        "notifications": true,
    ]

    private static let itemColumns = "id, platform, item_id, search_id, title, brand, size, condition, price, total_price, currency, photo, photos, url, seller_login, seller_id, seller_country, location, description, summary, listed_at, found_at, is_new, seen, hidden, favourite, shipping_price, shipping_currency, shipping_checked"

    init(directory: URL) throws {
        self.directory = directory
        self.postsDirectory = directory.appendingPathComponent("posts", isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        try fm.createDirectory(at: postsDirectory, withIntermediateDirectories: true)
        self.db = try SQLiteDB(path: directory.appendingPathComponent("wieszak.db").path)
        migrate()
    }

    private func migrate() {
        let schema = """
        CREATE TABLE IF NOT EXISTS settings (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS searches (
            id TEXT PRIMARY KEY,
            platform TEXT NOT NULL,
            name TEXT NOT NULL,
            url TEXT NOT NULL,
            enabled INTEGER NOT NULL DEFAULT 1,
            interval_s INTEGER NOT NULL DEFAULT 5,
            created REAL NOT NULL,
            params TEXT NOT NULL DEFAULT '{}',
            last_check REAL,
            last_status TEXT,
            last_error TEXT,
            hits INTEGER NOT NULL DEFAULT 0,
            initial_done INTEGER NOT NULL DEFAULT 0,
            force_check INTEGER NOT NULL DEFAULT 0,
            UNIQUE(platform, url)
        );
        CREATE TABLE IF NOT EXISTS items (
            id TEXT PRIMARY KEY,
            platform TEXT NOT NULL,
            item_id TEXT NOT NULL,
            search_id TEXT,
            title TEXT,
            brand TEXT,
            size TEXT,
            condition TEXT,
            price REAL,
            total_price REAL,
            currency TEXT DEFAULT 'PLN',
            photo TEXT,
            photos TEXT,
            url TEXT,
            seller_login TEXT,
            seller_id TEXT,
            seller_country TEXT,
            location TEXT,
            description TEXT,
            summary TEXT,
            listed_at REAL,
            found_at REAL NOT NULL,
            is_new INTEGER NOT NULL DEFAULT 0,
            seen INTEGER NOT NULL DEFAULT 0,
            hidden INTEGER NOT NULL DEFAULT 0,
            favourite INTEGER NOT NULL DEFAULT 0,
            shipping_price REAL,
            shipping_currency TEXT,
            shipping_checked REAL,
            raw TEXT
        );
        CREATE INDEX IF NOT EXISTS idx_items_found ON items(found_at DESC);
        CREATE INDEX IF NOT EXISTS idx_items_platform ON items(platform, found_at DESC);
        CREATE INDEX IF NOT EXISTS idx_items_unread ON items(is_new, seen);
        CREATE INDEX IF NOT EXISTS idx_items_search ON items(search_id);
        CREATE TABLE IF NOT EXISTS logs (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            at REAL NOT NULL,
            source TEXT NOT NULL,
            level TEXT NOT NULL,
            message TEXT NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_logs_at ON logs(id DESC);
        CREATE INDEX IF NOT EXISTS idx_logs_source ON logs(source, id DESC);
        CREATE TABLE IF NOT EXISTS posts (
            id TEXT PRIMARY KEY,
            created REAL NOT NULL,
            status TEXT NOT NULL DEFAULT 'draft',
            file TEXT,
            source_name TEXT,
            title TEXT,
            price TEXT,
            brand TEXT,
            size TEXT,
            color TEXT,
            condition TEXT,
            category TEXT,
            defects TEXT,
            tags TEXT,
            description TEXT
        );
        CREATE TABLE IF NOT EXISTS seller_countries (
            seller_id TEXT PRIMARY KEY,
            country TEXT,
            checked_at REAL
        );
        CREATE TABLE IF NOT EXISTS shipping_countries (
            country TEXT PRIMARY KEY,
            price REAL NOT NULL,
            currency TEXT NOT NULL DEFAULT 'PLN',
            checked_at REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS finance_purchases (
            id TEXT PRIMARY KEY,
            source TEXT NOT NULL DEFAULT 'vinted',
            order_id TEXT,
            item_id TEXT,
            title TEXT,
            photo TEXT,
            photo_hash TEXT,
            bought_at REAL,
            price REAL NOT NULL DEFAULT 0,
            shipping REAL NOT NULL DEFAULT 0,
            fee REAL NOT NULL DEFAULT 0,
            total REAL,
            bundle_id TEXT,
            note TEXT,
            raw TEXT,
            created REAL NOT NULL,
            updated REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_finance_bought ON finance_purchases(bought_at DESC);
        CREATE TABLE IF NOT EXISTS finance_sales (
            id TEXT PRIMARY KEY,
            source TEXT NOT NULL DEFAULT 'vinted',
            order_id TEXT,
            item_id TEXT,
            title TEXT,
            photo TEXT,
            photo_hash TEXT,
            sold_at REAL,
            price REAL NOT NULL DEFAULT 0,
            shipping REAL NOT NULL DEFAULT 0,
            fee REAL NOT NULL DEFAULT 0,
            total REAL,
            bundle_id TEXT,
            note TEXT,
            raw TEXT,
            created REAL NOT NULL,
            updated REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_finance_sold ON finance_sales(sold_at DESC);
        CREATE TABLE IF NOT EXISTS finance_links (
            purchase_id TEXT NOT NULL,
            sale_id TEXT NOT NULL,
            confidence REAL NOT NULL DEFAULT 0,
            method TEXT NOT NULL DEFAULT 'manual',
            confirmed INTEGER NOT NULL DEFAULT 1,
            created REAL NOT NULL,
            PRIMARY KEY (purchase_id, sale_id)
        );
        """
        db.exec(schema)
    }

    // MARK: - Settings

    func getSetting(_ key: String) -> Any? {
        let rows = db.query("SELECT value FROM settings WHERE key=?", [key])
        if let row = rows.first, let data = row.str("value").data(using: .utf8),
           let value = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
            return value
        }
        return WieszakStore.defaultSettings[key]
    }

    func setSetting(_ key: String, _ value: Any) {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]),
              let text = String(data: data, encoding: .utf8) else { return }
        db.run("INSERT INTO settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", [key, text])
    }

    func allSettings() -> [String: Any] {
        var values = WieszakStore.defaultSettings
        for row in db.query("SELECT key, value FROM settings") {
            if let data = row.str("value").data(using: .utf8),
               let value = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
                values[row.str("key")] = value
            }
        }
        return values
    }

    func stringSetting(_ key: String, _ fallback: String = "") -> String {
        guard let value = getSetting(key) else { return fallback }
        if let text = value as? String { return text }
        return fallback
    }

    func intSetting(_ key: String, _ fallback: Int) -> Int {
        if let number = getSetting(key) as? NSNumber { return number.intValue }
        if let number = getSetting(key) as? Int { return number }
        if let text = getSetting(key) as? String, let number = Int(text) { return number }
        return fallback
    }

    func boolSetting(_ key: String, _ fallback: Bool) -> Bool {
        if let value = getSetting(key) as? Bool { return value }
        if let number = getSetting(key) as? NSNumber { return number.boolValue }
        if let number = getSetting(key) as? Int { return number != 0 }
        return fallback
    }

    func speedMode() -> SpeedMode {
        SpeedMode.mode(stringSetting("speed", "fast"))
    }

    func setSpeed(_ key: String) {
        guard SpeedMode.all.contains(where: { $0.key == key }) else { return }
        setSetting("speed", key)
        let mode = SpeedMode.mode(key)
        for hunt in hunts() {
            let interval = hunt.platform == "olx" ? mode.olx : mode.vinted
            db.run("UPDATE searches SET interval_s=? WHERE id=?", [interval, hunt.id])
        }
        log("app", "Szybkość: \(mode.label) (Vinted \(mode.vinted) s, OLX \(mode.olx) s)", "info")
    }

    // MARK: - Logs

    func log(_ source: String, _ message: String, _ level: String = "info") {
        let clean = message.replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        db.run("INSERT INTO logs (at, source, level, message) VALUES (?, ?, ?, ?)",
               [Date().timeIntervalSince1970, source, level, clean])
    }

    func logs(source: String = "all", limit: Int = 400) -> [LogLine] {
        let rows: [Row]
        if source == "all" {
            rows = db.query("SELECT * FROM logs ORDER BY id DESC LIMIT ?", [limit])
        } else {
            rows = db.query("SELECT * FROM logs WHERE source=? ORDER BY id DESC LIMIT ?", [source, limit])
        }
        return rows.map { row in
            LogLine(id: row.int64("id"), at: row.dbl("at") ?? 0, source: row.str("source"),
                    level: row.str("level"), message: row.str("message"))
        }
    }

    func clearLogs() {
        db.run("DELETE FROM logs")
    }

    // MARK: - Hunts (searches)

    private func huntFromRow(_ row: Row) -> SearchHunt {
        var params: [String: Any] = [:]
        if let data = row.str("params").data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            params = object
        }
        let status = row.str("last_status")
        return SearchHunt(
            id: row.str("id"), platform: row.str("platform"), name: row.str("name"), url: row.str("url"),
            enabled: row.bool("enabled"), intervalS: row.int("interval_s"), created: row.dbl("created") ?? 0,
            params: params, lastCheck: row.dbl("last_check"), lastStatus: status.isEmpty ? "waiting" : status,
            lastError: row.str("last_error"), hits: row.int("hits"),
            currentHits: row.has("current_hits") ? row.int("current_hits") : row.int("hits"),
            initialDone: row.bool("initial_done"), forceCheck: row.bool("force_check")
        )
    }

    func hunts(platform: String? = nil, enabledOnly: Bool = false) -> [SearchHunt] {
        var sql = "SELECT s.*, (SELECT COUNT(*) FROM items i WHERE i.search_id=s.id AND i.hidden=0) AS current_hits FROM searches s"
        var clauses: [String] = []
        var params: [Any?] = []
        if let platform = platform, !platform.isEmpty {
            clauses.append("s.platform=?")
            params.append(platform)
        }
        if enabledOnly { clauses.append("s.enabled=1") }
        if !clauses.isEmpty { sql += " WHERE " + clauses.joined(separator: " AND ") }
        sql += " ORDER BY s.platform, s.created"
        return db.query(sql, params).map(huntFromRow)
    }

    func hunt(id: String) -> SearchHunt? {
        db.query("SELECT s.*, (SELECT COUNT(*) FROM items i WHERE i.search_id=s.id AND i.hidden=0) AS current_hits FROM searches s WHERE s.id=?", [id])
            .first.map(huntFromRow)
    }

    func huntByURL(platform: String, url: String) -> SearchHunt? {
        db.query("SELECT s.*, (SELECT COUNT(*) FROM items i WHERE i.search_id=s.id AND i.hidden=0) AS current_hits FROM searches s WHERE s.platform=? AND s.url=?", [platform, url])
            .first.map(huntFromRow)
    }

    @discardableResult
    func addHunt(platform: String, name: String, url: String, params: [String: Any], intervalS: Int, enabled: Bool = true) -> SearchHunt? {
        let id = "\(platform)-\(JSONValue.randomHex(10))"
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let paramsData = (try? JSONSerialization.data(withJSONObject: params, options: [])) ?? Data("{}".utf8)
        let paramsText = String(data: paramsData, encoding: .utf8) ?? "{}"
        db.run("INSERT OR IGNORE INTO searches (id, platform, name, url, enabled, interval_s, created, params, last_status) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'waiting')",
               [id, platform, cleanName.isEmpty ? "Polowanie" : cleanName, url, enabled ? 1 : 0, max(1, intervalS), Date().timeIntervalSince1970, paramsText])
        return hunt(id: id)
    }

    func updateHunt(id: String, name: String, enabled: Bool, intervalS: Int, params: [String: Any]) {
        let paramsData = (try? JSONSerialization.data(withJSONObject: params, options: [])) ?? Data("{}".utf8)
        let paramsText = String(data: paramsData, encoding: .utf8) ?? "{}"
        db.run("UPDATE searches SET name=?, enabled=?, interval_s=?, params=? WHERE id=?",
               [name, enabled ? 1 : 0, max(2, min(intervalS, 3600)), paramsText, id])
    }

    func setHuntEnabled(id: String, enabled: Bool) {
        db.run("UPDATE searches SET enabled=? WHERE id=?", [enabled ? 1 : 0, id])
    }

    func markHuntChecked(id: String, status: String, error: String = "", found: Int, inserted: Int, initial: Bool) {
        db.run("UPDATE searches SET last_check=?, last_status=?, last_error=?, hits=hits+?, initial_done=1, force_check=0 WHERE id=?",
               [Date().timeIntervalSince1970, status, String(error.prefix(800)), inserted, id])
    }

    func requestHuntCheck(id: String) {
        db.run("UPDATE searches SET force_check=1 WHERE id=?", [id])
    }

    func deleteHunt(id: String) {
        guard let existing = hunt(id: id) else { return }
        if let replacement = db.query("SELECT s.id FROM searches s WHERE s.platform=? AND s.id<>? ORDER BY (SELECT COUNT(*) FROM items i WHERE i.search_id=s.id) DESC, s.created LIMIT 1", [existing.platform, id]).first {
            db.run("UPDATE items SET search_id=? WHERE search_id=?", [replacement.str("id"), id])
        }
        db.run("DELETE FROM searches WHERE id=?", [id])
    }

    // MARK: - Items

    private func itemFromRow(_ row: Row) -> Item {
        var photos: [String] = []
        if let data = row.str("photos").data(using: .utf8),
           let list = try? JSONSerialization.jsonObject(with: data) as? [String] {
            photos = list
        }
        return Item(
            id: row.str("id"), platform: row.str("platform"), itemId: row.str("item_id"),
            searchId: row.str("search_id"), title: row.str("title"), brand: row.str("brand"),
            size: row.str("size"), condition: row.str("condition"), price: row.dbl("price"),
            totalPrice: row.dbl("total_price"), currency: row.str("currency").isEmpty ? "PLN" : row.str("currency"),
            photo: row.str("photo"), photos: photos, url: row.str("url"), sellerLogin: row.str("seller_login"),
            sellerId: row.str("seller_id"), sellerCountry: row.str("seller_country"),
            location: row.str("location"), description: row.str("description"), summary: row.str("summary"),
            listedAt: row.dbl("listed_at"), foundAt: row.dbl("found_at") ?? 0, isNew: row.bool("is_new"),
            seen: row.bool("seen"), hidden: row.bool("hidden"), favourite: row.bool("favourite"),
            shippingPrice: row.dbl("shipping_price"), shippingCurrency: row.str("shipping_currency"),
            shippingChecked: row.dbl("shipping_checked")
        )
    }

    func item(id: String) -> Item? {
        db.query("SELECT \(WieszakStore.itemColumns) FROM items WHERE id=?", [id]).first.map(itemFromRow)
    }

    func counts() -> Counts {
        let calendar = Calendar.current
        let midnight = calendar.startOfDay(for: Date()).timeIntervalSince1970
        let row = db.query("""
            SELECT
            SUM(CASE WHEN COALESCE(search_id,'')<>'favourites' THEN 1 ELSE 0 END) AS total,
            SUM(CASE WHEN COALESCE(search_id,'')<>'favourites' AND found_at>=? THEN 1 ELSE 0 END) AS today,
            SUM(CASE WHEN COALESCE(search_id,'')<>'favourites' AND is_new=1 AND seen=0 THEN 1 ELSE 0 END) AS unread,
            SUM(CASE WHEN favourite=1 THEN 1 ELSE 0 END) AS favourites,
            MAX(CASE WHEN COALESCE(search_id,'')<>'favourites' THEN found_at END) AS last_found
            FROM items WHERE hidden=0
            """, [midnight]).first
        return Counts(all: row?.int("total") ?? 0, today: row?.int("today") ?? 0,
                      unread: row?.int("unread") ?? 0, favourites: row?.int("favourites") ?? 0,
                      lastFound: row?.dbl("last_found"))
    }

    func feed(platform: String = "all", query: String = "", sort: String = "newest", onlyNew: Bool = false,
              favourites: Bool = false, searchId: String = "", limit: Int = 150, offset: Int = 0) -> (items: [Item], total: Int) {
        var clauses = ["hidden=0"]
        var params: [Any?] = []
        if !favourites { clauses.append("COALESCE(search_id,'')<>'favourites'") }
        if platform == "vinted" || platform == "olx" {
            clauses.append("platform=?")
            params.append(platform)
        }
        if !searchId.isEmpty {
            clauses.append("search_id=?")
            params.append(searchId)
        }
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            let like = "%\(text)%"
            clauses.append("(title LIKE ? OR brand LIKE ? OR seller_login LIKE ? OR summary LIKE ?)")
            params.append(like)
            params.append(like)
            params.append(like)
            params.append(like)
        }
        if onlyNew { clauses.append("is_new=1 AND seen=0") }
        if favourites { clauses.append("favourite=1") }
        let whereSQL = clauses.joined(separator: " AND ")
        let ordering: String
        switch sort {
        case "found": ordering = "found_at DESC, id DESC"
        case "oldest": ordering = "COALESCE(listed_at, found_at) ASC, found_at ASC"
        case "price_asc": ordering = "price IS NULL, price ASC, found_at DESC"
        case "price_desc": ordering = "price IS NULL, price DESC, found_at DESC"
        default: ordering = "COALESCE(listed_at, found_at) DESC, found_at DESC"
        }
        let safeLimit = max(1, min(limit, favourites ? 2000 : WieszakStore.maxItems))
        let safeOffset = max(0, offset)
        let cols = WieszakStore.itemColumns
        var queryParams = params
        if favourites {
            let total = db.query("SELECT COUNT(*) AS n FROM items WHERE \(whereSQL)", params).first?.int("n") ?? 0
            queryParams.append(safeLimit)
            queryParams.append(safeOffset)
            let rows = db.query("SELECT \(cols) FROM items WHERE \(whereSQL) ORDER BY \(ordering) LIMIT ? OFFSET ?", queryParams)
            return (rows.map(itemFromRow), total)
        }
        let window = "SELECT \(cols) FROM items WHERE \(whereSQL) ORDER BY found_at DESC, id DESC LIMIT \(WieszakStore.maxItems)"
        let total = db.query("SELECT COUNT(*) AS n FROM (\(window))", params).first?.int("n") ?? 0
        queryParams.append(safeLimit)
        queryParams.append(safeOffset)
        let rows = db.query("SELECT * FROM (\(window)) ORDER BY \(ordering) LIMIT ? OFFSET ?", queryParams)
        return (rows.map(itemFromRow), total)
    }

    func existingItemIds(platform: String, ids: [String]) -> Set<String> {
        var found = Set<String>()
        let unique = Array(Set(ids))
        guard !unique.isEmpty else { return found }
        var start = 0
        while start < unique.count {
            let chunk = Array(unique[start..<min(start + 400, unique.count)])
            let placeholders = Array(repeating: "?", count: chunk.count).joined(separator: ",")
            var params: [Any?] = [platform]
            params.append(contentsOf: chunk.map { $0 as Any? })
            let rows = db.query("SELECT item_id FROM items WHERE platform=? AND item_id IN (\(placeholders))", params)
            for row in rows { found.insert(row.str("item_id")) }
            start += 400
        }
        return found
    }

    /// Port `store.ingest`: wstawia nowe rzeczy, odświeża znane, nie cofa ukrytych.
    @discardableResult
    func ingest(hunt: SearchHunt, items: [Item], initial: Bool) -> (inserted: Int, newKeys: [String]) {
        if items.isEmpty { return (0, []) }
        let now = Date().timeIntervalSince1970
        var inserted = 0
        var newKeys: [String] = []
        db.exec("BEGIN IMMEDIATE")
        for item in items {
            let key = Item.key(item.platform, item.itemId)
            let existing = db.query("SELECT found_at, is_new, hidden FROM items WHERE id=?", [key]).first
            if existing == nil {
                inserted += 1
                newKeys.append(key)
                let photosData = (try? JSONSerialization.data(withJSONObject: item.photos, options: [])) ?? Data("[]".utf8)
                let photosText = String(data: photosData, encoding: .utf8) ?? "[]"
                db.run("""
                    INSERT INTO items (id, platform, item_id, search_id, title, brand, size, condition, price, total_price, currency, photo, photos, url, seller_login, seller_id, seller_country, location, description, summary, listed_at, found_at, is_new, seen, hidden, favourite)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 0, 0)
                    """, [
                        key, item.platform, item.itemId, hunt.id, item.title, item.brand, item.size, item.condition,
                        item.price, item.totalPrice, item.currency.isEmpty ? "PLN" : item.currency, item.photo, photosText,
                        item.url, item.sellerLogin, item.sellerId, item.sellerCountry, item.location, item.description,
                        item.summary, item.listedAt, now, initial ? 0 : 1,
                    ])
            } else {
                func nilIfEmpty(_ value: String) -> Any? { value.isEmpty ? nil : value }
                db.run("""
                    UPDATE items SET price=?, total_price=?, currency=?, photo=?, title=COALESCE(?, title), brand=COALESCE(?, brand), size=COALESCE(?, size), condition=COALESCE(?, condition), seller_country=COALESCE(NULLIF(?, ''), seller_country) WHERE id=?
                    """, [
                        item.price, item.totalPrice, item.currency.isEmpty ? "PLN" : item.currency, item.photo,
                        nilIfEmpty(item.title), nilIfEmpty(item.brand), nilIfEmpty(item.size), nilIfEmpty(item.condition),
                        item.sellerCountry, key,
                    ])
            }
        }
        trimItems()
        prefillCachedShippingInCurrentTransaction()
        db.exec("COMMIT")
        if inserted > 0 {
            seedItemCountries()
            if inserted >= WieszakStore.maxItems {
                let cycles = inserted / WieszakStore.maxItems
                for _ in 0..<cycles {
                    log(hunt.platform, "Limit \(WieszakStore.maxItems) rzeczy: przewinięto okno — \(WieszakStore.maxItems) nowych, najstarsze usunięte", "info")
                }
            }
        }
        return (inserted, newKeys)
    }

    private func trimItems() {
        let count = db.query("SELECT COUNT(*) AS n FROM items WHERE favourite=0").first?.int("n") ?? 0
        let excess = count - WieszakStore.maxItems
        if excess <= 0 { return }
        db.run("DELETE FROM items WHERE id IN (SELECT id FROM items WHERE favourite=0 ORDER BY found_at ASC, id ASC LIMIT ?)", [excess])
    }

    func itemFlags(id: String, seen: Bool? = nil, hidden: Bool? = nil, favourite: Bool? = nil, isNew: Bool? = nil) {
        if let seen = seen { db.run("UPDATE items SET seen=? WHERE id=?", [seen ? 1 : 0, id]) }
        if let hidden = hidden { db.run("UPDATE items SET hidden=? WHERE id=?", [hidden ? 1 : 0, id]) }
        if let favourite = favourite { db.run("UPDATE items SET favourite=? WHERE id=?", [favourite ? 1 : 0, id]) }
        if let isNew = isNew { db.run("UPDATE items SET is_new=? WHERE id=?", [isNew ? 1 : 0, id]) }
    }

    @discardableResult
    func markAllSeen() -> Int {
        let before = db.query("SELECT COUNT(*) AS n FROM items WHERE seen=0").first?.int("n") ?? 0
        db.run("UPDATE items SET seen=1 WHERE seen=0")
        return before
    }

    func pendingEnrichment(limit: Int = 8) -> [Item] {
        let rows = db.query("SELECT \(WieszakStore.itemColumns) FROM items WHERE platform='vinted' AND shipping_checked IS NULL AND hidden=0 ORDER BY found_at DESC LIMIT ?", [limit])
        return rows.map(itemFromRow)
    }

    func setItemEnrichment(id: String, shippingPrice: Double?, shippingCurrency: String, sellerCountry: String) {
        db.run("UPDATE items SET shipping_price=?, shipping_currency=?, seller_country=COALESCE(NULLIF(?, ''), seller_country), shipping_checked=? WHERE id=?",
               [shippingPrice, shippingCurrency, sellerCountry, Date().timeIntervalSince1970, id])
    }

    // MARK: - Seller countries and cached shipping

    func sellerCountry(sellerId: String) -> String? {
        guard !sellerId.isEmpty else { return nil }
        guard let row = db.query("SELECT country FROM seller_countries WHERE seller_id=?", [sellerId]).first else { return nil }
        let value = row.str("country")
        return value.isEmpty ? nil : value
    }

    func hasSellerCountryRow(sellerId: String) -> Bool {
        db.query("SELECT 1 AS x FROM seller_countries WHERE seller_id=?", [sellerId]).first != nil
    }

    func saveSellerCountry(sellerId: String, country: String?) {
        let code = (country ?? "").uppercased()
        guard !sellerId.isEmpty else { return }
        db.run("INSERT INTO seller_countries (seller_id, country, checked_at) VALUES (?, ?, ?) ON CONFLICT(seller_id) DO UPDATE SET country=excluded.country, checked_at=excluded.checked_at",
               [sellerId, code, Date().timeIntervalSince1970])
        if !code.isEmpty {
            db.run("UPDATE items SET seller_country=? WHERE seller_id=? AND seller_country=''", [code, sellerId])
            prefillCachedShipping()
        }
    }

    func seedItemCountries() {
        db.run("""
            UPDATE items SET seller_country=(SELECT country FROM seller_countries sc WHERE sc.seller_id=items.seller_id AND sc.country<>'' LIMIT 1)
            WHERE platform='vinted' AND seller_country='' AND EXISTS (SELECT 1 FROM seller_countries sc WHERE sc.seller_id=items.seller_id AND sc.country<>'')
            """)
        prefillCachedShipping()
    }

    private let prefillSQL = """
        UPDATE items SET
        shipping_price=(SELECT price FROM shipping_countries sc WHERE sc.country=items.seller_country),
        shipping_currency=(SELECT currency FROM shipping_countries sc WHERE sc.country=items.seller_country)
        WHERE platform='vinted' AND shipping_price IS NULL AND seller_country<>''
        AND EXISTS (SELECT 1 FROM shipping_countries sc WHERE sc.country=items.seller_country)
        """

    private func prefillCachedShippingInCurrentTransaction() {
        db.run(prefillSQL)
    }

    func prefillCachedShipping() {
        db.run(prefillSQL)
    }

    func countryShipping(country: String, maxAge: Double = 7 * 86400) -> (Double, String)? {
        let code = country.uppercased()
        guard !code.isEmpty, let row = db.query("SELECT country, price, currency, checked_at FROM shipping_countries WHERE country=?", [code]).first else { return nil }
        let checkedAt = row.dbl("checked_at") ?? 0
        if Date().timeIntervalSince1970 - checkedAt > maxAge { return nil }
        guard let price = row.dbl("price") else { return nil }
        return (price, row.str("currency").isEmpty ? "PLN" : row.str("currency"))
    }

    func saveCountryShipping(country: String, price: Double, currency: String) {
        let code = country.uppercased()
        guard !code.isEmpty, price > 0 else { return }
        db.run("""
            INSERT INTO shipping_countries (country, price, currency, checked_at) VALUES (?, ?, ?, ?)
            ON CONFLICT(country) DO UPDATE SET price=MIN(shipping_countries.price, excluded.price), currency=excluded.currency, checked_at=excluded.checked_at
            """, [code, price, currency.isEmpty ? "PLN" : currency, Date().timeIntervalSince1970])
    }

    // MARK: - Posts (szkice)

    private func postFromRow(_ row: Row) -> Post {
        Post(id: row.str("id"), created: row.dbl("created") ?? 0, status: row.str("status"),
             file: row.str("file"), sourceName: row.str("source_name"), title: row.str("title"),
             price: row.str("price"), brand: row.str("brand"), size: row.str("size"),
             color: row.str("color"), condition: row.str("condition"), category: row.str("category"),
             defects: row.str("defects"), tags: row.str("tags"), description: row.str("description"))
    }

    func posts() -> [Post] {
        db.query("SELECT * FROM posts ORDER BY created DESC").map(postFromRow)
    }

    func post(id: String) -> Post? {
        db.query("SELECT * FROM posts WHERE id=?", [id]).first.map(postFromRow)
    }

    func savePost(_ post: Post) {
        db.run("""
            INSERT INTO posts (id, created, status, file, source_name, title, price, brand, size, color, condition, category, defects, tags, description)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET created=excluded.created, status=excluded.status, file=excluded.file,
            source_name=excluded.source_name, title=excluded.title, price=excluded.price, brand=excluded.brand,
            size=excluded.size, color=excluded.color, condition=excluded.condition, category=excluded.category,
            defects=excluded.defects, tags=excluded.tags, description=excluded.description
            """, [post.id, post.created, post.status, post.file, post.sourceName, post.title, post.price,
                  post.brand, post.size, post.color, post.condition, post.category, post.defects, post.tags, post.description])
    }

    @discardableResult
    func deletePost(id: String) -> Post? {
        guard let existing = post(id: id) else { return nil }
        db.run("DELETE FROM posts WHERE id=?", [id])
        return existing
    }

    func postImageURL(_ post: Post) -> URL? {
        guard !post.file.isEmpty else { return nil }
        return postsDirectory.appendingPathComponent(post.file)
    }

    // MARK: - Finance

    private func financeRow(_ row: Row, dateColumn: String) -> FinanceRecord {
        FinanceRecord(
            id: row.str("id"), source: row.str("source"), orderId: row.str("order_id"), itemId: row.str("item_id"),
            title: row.str("title"), photo: row.str("photo"), photoHash: row.str("photo_hash"),
            date: row.dbl(dateColumn), price: row.dbl("price") ?? 0, shipping: row.dbl("shipping") ?? 0,
            fee: row.dbl("fee") ?? 0, total: row.dbl("total"), bundleId: row.str("bundle_id"),
            note: row.str("note"), raw: row.str("raw"), created: row.dbl("created") ?? 0,
            updated: row.dbl("updated") ?? 0
        )
    }

    func financePurchases() -> [FinanceRecord] {
        db.query("SELECT * FROM finance_purchases ORDER BY COALESCE(bought_at, created) DESC").map { financeRow($0, dateColumn: "bought_at") }
    }

    func financeSales() -> [FinanceRecord] {
        db.query("SELECT * FROM finance_sales ORDER BY COALESCE(sold_at, created) DESC").map { financeRow($0, dateColumn: "sold_at") }
    }

    func financeLinks() -> [FinanceLink] {
        db.query("SELECT * FROM finance_links ORDER BY created DESC").map { row in
            FinanceLink(purchaseId: row.str("purchase_id"), saleId: row.str("sale_id"),
                        confidence: row.dbl("confidence") ?? 0, method: row.str("method"), created: row.dbl("created") ?? 0)
        }
    }

    private func upsertFinance(table: String, dateColumn: String, record: FinanceRecord) {
        let now = Date().timeIntervalSince1970
        let created = record.created > 0 ? record.created : now
        let sql = """
            INSERT INTO \(table) (id, source, order_id, item_id, title, photo, photo_hash, \(dateColumn), price, shipping, fee, total, bundle_id, note, raw, created, updated)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET source=excluded.source, order_id=excluded.order_id, item_id=excluded.item_id,
            title=excluded.title, photo=excluded.photo, photo_hash=excluded.photo_hash, \(dateColumn)=excluded.\(dateColumn),
            price=excluded.price, shipping=excluded.shipping, fee=excluded.fee, total=excluded.total,
            bundle_id=excluded.bundle_id, note=excluded.note, raw=excluded.raw, updated=excluded.updated
            """
        db.run(sql, [record.id, record.source, record.orderId, record.itemId, record.title, record.photo, record.photoHash,
                     record.date, record.price, record.shipping, record.fee, record.total, record.bundleId, record.note,
                     record.raw, created, now])
    }

    func financeLink(purchaseId: String, saleId: String, confidence: Double = 1.0, method: String = "manual") {
        db.run("DELETE FROM finance_links WHERE sale_id=? OR purchase_id=?", [saleId, purchaseId])
        db.run("INSERT OR REPLACE INTO finance_links (purchase_id, sale_id, confidence, method, confirmed, created) VALUES (?, ?, ?, ?, 1, ?)",
               [purchaseId, saleId, confidence, method, Date().timeIntervalSince1970])
    }

    func financeUnlink(saleId: String) {
        db.run("DELETE FROM finance_links WHERE sale_id=?", [saleId])
    }

    func financeDelete(kind: String, recordId: String) {
        let table = kind == "purchase" ? "finance_purchases" : "finance_sales"
        db.run("DELETE FROM \(table) WHERE id=?", [recordId])
        if kind == "purchase" {
            db.run("DELETE FROM finance_links WHERE purchase_id=?", [recordId])
        } else {
            db.run("DELETE FROM finance_links WHERE sale_id=?", [recordId])
        }
    }

    static func round2(_ value: Double) -> Double { (value * 100).rounded() / 100 }
    static func round1(_ value: Double) -> Double { (value * 10).rounded() / 10 }

    func financeDeals() -> FinanceData {
        let purchases = financePurchases()
        let sales = financeSales()
        let links = financeLinks()
        let purchaseById = Dictionary(uniqueKeysWithValues: purchases.map { ($0.id, $0) })
        let saleById = Dictionary(uniqueKeysWithValues: sales.map { ($0.id, $0) })
        var linkedPurchase: [String: FinanceLink] = [:]
        var linkedSale: [String: FinanceLink] = [:]
        for link in links {
            if purchaseById[link.purchaseId] != nil, saleById[link.saleId] != nil {
                if linkedPurchase[link.purchaseId] == nil { linkedPurchase[link.purchaseId] = link }
                if linkedSale[link.saleId] == nil { linkedSale[link.saleId] = link }
            }
        }
        var deals: [FinanceDeal] = []
        for purchase in purchases {
            let link = linkedPurchase[purchase.id]
            let sale = link.flatMap { saleById[$0.saleId] }
            let cost = purchase.cost
            let revenue = sale?.netRevenue ?? 0
            deals.append(FinanceDeal(
                id: sale?.id ?? purchase.id, purchase: purchase, sale: sale,
                cost: WieszakStore.round2(cost),
                revenue: sale != nil ? WieszakStore.round2(revenue) : nil,
                profit: sale != nil ? WieszakStore.round2(revenue - cost) : nil,
                roi: (sale != nil && cost > 0) ? WieszakStore.round1((revenue - cost) / cost * 100) : nil,
                status: sale != nil ? "sold" : "stock", link: link
            ))
        }
        for sale in sales where linkedSale[sale.id] == nil {
            deals.append(FinanceDeal(
                id: sale.id, purchase: nil, sale: sale, cost: nil,
                revenue: WieszakStore.round2(sale.netRevenue), profit: nil, roi: nil,
                status: "unmatched", link: nil
            ))
        }
        deals.sort { $0.when > $1.when }

        let spent = purchases.reduce(0) { $0 + $1.cost }
        var soldCost = 0.0
        var soldProfit = 0.0
        for link in links {
            if let purchase = purchaseById[link.purchaseId], let sale = saleById[link.saleId] {
                soldCost += purchase.cost
                soldProfit += sale.netRevenue - purchase.cost
            }
        }
        let revenue = sales.reduce(0) { $0 + $1.netRevenue }
        let inStock = purchases.filter { linkedPurchase[$0.id] == nil }.count
        let summary = FinanceSummary(
            spent: WieszakStore.round2(spent), revenue: WieszakStore.round2(revenue),
            profit: WieszakStore.round2(soldProfit), sold: sales.count, inStock: inStock,
            unmatched: deals.filter { $0.status == "unmatched" }.count,
            roi: soldCost > 0 ? WieszakStore.round1(soldProfit / soldCost * 100) : 0
        )
        return FinanceData(deals: deals, purchases: purchases, sales: sales, links: links, summary: summary)
    }

    @discardableResult
    func addManualPurchase(title: String, price: Double, shipping: Double, fee: Double, date: Double?) -> FinanceData {
        let now = Date().timeIntervalSince1970
        let record = FinanceRecord(
            id: "manual-purchase-\(JSONValue.randomHex(12))", source: "manual", orderId: "", itemId: "",
            title: String(title.prefix(200)), photo: "", photoHash: "", date: date ?? now,
            price: price, shipping: shipping, fee: fee, total: price + shipping + fee, bundleId: "",
            note: "", raw: "{\"manual\":true}", created: now, updated: now
        )
        upsertFinance(table: "finance_purchases", dateColumn: "bought_at", record: record)
        return financeDeals()
    }

    @discardableResult
    func addManualSale(title: String, price: Double, shipping: Double, fee: Double, date: Double?, purchaseId: String) -> FinanceData {
        let now = Date().timeIntervalSince1970
        let record = FinanceRecord(
            id: "manual-sale-\(JSONValue.randomHex(12))", source: "manual", orderId: "", itemId: "",
            title: String(title.prefix(200)), photo: "", photoHash: "", date: date ?? now,
            price: price, shipping: shipping, fee: fee, total: price - shipping - fee, bundleId: "",
            note: "", raw: "{\"manual\":true}", created: now, updated: now
        )
        upsertFinance(table: "finance_sales", dateColumn: "sold_at", record: record)
        if !purchaseId.isEmpty {
            financeLink(purchaseId: purchaseId, saleId: record.id, method: "manual")
        }
        return financeDeals()
    }

    @discardableResult
    func addBundle(kind: String, items: [(title: String, price: Double)], shipping: Double, fee: Double, date: Double?) throws -> FinanceData {
        let cleaned = items.map { (title: $0.title.trimmingCharacters(in: .whitespacesAndNewlines), price: $0.price) }
            .filter { !$0.title.isEmpty }
        guard cleaned.count >= 2 else {
            throw WieszakError("Zestaw musi mieć co najmniej dwie rzeczy.")
        }
        let totalItems = cleaned.reduce(0) { $0 + $1.price }
        guard totalItems > 0 else {
            throw WieszakError("Podaj ceny rzeczy w zestawie.")
        }
        let now = Date().timeIntervalSince1970
        let bundleId = "manual-bundle-\(JSONValue.randomHex(10))"
        let when = date ?? now
        for (index, item) in cleaned.enumerated() {
            let share = item.price / totalItems
            let shareShipping = WieszakStore.round2(shipping * share)
            let shareFee = WieszakStore.round2(fee * share)
            let price = WieszakStore.round2(item.price)
            var record = FinanceRecord(
                id: "\(bundleId)-\(index)", source: "manual", orderId: "", itemId: "",
                title: String(item.title.prefix(200)), photo: "", photoHash: "", date: when,
                price: price, shipping: shareShipping, fee: shareFee, total: nil, bundleId: bundleId,
                note: "ręczny zestaw: proporcjonalnie do ceny", raw: "{\"manual_bundle\":true}", created: now, updated: now
            )
            if kind == "purchase" {
                record.total = WieszakStore.round2(price + shareShipping + shareFee)
                upsertFinance(table: "finance_purchases", dateColumn: "bought_at", record: record)
            } else {
                record.total = WieszakStore.round2(price - shareShipping - shareFee)
                upsertFinance(table: "finance_sales", dateColumn: "sold_at", record: record)
            }
        }
        return financeDeals()
    }

    static func textSimilarity(_ left: String, _ right: String) -> Double {
        func clean(_ value: String) -> [Character] {
            let filtered = value.lowercased().unicodeScalars.map { scalar -> Character in
                if CharacterSet.alphanumerics.contains(scalar) || scalar == " " { return Character(scalar) }
                return " "
            }
            let joined = PolishText.collapseSpaces(String(filtered)).trimmingCharacters(in: .whitespacesAndNewlines)
            return Array(joined)
        }
        let a = clean(left), b = clean(right)
        if a.isEmpty || b.isEmpty { return 0 }
        if a == b { return 1 }
        let distance = levenshtein(a, b)
        return max(0, 1.0 - Double(distance) / Double(max(a.count, b.count)))
    }

    private static func levenshtein(_ a: [Character], _ b: [Character]) -> Int {
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var previous = Array(0...b.count)
        var current = Array(repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            current[0] = i
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
            }
            previous = current
        }
        return previous[b.count]
    }

    func financeSuggestions(saleId: String) -> [(purchase: FinanceRecord, score: Double)] {
        guard let sale = financeSales().first(where: { $0.id == saleId }) else { return [] }
        let linked = Set(financeLinks().map { $0.purchaseId })
        var result: [(purchase: FinanceRecord, score: Double)] = []
        for purchase in financePurchases() where !linked.contains(purchase.id) {
            let value = WieszakStore.textSimilarity(purchase.title, sale.title)
            if value >= 0.35 {
                result.append((purchase, (value * 100).rounded() / 100))
            }
        }
        result.sort { $0.score > $1.score }
        return Array(result.prefix(8))
    }

    // MARK: - Maintenance

    func prune() {
        let days = max(1, intSetting("retention_days", 30))
        let now = Date().timeIntervalSince1970
        let cutoff = now - Double(days) * 86400
        db.run("DELETE FROM items WHERE found_at<? AND favourite=0", [cutoff])
        trimItems()
        db.run("DELETE FROM logs WHERE id NOT IN (SELECT id FROM logs ORDER BY id DESC LIMIT 20000)")
        db.run("DELETE FROM logs WHERE at<?", [now - 5 * 86400])
        db.run("DELETE FROM seller_countries WHERE checked_at<?", [now - 30 * 86400])
        db.run("DELETE FROM seller_countries WHERE country=''")
    }

    func exportFeedCSV() -> String {
        let data = feed(limit: WieszakStore.maxItems, offset: 0)
        let columns = ["Platforma", "Tytuł", "Marka", "Rozmiar", "Stan", "Cena", "Cena z ochroną", "Waluta",
                       "Wysyłka od", "Waluta wysyłki", "Sprzedawca", "Kraj", "Lokalizacja", "Znaleziono", "Link"]
        func esc(_ value: String) -> String {
            if value.contains(";") || value.contains("\"") || value.contains("\n") {
                return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            }
            return value
        }
        var lines = [columns.joined(separator: ";")]
        for item in data.items {
            let row: [String] = [
                item.platform, item.title, item.brand, item.size, item.condition,
                item.price.map { VintedParser.formatNumber($0) } ?? "",
                item.totalPrice.map { VintedParser.formatNumber($0) } ?? "",
                item.currency, item.shippingPrice.map { VintedParser.formatNumber($0) } ?? "",
                item.shippingCurrency, item.sellerLogin, item.sellerCountry, item.location,
                Fmt.dateTime(item.foundAt), item.url,
            ]
            lines.append(row.map(esc).joined(separator: ";"))
        }
        return lines.joined(separator: "\n")
    }
}
