import Foundation

// MARK: - Parsing catalogue items

extension VintedParser {
    static func moneyValue(_ any: Any?) -> (amount: Double, currency: String)? {
        guard let dict = any as? [String: Any] else { return nil }
        guard let amount = JSONValue.double(dict["amount"]) else { return nil }
        return (amount, JSONValue.string(dict["currency_code"]))
    }

    static func parseItem(_ payload: [String: Any]) -> Item? {
        guard let idNumber = JSONValue.int(payload["id"]) else { return nil }
        let itemId = String(idNumber)
        let cleanedTitle = JSONValue.cleanString(payload["title"])
        let title = cleanedTitle.isEmpty ? "Rzecz \(itemId)" : cleanedTitle
        let price = moneyValue(payload["price"])
        let total = moneyValue(payload["total_item_price"])

        let photo = payload["photo"] as? [String: Any] ?? [:]
        let fullPhoto = JSONValue.cleanString(photo["full_size_url"] ?? photo["url"])
        var photoUrl = fullPhoto
        if let thumbnails = photo["thumbnails"] as? [[String: Any]] {
            var thumbs: [String: String] = [:]
            for entry in thumbnails {
                let type = JSONValue.string(entry["type"])
                thumbs[type] = JSONValue.cleanString(entry["url"])
            }
            if let chosen = thumbs["thumb310x430"], !chosen.isEmpty {
                photoUrl = chosen
            } else if let chosen = thumbs["thumb428x624"], !chosen.isEmpty {
                photoUrl = chosen
            } else if let chosen = thumbs["thumb150x210"], !chosen.isEmpty {
                photoUrl = chosen
            }
        }

        let box = payload["item_box"] as? [String: Any] ?? [:]
        let label = JSONValue.cleanString(box["accessibility_label"])
        let firstLine = JSONValue.cleanString(box["first_line"])
        var brand = ""
        if let matched = firstRegexGroup("(?:brand|marka|marque|marca)\\s*:\\s*([^,]+),", in: label, group: 1) {
            brand = matched.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if !firstLine.isEmpty && firstLine.lowercased() != title.lowercased() {
            brand = firstLine
        }
        let secondLine = JSONValue.cleanString(box["second_line"])
        let parts = secondLine.split(separator: "·").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let condition = parts.last.map { ContentEngine.conditionPL($0) } ?? ""
        let size = parts.count >= 2 ? parts[0] : ""

        let user = payload["user"] as? [String: Any] ?? [:]
        let rawUrl = JSONValue.cleanString(payload["url"])
        let url: String
        if rawUrl.hasPrefix("/") {
            url = site + rawUrl
        } else if rawUrl.hasPrefix("http") {
            url = rawUrl
        } else {
            url = site + "/items/\(itemId)"
        }

        var listedAt: Double? = nil
        if let high = photo["high_resolution"] as? [String: Any], let timestamp = high["timestamp"] {
            listedAt = JSONValue.double(timestamp)
        }

        var sellerId = ""
        if let userId = user["id"], let number = JSONValue.int(userId) {
            sellerId = String(number)
        } else if let userId = user["id"] {
            sellerId = JSONValue.string(userId)
        } else if let payloadUserId = payload["user_id"] {
            sellerId = JSONValue.string(payloadUserId)
        }

        let photos = !fullPhoto.isEmpty ? [fullPhoto] : (photoUrl.isEmpty ? [] : [photoUrl])
        return Item(
            id: Item.key("vinted", itemId), platform: "vinted", itemId: itemId, searchId: "",
            title: title, brand: brand, size: size, condition: condition, price: price?.amount,
            totalPrice: total?.amount, currency: (price?.currency.isEmpty == false ? price!.currency : (total?.currency ?? "PLN")),
            photo: photoUrl, photos: photos, url: url, sellerLogin: JSONValue.cleanString(user["login"]),
            sellerId: sellerId, sellerCountry: "", location: "", description: "", summary: label,
            listedAt: listedAt, foundAt: 0, isNew: false, seen: false, hidden: false, favourite: false,
            shippingPrice: nil, shippingCurrency: "", shippingChecked: nil
        )
    }

    static func shippingFromPricing(_ data: [String: Any]) -> (Double, String)? {
        guard let services = data["services"] as? [String: Any],
              let shipping = services["shipping"] as? [String: Any] else { return nil }
        if let original = moneyValue(shipping["original_price"]) {
            return (original.amount, original.currency.isEmpty ? "PLN" : original.currency)
        }
        if let original = moneyValue(shipping["seller_original_price"]) {
            return (original.amount, original.currency.isEmpty ? "PLN" : original.currency)
        }
        let finalValue = moneyValue(shipping["final_price"]) ?? moneyValue(shipping["seller_final_price"])
        guard let final = finalValue else { return nil }
        let discount = moneyValue(shipping["discount"])
        if final.amount <= 0, let discount = discount, discount.amount > 0 {
            let currency = discount.currency.isEmpty ? (final.currency.isEmpty ? "PLN" : final.currency) : discount.currency
            return (discount.amount, currency)
        }
        return (final.amount, final.currency.isEmpty ? "PLN" : final.currency)
    }

    static func shippingFromHTML(_ html: String) -> (Double, String)? {
        let jsonPattern = #"\\?"shipping\\?"\s*:\s*\{\\?"type\\?":\\?"shipping\\?",\\?"originalPrice\\?"\s*:\s*\{\\?"amount\\?":\\?"([\d.]+)\\?",\\?"currencyCode\\?":\\?"([A-Z]{3})"#
        if let regex = try? NSRegularExpression(pattern: jsonPattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) {
            let range = NSRange(html.startIndex..., in: html)
            if let match = regex.firstMatch(in: html, options: [], range: range), match.numberOfRanges >= 3,
               let amountRange = Range(match.range(at: 1), in: html),
               let currencyRange = Range(match.range(at: 2), in: html),
               let amount = Double(html[amountRange]) {
                return (amount, String(html[currencyRange]).uppercased())
            }
        }
        let bannerPattern = #"data-testid="item-shipping-banner-price"[^>]*>\s*(?:from|od)?\s*((?:[\d\s.,\x{00A0}]|&nbsp;)+)\s*(PLN|EUR|zł|€)"#
        if let regex = try? NSRegularExpression(pattern: bannerPattern, options: [.caseInsensitive]) {
            let range = NSRange(html.startIndex..., in: html)
            if let match = regex.firstMatch(in: html, options: [], range: range), match.numberOfRanges >= 3,
               let amountRange = Range(match.range(at: 1), in: html),
               let currencyRange = Range(match.range(at: 2), in: html) {
                let raw = String(html[amountRange])
                    .replacingOccurrences(of: "&nbsp;", with: "")
                    .replacingOccurrences(of: "\u{00A0}", with: "")
                    .replacingOccurrences(of: " ", with: "")
                    .replacingOccurrences(of: ",", with: ".")
                if let amount = Double(raw) {
                    let upper = String(html[currencyRange]).uppercased()
                    return (amount, (upper == "PLN" || upper == "ZŁ") ? "PLN" : "EUR")
                }
            }
        }
        return nil
    }
}

// MARK: - HTTP client

actor VintedClient {
    private var session: URLSession!
    private var storage = HTTPCookieStorage()
    private var createdAt: Double = 0
    private var locale: String = "pl-PL"
    private var anonId: String = ""

    private let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1"

    init() {
        rebuildSession()
    }

    private func rebuildSession() {
        session?.finishTasksAndInvalidate()
        storage = HTTPCookieStorage()
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = storage
        config.httpShouldSetCookies = true
        config.httpCookieAcceptPolicy = .always
        config.timeoutIntervalForRequest = 35
        config.timeoutIntervalForResource = 45
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.urlCache = nil
        session = URLSession(configuration: config)
    }

    private func cookieValue(_ name: String) -> String? {
        storage.cookies?.first(where: { $0.name == name })?.value
    }

    private func perform(_ url: URL, headers: [String: String] = [:], timeout: TimeInterval = 35) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        request.httpMethod = "GET"
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw WieszakError("Brak odpowiedzi serwera Vinted.", kind: "network")
            }
            return (data, http)
        } catch let error as WieszakError {
            throw error
        } catch {
            throw WieszakError("Nie można połączyć się z Vinted: \(error.localizedDescription)", kind: "network")
        }
    }

    func bootstrap(force: Bool = false) async throws {
        if !force, createdAt > 0, Date().timeIntervalSince1970 - createdAt < VintedParser.sessionLifetime,
           cookieValue("access_token_web") != nil {
            return
        }
        rebuildSession()
        guard let url = URL(string: VintedParser.site + "/") else {
            throw WieszakError("Zły adres Vinted.", kind: "invalid")
        }
        let headers = [
            "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,*/*;q=0.8",
            "Accept-Language": "pl-PL,pl;q=0.9,en-US;q=0.8,en;q=0.7",
            "Sec-Fetch-Dest": "document",
            "Sec-Fetch-Mode": "navigate",
            "Sec-Fetch-Site": "none",
            "Sec-Fetch-User": "?1",
            "Upgrade-Insecure-Requests": "1",
        ]
        let (_, http) = try await perform(url, headers: headers)
        if http.statusCode == 403 {
            throw WieszakError("Vinted odmawia połączenia z tego adresu IP.", kind: "blocked", status: 403)
        }
        if http.statusCode >= 400 {
            throw WieszakError("Vinted odpowiedział \(http.statusCode) na stronie głównej.", kind: "network", status: http.statusCode)
        }
        guard cookieValue("access_token_web") != nil else {
            throw WieszakError("Vinted nie wydał sesji (brak access_token_web).", kind: "blocked")
        }
        locale = cookieValue("anonymous-iso-locale") ?? "pl-PL"
        anonId = cookieValue("anon_id") ?? ""
        createdAt = Date().timeIntervalSince1970
    }

    private func apiHeaders() -> [String: String] {
        var headers: [String: String] = [
            "Accept": "application/json, text/plain, */*",
            "Accept-Language": "pl-PL,pl;q=0.9,en-US;q=0.8,en;q=0.7",
            "Origin": VintedParser.site,
            "Referer": VintedParser.site + "/",
            "Locale": locale,
            "Platform": "web",
            "X-Next-App": "marketplace-web",
            "Sec-Fetch-Dest": "empty",
            "Sec-Fetch-Mode": "cors",
            "Sec-Fetch-Site": "same-site",
        ]
        if !anonId.isEmpty { headers["X-Anon-Id"] = anonId }
        return headers
    }

    func search(params storedParams: [String: Any]) async throws -> [Item] {
        try await bootstrap()
        var params = VintedParser.catalogueParams(storedParams)
        let now = Int(Date().timeIntervalSince1970)
        let text = (params["search_text"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let baseText = (text.isEmpty || text == "*") ? "*" : text
        params["search_text"] = baseText + String(repeating: " ", count: now % VintedParser.cacheCycle + 1)
        params["per_page"] = String(VintedParser.perPage)
        params["time"] = String(now - Int.random(in: 0...180))

        for attempt in 0..<2 {
            guard var components = URLComponents(string: VintedParser.api) else {
                throw WieszakError("Zły adres API Vinted.", kind: "error")
            }
            components.queryItems = params.keys.sorted().map { URLQueryItem(name: $0, value: params[$0]) }
            guard let url = components.url else {
                throw WieszakError("Nie udało się zbudować zapytania Vinted.", kind: "error")
            }
            let (data, http) = try await perform(url, headers: apiHeaders())
            if http.statusCode == 401 {
                if attempt == 0 { try await bootstrap(force: true); continue }
                throw WieszakError("Sesja Vinted została odrzucona.", kind: "session", status: 401)
            }
            if http.statusCode == 403 {
                if attempt == 0 { try await bootstrap(force: true); continue }
                throw WieszakError("Vinted blokuje zapytania z tego adresu.", kind: "blocked", status: 403)
            }
            if http.statusCode == 429 {
                throw WieszakError("Vinted prosi o wolniejsze sprawdzanie (429).", kind: "rate_limited", status: 429)
            }
            guard http.statusCode == 200 else {
                let snippet = String(data: data.prefix(160), encoding: .utf8) ?? ""
                throw WieszakError("Vinted odpowiedział \(http.statusCode): \(snippet)", kind: "error", status: http.statusCode)
            }
            guard let object = try? JSONSerialization.jsonObject(with: data),
                  let payload = object as? [String: Any] else {
                throw WieszakError("Vinted nie zwrócił JSON (możliwa blokada).", kind: "blocked")
            }
            if let rawItems = payload["items"] as? [[String: Any]] {
                var items: [Item] = []
                for raw in rawItems {
                    if let parsed = VintedParser.parseItem(raw) { items.append(parsed) }
                }
                return items
            }
            let code = payload["code"]
            let codeInt = JSONValue.int(code)
            let codeText = JSONValue.string(code)
            if (codeInt == 100 || codeText == "UNAUTHORIZED"), attempt == 0 {
                try await bootstrap(force: true)
                continue
            }
            let message = JSONValue.string(payload["message"]).isEmpty ? "brak pola items" : JSONValue.string(payload["message"])
            throw WieszakError("Vinted zmienił odpowiedź: \(message)", kind: "changed")
        }
        return []
    }

    /// Dokładny koszt wysyłki z usługi pricing (z fallbackiem na stronę rzeczy).
    func itemShipping(itemId: String) async throws -> (Double, String)? {
        guard !itemId.isEmpty, itemId.allSatisfy({ $0.isNumber }) else { return nil }
        try await bootstrap()
        guard let pricingURL = URL(string: "\(VintedParser.pricingAPI)/\(itemId)/services") else { return nil }
        let headers = [
            "Accept": "application/json, text/plain, */*",
            "Accept-Language": "pl-PL,pl;q=0.9,en-US;q=0.8,en;q=0.7",
            "Locale": locale,
            "Origin": VintedParser.site,
            "Referer": "\(VintedParser.site)/items/\(itemId)",
            "Platform": "web",
            "X-Next-App": "marketplace-web",
        ]
        let (data, http) = try await perform(pricingURL, headers: headers, timeout: 20)
        if http.statusCode == 429 {
            throw WieszakError("Vinted prosi o wolniejsze sprawdzanie wysyłki (429).", kind: "rate_limited", status: 429)
        }
        if http.statusCode == 200, let object = try? JSONSerialization.jsonObject(with: data),
           let json = object as? [String: Any], let parsed = VintedParser.shippingFromPricing(json) {
            return parsed
        }
        if http.statusCode != 200 && http.statusCode != 401 && http.statusCode != 403 && http.statusCode != 404 {
            return nil
        }
        guard let pageURL = URL(string: "\(VintedParser.site)/items/\(itemId)") else { return nil }
        let pageHeaders = [
            "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,*/*;q=0.8",
            "Accept-Language": "pl-PL,pl;q=0.9,en-US;q=0.8,en;q=0.7",
            "Sec-Fetch-Dest": "document",
            "Sec-Fetch-Mode": "navigate",
            "Sec-Fetch-Site": "same-origin",
        ]
        let (pageData, pageHTTP) = try await perform(pageURL, headers: pageHeaders)
        if pageHTTP.statusCode == 403 {
            throw WieszakError("Vinted blokuje odczyt stron rzeczy (403).", kind: "blocked", status: 403)
        }
        if pageHTTP.statusCode == 429 {
            throw WieszakError("Vinted prosi o wolniejsze sprawdzanie wysyłki (429).", kind: "rate_limited", status: 429)
        }
        guard pageHTTP.statusCode == 200, let html = String(data: pageData, encoding: .utf8) else { return nil }
        return VintedParser.shippingFromHTML(html)
    }

    func sellerCountry(sellerId: String) async -> String? {
        guard !sellerId.isEmpty, sellerId.allSatisfy({ $0.isNumber }) else { return nil }
        do { try await bootstrap() } catch { return nil }
        guard let url = URL(string: "\(VintedParser.site)/api/v2/users/\(sellerId)") else { return nil }
        let headers = [
            "Accept": "application/json, text/plain, */*",
            "Accept-Language": "pl-PL,pl;q=0.9,en-US;q=0.8,en;q=0.7",
            "X-Requested-With": "XMLHttpRequest",
            "Origin": VintedParser.site,
            "Referer": VintedParser.site + "/catalog",
            "Sec-Fetch-Dest": "empty",
            "Sec-Fetch-Mode": "cors",
            "Sec-Fetch-Site": "same-origin",
        ]
        guard let result = try? await perform(url, headers: headers, timeout: 20), result.1.statusCode == 200,
              let object = try? JSONSerialization.jsonObject(with: result.0),
              let json = object as? [String: Any],
              let user = json["user"] as? [String: Any] else { return nil }
        let iso = JSONValue.string(user["country_iso_code"])
        let code = (iso.isEmpty ? JSONValue.string(user["country_code"]) : iso).uppercased()
        return code.isEmpty ? nil : code
    }
}
