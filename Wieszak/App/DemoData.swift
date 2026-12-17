import UIKit
import Foundation

/// Grafiki demonstracyjne do zrzutów ekranu z symulatora (bez sieci).
enum DemoArt {
    private static let palettes: [(UIColor, UIColor)] = [
        (UIColor(red: 0.96, green: 0.78, blue: 0.80, alpha: 1), UIColor(red: 0.78, green: 0.45, blue: 0.52, alpha: 1)),
        (UIColor(red: 0.18, green: 0.20, blue: 0.25, alpha: 1), UIColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 1)),
        (UIColor(red: 0.93, green: 0.87, blue: 0.76, alpha: 1), UIColor(red: 0.72, green: 0.58, blue: 0.42, alpha: 1)),
        (UIColor(red: 0.15, green: 0.45, blue: 0.78, alpha: 1), UIColor(red: 0.07, green: 0.24, blue: 0.48, alpha: 1)),
        (UIColor(red: 0.42, green: 0.55, blue: 0.42, alpha: 1), UIColor(red: 0.20, green: 0.31, blue: 0.22, alpha: 1)),
        (UIColor(red: 0.55, green: 0.42, blue: 0.34, alpha: 1), UIColor(red: 0.32, green: 0.23, blue: 0.18, alpha: 1)),
        (UIColor(red: 0.86, green: 0.86, blue: 0.84, alpha: 1), UIColor(red: 0.64, green: 0.65, blue: 0.66, alpha: 1)),
        (UIColor(red: 0.25, green: 0.25, blue: 0.28, alpha: 1), UIColor(red: 0.11, green: 0.11, blue: 0.13, alpha: 1)),
        (UIColor(red: 0.97, green: 0.83, blue: 0.62, alpha: 1), UIColor(red: 0.85, green: 0.55, blue: 0.35, alpha: 1)),
        (UIColor(red: 0.70, green: 0.76, blue: 0.86, alpha: 1), UIColor(red: 0.38, green: 0.46, blue: 0.62, alpha: 1)),
        (UIColor(red: 0.92, green: 0.90, blue: 0.86, alpha: 1), UIColor(red: 0.74, green: 0.70, blue: 0.64, alpha: 1)),
        (UIColor(red: 0.62, green: 0.26, blue: 0.30, alpha: 1), UIColor(red: 0.36, green: 0.12, blue: 0.16, alpha: 1)),
        (UIColor(red: 0.24, green: 0.52, blue: 0.54, alpha: 1), UIColor(red: 0.10, green: 0.27, blue: 0.31, alpha: 1)),
        (UIColor(red: 0.86, green: 0.72, blue: 0.86, alpha: 1), UIColor(red: 0.52, green: 0.38, blue: 0.58, alpha: 1)),
    ]

    static func makeImage(index: Int, size: CGSize = CGSize(width: 620, height: 860)) -> UIImage {
        let palette = palettes[abs(index) % palettes.count]
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { context in
            let cg = context.cgContext
            let colors = [palette.0.cgColor, palette.1.cgColor] as CFArray
            let space = CGColorSpaceCreateDeviceRGB()
            if let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1]) {
                cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width * 0.3, y: size.height),
                                      options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            // Delikatne tło: duże koło
            cg.setFillColor(UIColor(white: 1, alpha: 0.08).cgColor)
            cg.fillEllipse(in: CGRect(x: size.width * 0.12, y: size.height * 0.10, width: size.width * 0.76, height: size.width * 0.76))
            // Symbol ubrania na środku
            let symbolName: String
            switch abs(index) % 4 {
            case 0: symbolName = "tshirt"
            case 1: symbolName = "hanger"
            case 2: symbolName = "tshirt.fill"
            default: symbolName = "hanger"
            }
            let config = UIImage.SymbolConfiguration(pointSize: size.width * 0.46, weight: .regular)
            if let symbol = UIImage(systemName: symbolName, withConfiguration: config)?
                .withTintColor(UIColor(white: 1, alpha: 0.88), renderingMode: .alwaysOriginal) {
                let symbolSize = symbol.size
                let rect = CGRect(x: (size.width - symbolSize.width) / 2,
                                  y: (size.height - symbolSize.height) / 2,
                                  width: symbolSize.width, height: symbolSize.height)
                symbol.draw(in: rect)
            }
            // Metka w prawym dolnym rogu
            cg.setFillColor(UIColor(white: 1, alpha: 0.22).cgColor)
            let tag = CGRect(x: size.width * 0.70, y: size.height * 0.86, width: size.width * 0.20, height: size.width * 0.065)
            cg.addPath(UIBezierPath(roundedRect: tag, cornerRadius: tag.height / 2).cgPath)
            cg.fillPath()
        }
    }
}

extension AppModel {
    /// Wypełnia bazę demonstracyjnymi danymi (tylko gdy aplikacja uruchomiona z `-wieszakDemo 1`).
    func seedDemoData() {
        let store = self.store
        let now = Date().timeIntervalSince1970
        let fm = FileManager.default
        let imagesDir = store.directory.appendingPathComponent("DemoImages", isDirectory: true)
        try? fm.createDirectory(at: imagesDir, withIntermediateDirectories: true)

        var imagePaths: [String] = []
        for index in 0..<10 {
            let url = imagesDir.appendingPathComponent("demo\(index).jpg")
            if let data = DemoArt.makeImage(index: index).jpegData(compressionQuality: 0.9) {
                try? data.write(to: url, options: .atomic)
            }
            imagePaths.append(url.absoluteString)
        }

        // MARK: Hunts
        guard let vintedHunt = store.addHunt(
            platform: "vinted", name: "Wszystko dobre",
            url: "https://www.vinted.pl/catalog?brand_ids=29507,57822,12235,3487,2037,291822&currency=PLN&order=newest_first&price_to=80&search_text=*&status_ids=3,2,1,6",
            params: ["brand_ids": "29507,57822,12235,3487,2037,291822", "currency": "PLN", "order": "newest_first",
                     "price_to": "80", "search_text": "*", "status_ids": "3,2,1,6"],
            intervalS: 2, enabled: true
        ) else { return }

        if let behringer = store.addHunt(
            platform: "vinted", name: "behringer",
            url: "https://www.vinted.pl/catalog?brand_ids=489117&currency=PLN&order=newest_first&price_to=100&search_text=behringer+umc22",
            params: ["brand_ids": "489117", "currency": "PLN", "order": "newest_first", "price_to": "100", "search_text": "behringer umc22"],
            intervalS: 2, enabled: true
        ) {
            store.markHuntChecked(id: behringer.id, status: "ok", found: 0, inserted: 0, initial: true)
        }

        if let nike = store.addHunt(
            platform: "olx", name: "Nike shirt under 5 PLN",
            url: "https://www.olx.pl/oferty/q-nike-shirt/?search%5Bfilter_float_price%3Ato%5D=5",
            params: ["query": "nike shirt", "max_price": 5.0, "app_required": "", "app_exclude": ""],
            intervalS: 10, enabled: true
        ) {
            store.markHuntChecked(id: nike.id, status: "ok", found: 0, inserted: 0, initial: true)
        }

        let jacketsHunt = store.addHunt(
            platform: "olx", name: "Kurtki vintage",
            url: "https://www.olx.pl/oferty/q-kurtka-vintage/?search%5Bfilter_float_price%3Ato%5D=150",
            params: ["query": "kurtka vintage", "max_price": 150.0],
            intervalS: 10, enabled: true
        )

        // MARK: Vinted items
        func vintedItem(_ index: Int, title: String, brand: String, size: String, condition: String,
                        price: Double, total: Double, shipping: Double, country: String, seller: String,
                        photo: Int, ageSeconds: Double, id: Int) -> Item {
            var item = Item.empty()
            item.id = Item.key("vinted", String(id))
            item.platform = "vinted"
            item.itemId = String(id)
            item.searchId = vintedHunt.id
            item.title = title
            item.brand = brand
            item.size = size
            item.condition = condition
            item.price = price
            item.totalPrice = total
            item.currency = "PLN"
            item.photo = imagePaths[photo % imagePaths.count]
            item.photos = [item.photo]
            item.url = "https://www.vinted.pl/items/\(id)"
            item.sellerLogin = seller
            item.sellerId = "90000\(index)"
            item.sellerCountry = country
            item.summary = "\(title), marka: \(brand), stan: \(condition), rozmiar: \(size)"
            item.description = ""
            item.foundAt = now
            item.listedAt = nil
            item.shippingPrice = shipping
            item.shippingCurrency = "PLN"
            item.shippingChecked = now
            return item
        }

        let vintedItems: [Item] = [
            vintedItem(0, title: "Bluza z kapturem The North Face M", brand: "The North Face", size: "M", condition: "Bardzo dobry", price: 15, total: 20.89, shipping: 5.89, country: "PL", seller: "kasia_vintage", photo: 0, ageSeconds: 20, id: 11246001501),
            vintedItem(1, title: "Czapka zimowa The North Face czarna", brand: "The North Face", size: "Uniwersalny", condition: "Bardzo dobry", price: 59, total: 64.89, shipping: 5.89, country: "PL", seller: "michal_92", photo: 1, ageSeconds: 95, id: 11246001502),
            vintedItem(2, title: "Pulower japan style", brand: "Japan Style", size: "M", condition: "Bardzo dobry", price: 23.66, total: 29.66, shipping: 6.0, country: "LT", seller: "vilnius_closet", photo: 2, ageSeconds: 190, id: 11246001503),
            vintedItem(3, title: "Hollister półko", brand: "Hollister", size: "M", condition: "Bardzo dobry", price: 36.85, total: 42.60, shipping: 5.75, country: "PL", seller: "oliwia_shop", photo: 3, ageSeconds: 340, id: 11246001504),
            vintedItem(4, title: "Koszulka Nike vintage 90s", brand: "Nike", size: "L", condition: "Dobry", price: 39, total: 45.20, shipping: 6.20, country: "PL", seller: "retro_konrad", photo: 4, ageSeconds: 720, id: 11246001505),
            vintedItem(5, title: "Spodnie Dickies baggy W32", brand: "Dickies", size: "W32", condition: "Bardzo dobry", price: 65, total: 71.50, shipping: 6.50, country: "SE", seller: "stockholm_finds", photo: 5, ageSeconds: 1500, id: 11246001506),
            vintedItem(6, title: "Kurtka skórzana vintage", brand: "No name", size: "L", condition: "Dobry", price: 72, total: 78.50, shipping: 6.50, country: "PL", seller: "dawid_w", photo: 6, ageSeconds: 2400, id: 11246001507),
            vintedItem(7, title: "Sweter Calvin Klein szary", brand: "Calvin Klein", size: "S", condition: "Bardzo dobry", price: 42, total: 48.30, shipping: 6.30, country: "PL", seller: "ada_closet", photo: 7, ageSeconds: 4200, id: 11246001508),
        ]
        let vintedResult = store.ingest(hunt: vintedHunt, items: vintedItems, initial: false)
        for (index, item) in vintedItems.enumerated() {
            store.db.run("UPDATE items SET found_at=?, seller_country=?, shipping_price=?, shipping_currency='PLN', shipping_checked=? WHERE id=?",
                         [now - Double(index + 1) * 310, item.sellerCountry, item.shippingPrice, now, item.id])
        }
        // Dwa serca na start (zakładka Ulubione nie jest pusta).
        store.itemFlags(id: vintedItems[1].id, favourite: true)
        store.itemFlags(id: vintedItems[4].id, favourite: true)
        store.markHuntChecked(id: vintedHunt.id, status: "ok", found: vintedItems.count, inserted: vintedResult.inserted, initial: false)
        store.log("vinted", "Pierwsze sprawdzenie „Wszystko dobre”: \(vintedItems.count) rzeczy", "info")

        // MARK: OLX items
        if let jacketsHunt = jacketsHunt {
            func olxItem(_ index: Int, title: String, price: Double, location: String, seller: String, photo: Int, id: Int, description: String) -> Item {
                var item = Item.empty()
                item.id = Item.key("olx", String(id))
                item.platform = "olx"
                item.itemId = String(id)
                item.searchId = jacketsHunt.id
                item.title = title
                item.price = price
                item.totalPrice = price
                item.photo = imagePaths[photo % imagePaths.count]
                item.photos = [item.photo]
                item.url = "https://www.olx.pl/d/oferta/\(id).html"
                item.sellerLogin = seller
                item.sellerId = "70000\(index)"
                item.sellerCountry = "PL"
                item.location = location
                item.description = description
                item.summary = description
                item.foundAt = now
                return item
            }
            let olxItems = [
                olxItem(0, title: "Kurtka jeansowa vintage Lee L", price: 89, location: "Kraków, Małopolskie", seller: "anna_k", photo: 8, id: 999405301, description: "Kurtka jeansowa vintage Lee w rozmiarze L. Stan bardzo dobry, bez uszkodzeń. Możliwy odbiór osobisty w Krakowie."),
                olxItem(1, title: "Płaszcz wełniany vintage M", price: 115, location: "Warszawa, Mazowieckie", seller: "pawel_v", photo: 9, id: 999405302, description: "Klasyczny płaszcz wełniany w rozmiarze M, kolor granatowy. Noszony kilka razy, zadbany."),
            ]
            let olxResult = store.ingest(hunt: jacketsHunt, items: olxItems, initial: false)
            store.db.run("UPDATE items SET found_at=? WHERE id=?", [now - 540, olxItems[0].id])
            store.db.run("UPDATE items SET found_at=? WHERE id=?", [now - 1140, olxItems[1].id])
            store.markHuntChecked(id: jacketsHunt.id, status: "ok", found: olxItems.count, inserted: olxResult.inserted, initial: false)
            store.log("olx", "Pierwsze sprawdzenie „Kurtki vintage”: \(olxItems.count) ofert", "info")
        }

        // MARK: Finance
        let f1 = store.addManualPurchase(title: "Bluza Hollister", price: 35, shipping: 5, fee: 0, date: now - 88 * 86400)
        if let p1 = f1.purchases.first(where: { $0.title == "Bluza Hollister" }) {
            _ = store.addManualSale(title: "Bluza Hollister", price: 79, shipping: 6, fee: 12, date: now - 80 * 86400, purchaseId: p1.id)
        }
        let f2 = store.addManualPurchase(title: "Spodnie Dickies", price: 25, shipping: 5, fee: 0, date: now - 48 * 86400)
        if let p2 = f2.purchases.first(where: { $0.title == "Spodnie Dickies" }) {
            _ = store.addManualSale(title: "Spodnie Dickies baggy", price: 69, shipping: 6, fee: 11, date: now - 40 * 86400, purchaseId: p2.id)
        }
        _ = store.addManualSale(title: "Kurtka skórzana vintage", price: 120, shipping: 7, fee: 15, date: now - 5 * 86400, purchaseId: "")
        _ = store.addManualPurchase(title: "Koszulka Nike vintage", price: 20, shipping: 5, fee: 0, date: now - 15 * 86400)
        _ = store.addManualPurchase(title: "Czapka The North Face", price: 18, shipping: 5.89, fee: 0, date: now - 8 * 86400)

        // MARK: Posts (szkice)
        func makePost(index: Int, status: String, title: String, price: String, brand: String, size: String,
                      color: String, condition: String, category: String, defects: String, tagsRaw: String, createdAgo: Double) {
            let file = "demo-post-\(index).jpg"
            let url = store.postsDirectory.appendingPathComponent(file)
            if let data = DemoArt.makeImage(index: 11 + index, size: CGSize(width: 900, height: 900)).jpegData(compressionQuality: 0.9) {
                try? data.write(to: url, options: .atomic)
            }
            var post = Post(id: UUID().uuidString, created: now - createdAgo, status: status, file: file,
                            sourceName: "zdjęcie.jpg", title: title, price: price, brand: brand, size: size,
                            color: color, condition: condition, category: category, defects: defects,
                            tags: tagsRaw, description: "")
            post.tags = ContentEngine.normalizeTags(post.tags)
            let draft: [String: Any] = ["brand": brand, "color": color, "category": category, "size": size,
                                        "condition": condition, "tags": post.tags, "title": title]
            post.title = ContentEngine.fitTitle(title, draft: draft)
            post.description = ContentEngine.composePostDescription(post)
            store.savePost(post)
        }
        makePost(index: 0, status: "draft", title: "Szara Bluza z Kapturem Vintage Y2K Streetwear", price: "45",
                 brand: "Nike", size: "L", color: "szary", condition: "Bardzo dobry", category: "Bluzy",
                 defects: "brak", tagsRaw: "#vintage #bluza #hoodie #y2k #streetwear #oversize #szara #nike #90s #unisex", createdAgo: 3600)
        makePost(index: 1, status: "posted", title: "Czarna Czapka Zimowa The North Face", price: "35",
                 brand: "The North Face", size: "Uniwersalny", color: "czarny", condition: "Bardzo dobry", category: "Czapki",
                 defects: "brak", tagsRaw: "#vintage #czapka #beanie #tnf #thenorthface #zimowa #streetwear", createdAgo: 7200)

        // MARK: Logs
        let demoLogs: [(Double, String, String, String)] = [
            (now - 46, "app", "info", "Wieszak 1.0.0 (iPhone) — uruchomiono"),
            (now - 42, "vinted", "info", "Pierwsze sprawdzenie „Wszystko dobre”: 8 rzeczy"),
            (now - 41, "vinted", "info", "Pierwsze sprawdzenie „behringer”: 0 rzeczy"),
            (now - 40, "olx", "info", "Pierwsze sprawdzenie „Nike shirt under 5 PLN”: 0 ofert"),
            (now - 39, "olx", "info", "Pierwsze sprawdzenie „Kurtki vintage”: 2 ofert"),
            (now - 30, "app", "debug", "Wysyłka · Czapka zimowa The North Face czarna · 5.89 PLN · PL"),
            (now - 24, "vinted", "debug", "Sprawdzono „Wszystko dobre”: 96 ofert, 0 nowych · 412 ms"),
            (now - 18, "app", "warn", "Vinted prosi o wolniejsze sprawdzanie (429). Przełączam na „Oszczędnie”."),
            (now - 12, "olx", "error", "OLX odpowiedział 403 — ponawiam za chwilę."),
            (now - 9, "app", "info", "Szybkość: Szybko (Vinted 2 s, OLX 10 s)"),
            (now - 7, "vinted", "debug", "Nowa sesja Vinted"),
            (now - 5, "vinted", "info", "Polowanie „Wszystko dobre” wznowione"),
            (now - 3, "olx", "debug", "Sprawdzono „Kurtki vintage”: 2 ofert, 0 nowych · 318 ms"),
            (now - 1, "app", "info", "Dodano polowanie: Kurtki vintage (olx)"),
        ]
        for entry in demoLogs {
            store.db.run("INSERT INTO logs (at, source, level, message) VALUES (?, ?, ?, ?)", [entry.0, entry.1, entry.2, entry.3])
        }
    }
}
