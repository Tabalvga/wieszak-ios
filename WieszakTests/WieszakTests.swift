import XCTest
@testable import Wieszak

final class VintedParserTests: XCTestCase {
    func testParseSearchURLReadsFiltersAndPlusEncoding() throws {
        let url = "https://www.vinted.pl/catalog?brand_ids=489117&brand_ids=15&currency=PLN&order=newest_first&price_to=100&search_text=behringer+umc22&time=123&page=2&status_ids[]=3&status_ids[]=2"
        let params = try VintedParser.parseSearchURL(url)
        XCTAssertEqual(params["brand_ids"], "489117,15")
        XCTAssertEqual(params["currency"], "PLN")
        XCTAssertEqual(params["price_to"], "100")
        XCTAssertEqual(params["search_text"], "behringer umc22")
        XCTAssertEqual(params["status_ids"], "3,2")
        XCTAssertEqual(params["order"], "newest_first")
        XCTAssertNil(params["time"])
        XCTAssertNil(params["page"])
    }

    func testParseSearchURLSupportsBrandPathAndOtherCountry() throws {
        let params = try VintedParser.parseSearchURL("https://www.vinted.de/brand/29507-nike?price_from=10,5&size_ids=207&color_ids=1,2")
        XCTAssertEqual(params["brand_ids"], "29507")
        XCTAssertEqual(params["price_from"], "10.5")
        XCTAssertEqual(params["size_ids"], "207")
        XCTAssertEqual(params["color_ids"], "1,2")
        XCTAssertEqual(params["order"], "newest_first")
    }

    func testParseSearchURLRejectsInvalidLinks() {
        XCTAssertThrowsError(try VintedParser.parseSearchURL("https://allegro.pl/oferta/123"))
        XCTAssertThrowsError(try VintedParser.parseSearchURL("https://www.vinted.pl/catalog?page=2&time=1"))
        XCTAssertThrowsError(try VintedParser.parseSearchURL(""))
    }

    func testCatalogueParamsTranslatesIdsToAttributeIds() {
        let translated = VintedParser.catalogueParams([
            "brand_ids": "10,20", "status_ids": "3,2,1,6", "price_to": "80",
            "search_text": "behringer umc22", "currency": "PLN", "order": "newest_first",
            "app_max_price": 80.0, "app_required": "bluza",
        ])
        XCTAssertEqual(translated["attribute_ids[brand]"], "10,20")
        XCTAssertEqual(translated["attribute_ids[status]"], "3,2,1,6")
        XCTAssertEqual(translated["price_to"], "80")
        XCTAssertEqual(translated["search_text"], "behringer umc22")
        XCTAssertNil(translated["app_max_price"])
        XCTAssertNil(translated["brand_ids"])
        XCTAssertNil(translated["attribute_ids[app_max_price]"])
    }

    func testDescribeAndSuggestName() throws {
        let preview = try HuntLogic.preview(url: "https://www.vinted.pl/catalog?brand_ids=1,2,3&price_to=80&status_ids=1,2&search_text=*")
        XCTAssertEqual(preview.platform, "vinted")
        XCTAssertEqual(preview.suggestedName, "Vinted · 3 marki do 80 zł")
        XCTAssertTrue(preview.chips.contains("3 marek"))
        XCTAssertTrue(preview.chips.contains("do 80 zł"))
        XCTAssertFalse(preview.chips.contains("„*”"))
        XCTAssertTrue(preview.canonicalURL.hasPrefix("https://www.vinted.pl/catalog?"))
    }

    func testParseItemExtractsFields() {
        let payload: [String: Any] = [
            "id": 11245929123,
            "title": "Camo Cargo Pants Y2K",
            "price": ["amount": "48.0", "currency_code": "PLN"],
            "total_item_price": ["amount": "53.30", "currency_code": "PLN"],
            "photo": [
                "full_size_url": "https://images.example/full.webp",
                "url": "https://images.example/url.webp",
                "thumbnails": [
                    ["type": "thumb150x210", "url": "https://images.example/small.webp"],
                    ["type": "thumb310x430", "url": "https://images.example/card.webp"],
                ],
            ],
            "item_box": [
                "accessibility_label": "Camo Cargo Pants Y2K, marka: SWAG, stan: Nowy bez metki, rozmiar: S, 48.00 zł",
                "first_line": "SWAG",
                "second_line": "S · Nowy bez metki",
            ],
            "user": ["id": 3207622911, "login": "jajania2k"],
            "url": "/items/11245929123-camo-cargo-pants",
        ]
        let item = VintedParser.parseItem(payload)
        XCTAssertNotNil(item)
        XCTAssertEqual(item?.id, "vinted:11245929123")
        XCTAssertEqual(item?.title, "Camo Cargo Pants Y2K")
        XCTAssertEqual(item?.brand, "SWAG")
        XCTAssertEqual(item?.size, "S")
        XCTAssertEqual(item?.condition, "Nowy bez metki")
        XCTAssertEqual(item?.price, 48.0)
        XCTAssertEqual(item?.totalPrice, 53.3)
        XCTAssertEqual(item?.photo, "https://images.example/card.webp")
        XCTAssertEqual(item?.photos, ["https://images.example/full.webp"])
        XCTAssertEqual(item?.url, "https://www.vinted.pl/items/11245929123-camo-cargo-pants")
        XCTAssertEqual(item?.sellerLogin, "jajania2k")
        XCTAssertEqual(item?.sellerId, "3207622911")
    }

    func testShippingFromPricingPrefersRegularPrice() {
        let data: [String: Any] = [
            "services": [
                "shipping": [
                    "final_price": ["amount": "0", "currency_code": "PLN"],
                    "original_price": ["amount": "5.89", "currency_code": "PLN"],
                    "discount": ["amount": "5.89", "currency_code": "PLN"],
                ],
            ],
        ]
        let parsed = VintedParser.shippingFromPricing(data)
        XCTAssertEqual(parsed?.0, 5.89)
        XCTAssertEqual(parsed?.1, "PLN")
    }

    func testShippingFromHTMLBanner() {
        let html = "<div data-testid=\"item-shipping-banner-price\" class=\"x\">od 5,89&nbsp;zł</div>"
        let parsed = VintedParser.shippingFromHTML(html)
        XCTAssertEqual(parsed?.0, 5.89)
        XCTAssertEqual(parsed?.1, "PLN")
        let htmlNBSP = "<span data-testid=\"item-shipping-banner-price\">od 7,50\u{00A0}zł</span>"
        XCTAssertEqual(VintedParser.shippingFromHTML(htmlNBSP)?.0, 7.5)
    }
}

final class OlxParserTests: XCTestCase {
    func testParseSearchURL() {
        let parsed = OlxParser.parseSearchURL("https://www.olx.pl/oferty/q-nike-shirt/?search%5Bfilter_float_price%3Afrom%5D=10&search%5Bfilter_float_price%3Ato%5D=50")
        XCTAssertEqual(parsed.query, "nike shirt")
        XCTAssertEqual(parsed.minPrice, 10)
        XCTAssertEqual(parsed.maxPrice, 50)
    }

    func testPreviewDetectsPlatformAndDuplicate() throws {
        let existing = SearchHunt(id: "olx-1", platform: "olx", name: "Nike shirt under 5 PLN", url: "https://www.olx.pl/oferty/q-nike-shirt/?search%5Bfilter_float_price%3Ato%5D=5", enabled: true, intervalS: 10, created: 0, params: [:], lastCheck: nil, lastStatus: "ok", lastError: "", hits: 0, currentHits: 0, initialDone: true, forceCheck: false)
        let url = "https://www.olx.pl/oferty/q-nike-shirt/?search%5Bfilter_float_price%3Ato%5D=5"
        let preview = try HuntLogic.preview(url: url, existing: [existing])
        XCTAssertEqual(preview.platform, "olx")
        XCTAssertEqual(preview.duplicateName, "Nike shirt under 5 PLN")
        XCTAssertEqual(preview.suggestedName, "OLX · nike shirt")
        XCTAssertEqual(preview.chips, ["„nike shirt”", "do 5 zł"])
        XCTAssertThrowsError(try HuntLogic.preview(url: "https://allegro.pl/123"))
    }

    func testPreviewRejectsPlatformMismatch() {
        XCTAssertThrowsError(try HuntLogic.preview(url: "https://www.olx.pl/oferty/q-test/", requestedPlatform: "vinted"))
    }
}

final class FilterEngineTests: XCTestCase {
    private func makeItem(id: String, title: String, price: Double, total: Double? = nil, brand: String = "", size: String = "", condition: String = "", country: String = "", platform: String = "vinted", description: String = "") -> Item {
        var item = Item.empty()
        item.id = "\(platform):\(id)"
        item.platform = platform
        item.itemId = id
        item.title = title
        item.brand = brand
        item.size = size
        item.condition = condition
        item.price = price
        item.totalPrice = total ?? price
        item.currency = "PLN"
        item.sellerCountry = country
        item.description = description
        return item
    }

    func testRequiredExcludedAndPriceUseBuyerTotal() {
        let items = [
            makeItem(id: "1", title: "Bluza Hollister", price: 70, total: 76, brand: "Hollister"),
            makeItem(id: "2", title: "Koszulka Nike", price: 30, total: 36, description: "uszkodzona"),
            makeItem(id: "3", title: "Bluza z kapturem", price: 85, total: 92),
        ]
        let params: [String: Any] = ["app_max_price": 80.0, "app_required": "bluza", "app_exclude": "uszkodzona"]
        let kept = FilterEngine.filter(params: params, items: items, initial: false, globalCountryEnabled: false, globalCountries: [])
        XCTAssertEqual(kept.map { $0.itemId }, ["1"])
    }

    func testSizesUseWordBoundaries() {
        let items = [
            makeItem(id: "1", title: "A", price: 20, size: "M"),
            makeItem(id: "2", title: "B", price: 20, size: "XL"),
            makeItem(id: "3", title: "C", price: 20, size: "M/L"),
            makeItem(id: "4", title: "D", price: 20, size: ""),
        ]
        let kept = FilterEngine.filter(params: ["app_sizes": "M, L"], items: items, initial: false, globalCountryEnabled: false, globalCountries: [])
        XCTAssertEqual(kept.map { $0.itemId }, ["1", "3", "4"])
    }

    func testConditionsAndCountriesSkippedOnInitial() {
        let items = [
            makeItem(id: "1", title: "A", price: 20, condition: "Bardzo dobry", country: "PL"),
            makeItem(id: "2", title: "B", price: 20, condition: "Dobry", country: "LT"),
            makeItem(id: "3", title: "C", price: 20, condition: "", country: "SE"),
        ]
        let params: [String: Any] = ["app_conditions": ["very_good"], "app_countries": ["PL"]]
        // Filtr stanu działa tylko na oferty, które mają podany stan (pusty stan przechodzi).
        // Filtr krajów nie działa przy pierwszym pobraniu (initial = true).
        let initial = FilterEngine.filter(params: params, items: items, initial: true, globalCountryEnabled: false, globalCountries: [])
        XCTAssertEqual(initial.map { $0.itemId }, ["1", "3"])
        let later = FilterEngine.filter(params: params, items: items, initial: false, globalCountryEnabled: false, globalCountries: [])
        XCTAssertEqual(later.map { $0.itemId }, ["1"])
    }

    func testGlobalCountryFilterAndLookup() {
        let items = [
            makeItem(id: "1", title: "A", price: 20, country: ""),
            makeItem(id: "2", title: "B", price: 20, country: "LT"),
        ]
        let kept = FilterEngine.filter(params: [:], items: items, initial: false, globalCountryEnabled: true, globalCountries: ["PL"], countryLookup: { _ in "PL" })
        XCTAssertEqual(kept.map { $0.itemId }, ["1"])
        XCTAssertEqual(kept.first?.sellerCountry, "PL")
    }
}

final class ContentEngineTests: XCTestCase {
    func testNormalizeTagsFillsToTargetAndRemovesDuplicatesAndBlacklist() {
        let normalized = ContentEngine.normalizeTags("#vintage #VINTAGE #dron #bluza")
        let tags = normalized.split(separator: " ")
        XCTAssertEqual(tags.count, 55)
        XCTAssertEqual(tags.first, "#vintage")
        XCTAssertFalse(normalized.lowercased().contains("#dron"))
        XCTAssertEqual(Set(tags).count, tags.count)
    }

    func testFitTitleKeepsLimitAndExtendsShortTitles() {
        let long = String(repeating: "Bluza vintage streetwear ", count: 8)
        let fitted = ContentEngine.fitTitle(long, draft: [:])
        XCTAssertLessThanOrEqual(fitted.count, 100)
        XCTAssertFalse(fitted.hasSuffix(" "))

        let short = ContentEngine.fitTitle("Bluza Hollister", draft: ["brand": "Hollister", "color": "szary", "size": "M", "tags": "#vintage #y2k #streetwear"])
        XCTAssertLessThanOrEqual(short.count, 100)
        XCTAssertGreaterThan(short.count, 40)
        XCTAssertTrue(short.hasPrefix("Bluza Hollister"))
    }

    func testComposePostDescription() {
        let text = ContentEngine.composePostDescription(size: "M", defects: "", tags: "#vintage #retro")
        XCTAssertEqual(text, "[-] Rozmiar M\n[-] Wady: brak\n[-] W razie pytań np wymiary proszę pisać i zapraszam do zakupu.\nTagi: #vintage #retro")
        let empty = ContentEngine.composePostDescription(size: "", defects: "brak", tags: "")
        XCTAssertTrue(empty.hasPrefix("[-] Rozmiar —"))
        XCTAssertTrue(empty.contains(ContentEngine.defaultTags))
    }

    func testHeuristicPostAndApplyAnalysis() {
        var post = ContentEngine.heuristicPost(filename: "bluza_nike_12345.jpg")
        XCTAssertTrue(post.title.hasPrefix("Bluza Nike"))
        XCTAssertLessThanOrEqual(post.title.count, 100)
        XCTAssertEqual(post.condition, "Bardzo dobry")
        XCTAssertTrue(post.description.contains("[-] Rozmiar —"))

        let result: [String: Any] = [
            "title": "Szara Bluza z Kapturem Vintage Y2K Streetwear Oversize Unisex",
            "price": "45,50 zł",
            "brand": "Nike",
            "size": "L",
            "color": "szary",
            "condition": "Bardzo dobry",
            "defects": "brak",
            "tags": ["#vintage", "#hoodie", "#y2k"],
        ]
        ContentEngine.applyAnalysis(result, to: &post)
        XCTAssertEqual(post.price, "45.50")
        XCTAssertEqual(post.brand, "Nike")
        XCTAssertEqual(post.size, "L")
        XCTAssertLessThanOrEqual(post.title.count, 100)
        XCTAssertTrue(post.tags.hasPrefix("#vintage #hoodie #y2k"))
        XCTAssertTrue(post.description.contains("[-] Rozmiar L"))
    }
}

final class StoreTests: XCTestCase {
    private var directory: URL!
    private var store: WieszakStore!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("WieszakTests-\(UUID().uuidString)", isDirectory: true)
        store = try WieszakStore(directory: directory)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func item(_ id: String, title: String = "Rzecz", price: Double = 20, found: Double? = nil) -> Item {
        var value = Item.empty()
        value.id = Item.key("vinted", id)
        value.platform = "vinted"
        value.itemId = id
        value.title = title
        value.price = price
        value.totalPrice = price + 5
        value.currency = "PLN"
        value.foundAt = found ?? 0
        return value
    }

    func testSettingsRoundTrip() {
        XCTAssertEqual(store.stringSetting("speed", "x"), "fast")
        store.setSetting("speed", "eco")
        store.setSetting("retention_days", 14)
        store.setSetting("country_filter", true)
        store.setSetting("countries", "PL,LT")
        XCTAssertEqual(store.stringSetting("speed"), "eco")
        XCTAssertEqual(store.intSetting("retention_days", 30), 14)
        XCTAssertTrue(store.boolSetting("country_filter", false))
        XCTAssertEqual(store.stringSetting("countries"), "PL,LT")
    }

    func testHuntCrudAndDeleteReassignsItems() {
        let first = store.addHunt(platform: "vinted", name: "Pierwsze", url: "https://www.vinted.pl/catalog?brand_ids=1", params: ["brand_ids": "1"], intervalS: 2)
        XCTAssertNotNil(first)
        let second = store.addHunt(platform: "vinted", name: "Drugie", url: "https://www.vinted.pl/catalog?brand_ids=2", params: ["brand_ids": "2"], intervalS: 5)
        XCTAssertNotNil(second)
        XCTAssertEqual(store.hunts(platform: "vinted").count, 2)

        store.markHuntChecked(id: first!.id, status: "ok", found: 2, inserted: 2, initial: true)
        _ = store.ingest(hunt: store.hunt(id: first!.id)!, items: [item("1"), item("2")], initial: true)
        XCTAssertEqual(store.hunt(id: first!.id)?.currentHits, 2)
        XCTAssertTrue(store.hunt(id: first!.id)?.initialDone ?? false)

        store.updateHunt(id: first!.id, name: "Zmienione", enabled: false, intervalS: 30, params: ["brand_ids": "1", "app_max_price": 50.0])
        XCTAssertEqual(store.hunt(id: first!.id)?.name, "Zmienione")
        XCTAssertEqual(store.hunt(id: first!.id)?.enabled, false)
        XCTAssertEqual(store.hunt(id: first!.id)?.intervalS, 30)

        store.deleteHunt(id: first!.id)
        XCTAssertNil(store.hunt(id: first!.id))
        XCTAssertEqual(store.hunt(id: second!.id)?.currentHits, 2)
    }

    func testIngestInitialAndSubsequentItems() {
        let hunt = store.addHunt(platform: "vinted", name: "Test", url: "u", params: [:], intervalS: 2)!
        let first = store.ingest(hunt: hunt, items: [item("1", title: "Stara"), item("2")], initial: true)
        XCTAssertEqual(first.inserted, 2)
        XCTAssertEqual(store.item(id: "vinted:1")?.isNew, false)

        let second = store.ingest(hunt: hunt, items: [item("2", title: "Zaktualizowana", price: 25), item("3")], initial: false)
        XCTAssertEqual(second.inserted, 1)
        XCTAssertEqual(store.item(id: "vinted:3")?.isNew, true)
        XCTAssertEqual(store.item(id: "vinted:2")?.title, "Zaktualizowana")
        XCTAssertEqual(store.item(id: "vinted:2")?.price, 25)
        XCTAssertEqual(store.counts().all, 3)
        XCTAssertEqual(store.counts().unread, 1)
    }

    func testWindowTrimsTo400ButKeepsFavourites() {
        let hunt = store.addHunt(platform: "vinted", name: "Test", url: "u", params: [:], intervalS: 2)!
        var items: [Item] = []
        for index in 0..<405 {
            items.append(item("id\(index)", title: "Rzecz \(index)"))
        }
        _ = store.ingest(hunt: hunt, items: items, initial: true)
        // Po pierwszym wstawieniu zostaje 400 najnowszych rzeczy.
        XCTAssertEqual(store.counts().all, 400)
        XCTAssertNil(store.item(id: "vinted:id0"))

        // Nadaj pozostałym rzeczom unikalne czasy znalezienia, żeby kolejność starzenia była deterministyczna.
        let remaining = store.db.query("SELECT id FROM items").map { $0.str("id") }.sorted()
        XCTAssertEqual(remaining.count, 400)
        for (index, key) in remaining.enumerated() {
            store.db.run("UPDATE items SET found_at=? WHERE id=?", [1000.0 + Double(index), key])
        }
        let oldest = remaining[0]
        let secondOldest = remaining[1]

        // Ulubione nigdy nie są usuwane przy przewijaniu okna; okno 400 dotyczy rzeczy bez serca.
        store.itemFlags(id: oldest, favourite: true)
        _ = store.ingest(hunt: hunt, items: [item("new1"), item("new2")], initial: false)
        XCTAssertEqual(store.counts().favourites, 1)
        XCTAssertEqual(store.counts().all, 401)
        XCTAssertNotNil(store.item(id: oldest))
        XCTAssertNil(store.item(id: secondOldest))
        XCTAssertNotNil(store.item(id: "vinted:new1"))
    }

    func testFeedFiltersSortingAndCounts() {
        let hunt = store.addHunt(platform: "vinted", name: "Test", url: "u", params: [:], intervalS: 2)!
        _ = store.ingest(hunt: hunt, items: [item("1", title: "Bluza Nike", price: 50), item("2", title: "Spodnie", price: 20), item("3", title: "Bluza Hollister", price: 80)], initial: false)
        XCTAssertEqual(store.feed(query: "bluza").items.count, 2)
        XCTAssertEqual(store.feed(sort: "price_asc").items.map { $0.itemId }, ["2", "1", "3"])
        XCTAssertEqual(store.feed(sort: "price_desc").items.map { $0.itemId }, ["3", "1", "2"])
        XCTAssertEqual(store.feed(onlyNew: true).total, 3)
        store.itemFlags(id: "vinted:1", favourite: true)
        store.itemFlags(id: "vinted:1", seen: true)
        XCTAssertEqual(store.feed(onlyNew: true).total, 2)
        XCTAssertEqual(store.feed(favourites: true).items.map { $0.itemId }, ["1"])
        XCTAssertEqual(store.counts().unread, 2)
        XCTAssertEqual(store.feed(onlyNew: true, limit: 1).items.count, 1)
        XCTAssertEqual(store.feed(onlyNew: true, limit: 1).total, 2)
        XCTAssertEqual(store.markAllSeen(), 2)
        XCTAssertEqual(store.counts().unread, 0)
        XCTAssertEqual(store.feed(platform: "olx").total, 0)
    }

    func testEnrichmentAndCountriesCache() {
        let hunt = store.addHunt(platform: "vinted", name: "Test", url: "u", params: [:], intervalS: 2)!
        _ = store.ingest(hunt: hunt, items: [item("1")], initial: false)
        XCTAssertEqual(store.pendingEnrichment(limit: 5).count, 1)
        store.saveSellerCountry(sellerId: "900", country: "PL")
        store.setItemEnrichment(id: "vinted:1", shippingPrice: 5.89, shippingCurrency: "PLN", sellerCountry: "PL")
        XCTAssertTrue(store.pendingEnrichment(limit: 5).isEmpty)
        let stored = store.item(id: "vinted:1")
        XCTAssertEqual(stored?.shippingPrice, 5.89)
        XCTAssertEqual(stored?.sellerCountry, "PL")
        XCTAssertNotNil(stored?.shippingChecked)

        store.saveCountryShipping(country: "PL", price: 5.89, currency: "PLN")
        XCTAssertEqual(store.countryShipping(country: "PL")?.0, 5.89)
        store.saveCountryShipping(country: "PL", price: 9.0, currency: "PLN")
        XCTAssertEqual(store.countryShipping(country: "PL")?.0, 5.89)
    }

    func testPostsCrud() {
        var post = ContentEngine.heuristicPost(filename: "bluza.jpg")
        post.file = "photo.jpg"
        store.savePost(post)
        XCTAssertEqual(store.posts().count, 1)
        post.title = "Nowy tytuł"
        post.status = "posted"
        store.savePost(post)
        XCTAssertEqual(store.post(id: post.id)?.title, "Nowy tytuł")
        XCTAssertEqual(store.post(id: post.id)?.status, "posted")
        let removed = store.deletePost(id: post.id)
        XCTAssertEqual(removed?.id, post.id)
        XCTAssertTrue(store.posts().isEmpty)
    }

    func testFinanceDealsBundleAndSuggestions() {
        let now = Date().timeIntervalSince1970
        var data = store.addManualPurchase(title: "Bluza Hollister", price: 35, shipping: 5, fee: 0, date: now - 100)
        let purchase = data.purchases.first { $0.title == "Bluza Hollister" }!
        XCTAssertEqual(purchase.cost, 40)

        data = store.addManualSale(title: "Bluza Hollister", price: 79, shipping: 6, fee: 12, date: now - 50, purchaseId: purchase.id)
        XCTAssertEqual(data.summary.spent, 40)
        XCTAssertEqual(data.summary.revenue, 61)
        XCTAssertEqual(data.summary.profit, 21)
        XCTAssertEqual(data.summary.roi, 52.5)
        XCTAssertEqual(data.deals.first?.status, "sold")
        XCTAssertEqual(data.deals.first?.profit, 21)

        data = store.addManualSale(title: "Kurtka vintage", price: 120, shipping: 7, fee: 15, date: now - 10, purchaseId: "")
        XCTAssertEqual(data.summary.unmatched, 1)
        let unmatched = data.deals.first { $0.status == "unmatched" }!
        XCTAssertEqual(unmatched.revenue, 98)

        // Podpowiedź po nazwie dla sprzedaży bez zakupu.
        let other = store.addManualPurchase(title: "Kurtka vintage skórzana", price: 50, shipping: 5, fee: 0, date: now - 20)
        let otherPurchase = other.purchases.first { $0.title == "Kurtka vintage skórzana" }!
        let suggestions = store.financeSuggestions(saleId: unmatched.sale!.id)
        XCTAssertTrue(suggestions.contains { $0.purchase.id == otherPurchase.id })
        store.financeLink(purchaseId: otherPurchase.id, saleId: unmatched.sale!.id)
        XCTAssertEqual(store.financeDeals().summary.unmatched, 0)

        store.financeUnlink(saleId: unmatched.sale!.id)
        XCTAssertEqual(store.financeDeals().summary.unmatched, 1)

        // Zestaw: wysyłka i opłata dzielone proporcjonalnie.
        data = try! store.addBundle(kind: "purchase", items: [(title: "A", price: 30), (title: "B", price: 10)], shipping: 8, fee: 4, date: now)
        let bundleRows = data.purchases.filter { $0.bundleId.hasPrefix("manual-bundle-") }
        XCTAssertEqual(bundleRows.count, 2)
        let rowA = bundleRows.first { $0.title == "A" }!
        let rowB = bundleRows.first { $0.title == "B" }!
        XCTAssertEqual(rowA.shipping, 6)
        XCTAssertEqual(rowB.shipping, 2)
        XCTAssertEqual(rowA.fee, 3)
        XCTAssertEqual(rowB.fee, 1)
        XCTAssertEqual(rowA.cost, 39)
        XCTAssertEqual(rowB.cost, 13)
        XCTAssertThrowsError(try store.addBundle(kind: "purchase", items: [(title: "A", price: 10)], shipping: 0, fee: 0, date: now))

        let csv = store.exportFeedCSV()
        XCTAssertTrue(csv.hasPrefix("Platforma;Tytuł;"))
    }

    func testLogsAndPrune() {
        store.log("vinted", "Pierwsze sprawdzenie", "info")
        store.log("olx", "Błąd sieci", "error")
        store.log("app", "   ", "info")
        XCTAssertEqual(store.logs().count, 2)
        XCTAssertEqual(store.logs(source: "olx").count, 1)
        XCTAssertEqual(store.logs(source: "olx").first?.level, "error")
        store.clearLogs()
        XCTAssertTrue(store.logs().isEmpty)

        let hunt = store.addHunt(platform: "vinted", name: "Test", url: "u", params: [:], intervalS: 2)!
        _ = store.ingest(hunt: hunt, items: [item("old")], initial: false)
        store.db.run("UPDATE items SET found_at=? WHERE id='vinted:old'", [Date().timeIntervalSince1970 - 40 * 86400])
        store.setSetting("retention_days", 30)
        store.prune()
        XCTAssertNil(store.item(id: "vinted:old"))
    }
}

@MainActor
final class AppModelTests: XCTestCase {
    private func tempDir() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("WieszakModelTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.removeItem(at: url)
        return url
    }

    func testDemoSeedPopulatesEverything() {
        let model = AppModel(demo: true, directory: tempDir())
        XCTAssertEqual(model.hunts.count, 4)
        XCTAssertEqual(model.feedItems.count, 10)
        XCTAssertEqual(model.favouriteItems.count, 2)
        XCTAssertEqual(model.posts.count, 2)
        XCTAssertEqual(model.finance.summary.profit, 43)
        XCTAssertEqual(model.finance.summary.revenue, 211)
        XCTAssertEqual(model.finance.summary.spent, 118.89)
        XCTAssertEqual(model.counts.all, 10)
        XCTAssertFalse(model.logs.isEmpty)
        XCTAssertFalse(model.hasAIKey())
    }

    func testAddHuntWithOptionsAndDuplicate() {
        let model = AppModel(directory: tempDir())
        let url = "https://www.vinted.pl/catalog?brand_ids=1,2,3&price_to=80&status_ids=1,2"
        var options = HuntOptions(intervalS: 12)
        options.maxPrice = "70"
        options.required = "bluza"
        options.conditions = ["very_good"]
        options.countries = ["PL"]
        let hunt = model.addHunt(url: url, platform: "vinted", name: "", options: options)
        XCTAssertNotNil(hunt)
        XCTAssertEqual(hunt?.name, "Vinted · 3 marki do 80 zł")
        XCTAssertEqual(hunt?.intervalS, 12)
        XCTAssertEqual(hunt?.params["app_max_price"] as? Double, 70)
        XCTAssertEqual(hunt?.params["app_required"] as? String, "bluza")
        XCTAssertEqual(hunt?.params["app_conditions"] as? [String], ["very_good"])
        XCTAssertEqual(hunt?.params["app_countries"] as? [String], ["PL"])
        XCTAssertNil(hunt?.params["app_exclude"])

        // Duplikat (ten sam kanoniczny link) jest odrzucany.
        XCTAssertNil(model.addHunt(url: url, platform: "vinted", name: "Kopia", options: options))
        XCTAssertEqual(model.store.hunts().count, 1)

        let id = hunt!.id
        var changed = HuntOptions.from(params: hunt!.params, intervalS: hunt!.intervalS)
        XCTAssertEqual(changed.intervalS, 12)
        XCTAssertEqual(changed.maxPrice, "70")
        XCTAssertEqual(changed.required, "bluza")
        XCTAssertEqual(changed.conditions, ["very_good"])
        XCTAssertEqual(changed.countries, ["PL"])
        changed.required = ""
        changed.maxPrice = ""
        model.updateHunt(id: id, name: "Nowa nazwa", enabled: false, options: changed)
        let updated = model.store.hunt(id: id)
        XCTAssertEqual(updated?.name, "Nowa nazwa")
        XCTAssertEqual(updated?.enabled, false)
        XCTAssertNil(updated?.params["app_max_price"])
        XCTAssertNil(updated?.params["app_required"])

        model.setSpeed("eco")
        XCTAssertEqual(model.store.speedMode().key, "eco")
        XCTAssertEqual(model.store.hunt(id: id)?.intervalS, 10)
        model.deleteHunt(updated!)
        XCTAssertTrue(model.store.hunts().isEmpty)
    }

    func testFavouritesSeenAndHide() {
        let model = AppModel(demo: true, directory: tempDir())
        let first = model.feedItems.first { !$0.favourite }!
        let favouritesBefore = model.favouriteItems.count
        model.toggleFavourite(first)
        XCTAssertEqual(model.favouriteItems.count, favouritesBefore + 1)
        model.markSeen(first)
        XCTAssertEqual(model.store.item(id: first.id)?.seen, true)
        model.hideItem(first)
        XCTAssertNil(model.feedItems.first { $0.id == first.id })
        model.markAllSeen()
        XCTAssertEqual(model.counts.unread, 0)
    }

    func testFinanceActionsThroughModel() {
        let model = AppModel(directory: tempDir())
        model.financeAddPurchase(title: "Test", price: 10, shipping: 2, fee: 0, date: nil)
        XCTAssertEqual(model.finance.summary.spent, 12)
        let purchase = model.finance.purchases.first!
        model.financeAddSale(title: "Test", price: 30, shipping: 3, fee: 4, date: nil, purchaseId: purchase.id)
        XCTAssertEqual(model.finance.summary.profit, 11)
        let sale = model.finance.sales.first!
        model.financeUnlink(saleId: sale.id)
        XCTAssertEqual(model.finance.summary.unmatched, 1)
        model.financeDelete(kind: "sale", id: sale.id)
        XCTAssertTrue(model.finance.sales.isEmpty)
        XCTAssertTrue(model.financeAddBundle(kind: "purchase", items: [(title: "X", price: 10), (title: "Y", price: 20)], shipping: 3, fee: 0, date: nil))
        XCTAssertEqual(model.finance.purchases.filter { $0.bundleId.hasPrefix("manual-bundle-") }.count, 2)
    }
}
