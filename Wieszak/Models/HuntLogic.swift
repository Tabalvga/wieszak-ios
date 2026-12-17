import Foundation

// MARK: - Errors

struct WieszakError: LocalizedError, Equatable {
    let message: String
    let kind: String
    let status: Int?

    init(_ message: String, kind: String = "error", status: Int? = nil) {
        self.message = message
        self.kind = kind
        self.status = status
    }

    var errorDescription: String? { message }
}

// MARK: - Preview of a pasted link

struct HuntPreview {
    var platform: String
    var params: [String: Any]
    var chips: [String]
    var suggestedName: String
    var canonicalURL: String
    var duplicateName: String?
}

// MARK: - Vinted URL grammar

enum VintedParser {
    static let site = "https://www.vinted.pl"
    static let api = "https://api.vinted.pl/svc-catalogue/items"
    static let pricingAPI = "https://api.vinted.pl/pricing/public/api/v1/items"
    static let perPage = 96
    static let cacheCycle = 180
    static let sessionLifetime: Double = 45 * 60

    static let volatileKeys: Set<String> = [
        "time", "search_id", "page", "per_page", "disabled_personalization",
        "referrer", "utm_source", "utm_medium", "utm_campaign",
    ]
    static let aliases: [String: String] = [
        "catalog": "catalog_ids", "brand": "brand_ids", "status": "status_ids",
        "size": "size_ids", "color": "color_ids",
    ]
    static let scalarKeys: Set<String> = ["search_text", "price_from", "price_to", "currency", "order"]
    static let priceKeys: Set<String> = ["price_from", "price_to"]

    static func formatNumber(_ value: Double) -> String {
        if value == value.rounded() && abs(value) < 1e15 {
            return String(format: "%.0f", value)
        }
        var text = String(format: "%.6f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }

    static func decodeQueryPart(_ value: String) -> String {
        let plus = value.replacingOccurrences(of: "+", with: " ")
        return plus.removingPercentEncoding ?? plus
    }

    static func queryPairs(_ rawQuery: String) -> [(String, String)] {
        var pairs: [(String, String)] = []
        for part in rawQuery.split(separator: "&", omittingEmptySubsequences: true) {
            let pieces = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let key = decodeQueryPart(String(pieces[0]))
            let value = pieces.count > 1 ? decodeQueryPart(String(pieces[1])) : ""
            pairs.append((key, value))
        }
        return pairs
    }

    static func isIdsKey(_ key: String) -> Bool {
        guard key.hasSuffix("_ids"), key.count > 4 else { return false }
        guard let first = key.first, first.isASCII, first.isLowercase, first.isLetter else { return false }
        for ch in key {
            guard ch.isASCII, ch.isLetter || ch.isNumber || ch == "_" else { return false }
        }
        return true
    }

    static func ids(_ value: String) -> [String] {
        value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0.allSatisfy { $0.isNumber } }
    }

    static func parseSearchURL(_ raw: String) throws -> [String: String] {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            throw WieszakError("Wklej link do wyszukiwania Vinted.", kind: "invalid")
        }
        if !text.contains("://") { text = "https://" + text }
        guard var components = URLComponents(string: text), let host = components.host?.lowercased() else {
            throw WieszakError("To nie jest poprawny adres Vinted.", kind: "invalid")
        }
        if !host.contains("vinted.") {
            throw WieszakError("To nie jest adres Vinted.", kind: "invalid")
        }
        if !host.hasSuffix("vinted.pl") {
            components.scheme = "https"
            components.host = "www.vinted.pl"
            components.port = nil
            components.user = nil
            components.password = nil
        }
        let path = components.path
        let rawQuery = components.percentEncodedQuery ?? ""

        var collected: [String: [String]] = [:]
        func add(_ key: String, _ values: [String]) {
            var bucket = collected[key] ?? []
            for value in values where !value.isEmpty && !bucket.contains(value) {
                bucket.append(value)
            }
            collected[key] = bucket
        }

        if path.hasPrefix("/brand/") {
            let rest = String(path.dropFirst("/brand/".count))
            let digits = String(rest.prefix(while: { $0.isNumber }))
            if !digits.isEmpty { add("brand_ids", [digits]) }
        } else if path.hasPrefix("/catalog/") {
            let rest = String(path.dropFirst("/catalog/".count))
            let digits = String(rest.prefix(while: { $0.isNumber }))
            if !digits.isEmpty { add("catalog_ids", [digits]) }
        }

        for (rawKey, rawValue) in queryPairs(rawQuery) {
            var key = rawKey
            if key.hasSuffix("[]") { key = String(key.dropLast(2)) }
            if volatileKeys.contains(key) { continue }
            if scalarKeys.contains(key) {
                var value = rawValue
                if priceKeys.contains(key) {
                    let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
                        .replacingOccurrences(of: " ", with: "")
                        .replacingOccurrences(of: ",", with: ".")
                    guard let number = Double(cleaned), number >= 0 else { continue }
                    value = formatNumber(number)
                }
                if !value.isEmpty {
                    collected[key] = [value]
                }
            } else {
                var stored: String? = nil
                if let alias = aliases[key] {
                    stored = alias
                } else if isIdsKey(key) {
                    stored = key
                }
                if let stored = stored {
                    add(stored, ids(rawValue))
                }
            }
        }

        var params: [String: String] = [:]
        for (key, values) in collected where !values.isEmpty {
            params[key] = values.joined(separator: ",")
        }
        if params.isEmpty {
            throw WieszakError(
                "Ten link nie ma filtrów wyszukiwania. Ustaw filtry na Vinted i skopiuj adres.",
                kind: "invalid"
            )
        }
        params["order"] = "newest_first"
        return params
    }

    static func catalogueParams(_ params: [String: Any]) -> [String: String] {
        var translated: [String: String] = [:]
        var attributeIds: [String: [String]] = [:]
        for (key, rawValue) in params {
            if priceKeys.contains(key) {
                if let number = JSONValue.double(rawValue), number >= 0 {
                    translated[key] = formatNumber(number)
                }
            } else if scalarKeys.contains(key) {
                let value = JSONValue.string(rawValue)
                if !value.isEmpty { translated[key] = value }
            } else {
                let stored = aliases[key] ?? key
                guard stored.hasSuffix("_ids") else { continue }
                let valueString: String
                if let list = rawValue as? [String] {
                    valueString = list.joined(separator: ",")
                } else {
                    valueString = JSONValue.string(rawValue)
                }
                let list = ids(valueString)
                if list.isEmpty { continue }
                let name = String(stored.dropLast("_ids".count))
                var merged = attributeIds[name] ?? []
                for id in list where !merged.contains(id) { merged.append(id) }
                attributeIds[name] = merged
            }
        }
        for (name, list) in attributeIds {
            translated["attribute_ids[\(name)]"] = list.joined(separator: ",")
        }
        return translated
    }

    static func describeChips(_ params: [String: String]) -> [String] {
        let labels: [(String, String)] = [
            ("brand_ids", "marek"), ("catalog_ids", "kategorii"), ("size_ids", "rozmiarów"),
            ("status_ids", "stanów"), ("color_ids", "kolorów"),
        ]
        var chips: [String] = []
        for (key, singular) in labels {
            if let value = params[key], !value.isEmpty {
                chips.append("\(ids(value).count) \(singular)")
            }
        }
        if let priceTo = params["price_to"], let number = Double(priceTo) {
            chips.append("do \(formatNumber(number)) zł")
        }
        if let priceFrom = params["price_from"], let number = Double(priceFrom) {
            chips.append("od \(formatNumber(number)) zł")
        }
        let text = (params["search_text"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty && text != "*" {
            chips.insert("„\(text)”", at: 0)
        }
        return Array(chips.prefix(5))
    }

    static func canonicalURL(_ params: [String: String]) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~,")
        let pairs = params.keys.sorted().map { key -> String in
            let value = params[key] ?? ""
            let encodedKey = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let encodedValue = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(encodedKey)=\(encodedValue)"
        }
        return "https://www.vinted.pl/catalog?" + pairs.joined(separator: "&")
    }

    static func suggestName(chips: [String], params: [String: String]) -> String {
        let text = (params["search_text"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty && text != "*" {
            return "Vinted · \(text)"
        }
        if let brands = params["brand_ids"], !brands.isEmpty {
            let count = ids(brands).count
            var name = "Vinted · \(count) \(Fmt.plural(count, "marka", "marki", "marek"))"
            if let priceTo = params["price_to"], let number = Double(priceTo) {
                name += " do \(formatNumber(number)) zł"
            }
            return name
        }
        if chips.isEmpty { return "Polowanie Vinted" }
        return "Vinted · " + chips.prefix(2).joined(separator: " · ")
    }
}

// MARK: - OLX URL grammar

struct OlxParams: Equatable {
    var query: String = ""
    var minPrice: Double?
    var maxPrice: Double?
}

enum OlxParser {
    static let site = "https://www.olx.pl"
    static let api = "https://www.olx.pl/api/v1/offers/"

    static func parseSearchURL(_ raw: String) -> OlxParams {
        var result = OlxParams()
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return result }
        let full = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let components = URLComponents(string: full) else { return result }
        for part in components.path.split(separator: "/") {
            let piece = String(part)
            if piece.hasPrefix("q-") {
                let rawQuery = String(piece.dropFirst(2))
                let decoded = rawQuery.removingPercentEncoding ?? rawQuery
                result.query = decoded.replacingOccurrences(of: "-", with: " ")
                break
            }
        }
        let pairs = VintedParser.queryPairs(components.percentEncodedQuery ?? "")
        var values: [String: String] = [:]
        for (key, value) in pairs where values[key] == nil {
            values[key] = value
        }
        result.minPrice = JSONValue.double(values["search[filter_float_price:from]"])
        result.maxPrice = JSONValue.double(values["search[filter_float_price:to]"])
        return result
    }

    static func describeChips(_ params: OlxParams) -> [String] {
        var chips: [String] = []
        if !params.query.isEmpty { chips.append("„\(params.query)”") }
        if let maxPrice = params.maxPrice, maxPrice > 0 {
            chips.append("do \(VintedParser.formatNumber(maxPrice)) zł")
        }
        if let minPrice = params.minPrice, minPrice > 0 {
            chips.append("od \(VintedParser.formatNumber(minPrice)) zł")
        }
        return Array(chips.prefix(4))
    }

    static func suggestName(params: OlxParams) -> String {
        params.query.isEmpty ? "Polowanie OLX" : "OLX · \(params.query)"
    }
}

// MARK: - Platform detection and previews

enum HuntLogic {
    static func platformOf(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        let full = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let host = URLComponents(string: full)?.host?.lowercased() else { return nil }
        if host.contains("vinted.") { return "vinted" }
        if host.contains("olx.") { return "olx" }
        return nil
    }

    static func preview(url raw: String, requestedPlatform: String = "", existing: [SearchHunt] = []) throws -> HuntPreview {
        let url = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let platform = platformOf(url) else {
            throw WieszakError("To nie jest link Vinted ani OLX. Wklej adres wyszukiwania.")
        }
        let requested = requestedPlatform.lowercased()
        if !requested.isEmpty && requested != platform {
            let chosen = requested == "vinted" ? "Vinted" : "OLX"
            let other = platform == "olx" ? "OLX" : "Vinted"
            throw WieszakError("Wybrano \(chosen), ale link prowadzi do \(other).")
        }
        if platform == "vinted" {
            let params = try VintedParser.parseSearchURL(url)
            let chips = VintedParser.describeChips(params)
            let canonical = VintedParser.canonicalURL(params)
            let suggested = VintedParser.suggestName(chips: chips, params: params)
            let duplicate = existing.first(where: { $0.platform == "vinted" && $0.url == canonical })?.name
            return HuntPreview(platform: platform, params: params, chips: chips, suggestedName: suggested,
                               canonicalURL: canonical, duplicateName: duplicate)
        } else {
            let lower = url.lowercased()
            guard lower.contains("olx.pl") else {
                throw WieszakError("To nie jest adres OLX.", kind: "invalid")
            }
            let parsed = OlxParser.parseSearchURL(url)
            let chips = OlxParser.describeChips(parsed)
            let suggested = OlxParser.suggestName(params: parsed)
            var params: [String: Any] = ["query": parsed.query]
            if let minPrice = parsed.minPrice { params["min_price"] = minPrice }
            if let maxPrice = parsed.maxPrice { params["max_price"] = maxPrice }
            let duplicate = existing.first(where: { $0.platform == "olx" && $0.url == url })?.name
            return HuntPreview(platform: platform, params: params, chips: chips, suggestedName: suggested,
                               canonicalURL: url, duplicateName: duplicate)
        }
    }
}

// MARK: - Per-hunt app options

enum HuntConditions {
    static let all: [(key: String, label: String)] = [
        ("new_tags", "Nowy z metką"),
        ("new_no_tags", "Nowy bez metki"),
        ("very_good", "Bardzo dobry"),
        ("good", "Dobry"),
        ("satisfactory", "Zadowalający"),
    ]

    static func label(_ key: String) -> String {
        all.first(where: { $0.key == key })?.label ?? key
    }
}

enum CountryList {
    static let all: [(code: String, name: String)] = [
        ("PL", "Polska"), ("SE", "Szwecja"), ("LT", "Litwa"), ("SK", "Słowacja"),
        ("HU", "Węgry"), ("RO", "Rumunia"), ("CZ", "Czechy"), ("DK", "Dania"),
        ("HR", "Chorwacja"), ("FI", "Finlandia"), ("SI", "Słowenia"), ("LV", "Łotwa"),
        ("EE", "Estonia"),
    ]

    static let codes: [String] = all.map { $0.code }

    static let names: [String: String] = [
        "PL": "Polska", "SE": "Szwecja", "LT": "Litwa", "SK": "Słowacja",
        "HU": "Węgry", "RO": "Rumunia", "CZ": "Czechy", "DK": "Dania",
        "HR": "Chorwacja", "FI": "Finlandia", "SI": "Słowenia", "LV": "Łotwa",
        "EE": "Estonia", "DE": "Niemcy", "FR": "Francja", "IT": "Włochy",
        "ES": "Hiszpania", "NL": "Holandia", "BE": "Belgia", "AT": "Austria",
        "PT": "Portugalia", "LU": "Luksemburg", "IE": "Irlandia",
        "GB": "Wielka Brytania", "UK": "Wielka Brytania", "US": "USA", "CA": "Kanada",
    ]

    static func name(_ code: String) -> String {
        let key = code.uppercased()
        if key.isEmpty { return "" }
        return names[key] ?? key
    }

    static func nameOrEmpty(_ code: String) -> String {
        code.isEmpty ? "" : name(code)
    }
}

struct HuntOptions: Equatable {
    var intervalS: Int
    var maxPrice: String = ""
    var minPrice: String = ""
    var sizes: String = ""
    var required: String = ""
    var exclude: String = ""
    var conditions: Set<String> = []
    var countries: Set<String> = []

    static func from(params: [String: Any], intervalS: Int) -> HuntOptions {
        var options = HuntOptions(intervalS: intervalS)
        if let value = JSONValue.double(params["app_max_price"]) { options.maxPrice = VintedParser.formatNumber(value) }
        if let value = JSONValue.double(params["app_min_price"]) { options.minPrice = VintedParser.formatNumber(value) }
        options.sizes = textValue(params["app_sizes"])
        options.required = textValue(params["app_required"])
        options.exclude = textValue(params["app_exclude"])
        let allowedConditions = Set(HuntConditions.all.map { $0.key })
        options.conditions = Set(JSONValue.stringArray(params["app_conditions"]).filter { allowedConditions.contains($0) })
        let allowedCountries = Set(CountryList.codes)
        options.countries = Set(JSONValue.stringArray(params["app_countries"]).map { $0.uppercased() }.filter { allowedCountries.contains($0) })
        return options
    }

    static func textValue(_ any: Any?) -> String {
        if let list = any as? [String] { return list.joined(separator: ", ") }
        return JSONValue.string(any)
    }

    private static func cleanNumber(_ text: String) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty, let number = Double(cleaned), number >= 0 else { return nil }
        return (number * 100).rounded() / 100
    }

    /// Odpowiednik `_clean_search_options` w server.py (klucze bez prefiksu `app_`).
    func optionsDict() -> [String: Any] {
        var result: [String: Any] = [:]
        if let value = HuntOptions.cleanNumber(maxPrice) { result["max_price"] = value }
        if let value = HuntOptions.cleanNumber(minPrice) { result["min_price"] = value }
        let requiredTrimmed = required.trimmingCharacters(in: .whitespacesAndNewlines)
        if !requiredTrimmed.isEmpty { result["required"] = String(requiredTrimmed.prefix(300)) }
        let excludeTrimmed = exclude.trimmingCharacters(in: .whitespacesAndNewlines)
        if !excludeTrimmed.isEmpty { result["exclude"] = String(excludeTrimmed.prefix(300)) }
        let sizesTrimmed = sizes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !sizesTrimmed.isEmpty { result["sizes"] = String(sizesTrimmed.prefix(300)) }
        let orderedConditions = HuntConditions.all.map { $0.key }.filter { conditions.contains($0) }
        if !orderedConditions.isEmpty { result["conditions"] = orderedConditions }
        let orderedCountries = CountryList.codes.filter { countries.contains($0) }
        if !orderedCountries.isEmpty { result["countries"] = orderedCountries }
        return result
    }

    /// Odpowiednik `_apply_search_options`: zachowuje parametry linku, podmienia `app_*`.
    func applied(to params: [String: Any]) -> [String: Any] {
        var merged: [String: Any] = [:]
        for (key, value) in params where !key.hasPrefix("app_") {
            merged[key] = value
        }
        for (key, value) in optionsDict() {
            merged["app_\(key)"] = value
        }
        return merged
    }

    var clampedInterval: Int { max(2, min(intervalS, 3600)) }
}

enum HuntChips {
    static func prettyURL(_ raw: String) -> String {
        guard let components = URLComponents(string: raw) else { return raw }
        let host = (components.host ?? "").replacingOccurrences(of: "www.", with: "")
        let path = components.path == "/" ? "" : components.path
        let query = components.query.map { "?\($0)" } ?? ""
        return host + path + query
    }

    static func chips(for hunt: SearchHunt) -> [String] {
        let params = hunt.params
        var chips: [String] = []
        if hunt.intervalS > 0 { chips.append("co \(hunt.intervalS) s") }
        if let value = JSONValue.double(params["app_max_price"]), value > 0 {
            chips.append("max \(VintedParser.formatNumber(value)) zł")
        }
        if let value = JSONValue.double(params["app_min_price"]), value > 0 {
            chips.append("min \(VintedParser.formatNumber(value)) zł")
        }
        let countries = JSONValue.stringArray(params["app_countries"])
        if !countries.isEmpty {
            chips.append("\(countries.count) \(Fmt.plural(countries.count, "kraj", "kraje", "krajów"))")
        }
        let sizes = HuntOptions.textValue(params["app_sizes"]).trimmingCharacters(in: .whitespacesAndNewlines)
        if !sizes.isEmpty { chips.append("rozmiary: \(sizes)") }
        let conditions = JSONValue.stringArray(params["app_conditions"])
        if !conditions.isEmpty {
            chips.append("\(conditions.count) \(Fmt.plural(conditions.count, "stan", "stany", "stanów"))")
        }
        let required = HuntOptions.textValue(params["app_required"]).trimmingCharacters(in: .whitespacesAndNewlines)
        if !required.isEmpty { chips.append("„\(String(required.prefix(28)))”") }
        let exclude = HuntOptions.textValue(params["app_exclude"]).trimmingCharacters(in: .whitespacesAndNewlines)
        if !exclude.isEmpty { chips.append("bez: \(String(exclude.prefix(24)))") }

        if hunt.platform == "vinted" {
            let text = JSONValue.string(params["search_text"]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty && text != "*" { chips.append("„\(text)”") }
            if let brands = params["brand_ids"] {
                let count = VintedParser.ids(listText(brands)).count
                if count > 0 { chips.append("\(count) \(Fmt.plural(count, "marka", "marki", "marek"))") }
            }
            if let catalogs = params["catalog_ids"] {
                let count = VintedParser.ids(listText(catalogs)).count
                if count > 0 { chips.append("\(count) \(Fmt.plural(count, "kategoria", "kategorie", "kategorii"))") }
            }
            if let statuses = params["status_ids"] {
                let count = VintedParser.ids(listText(statuses)).count
                if count > 0 { chips.append("\(count) \(Fmt.plural(count, "stan", "stany", "stanów"))") }
            }
            if let priceTo = JSONValue.double(params["price_to"]), priceTo > 0 {
                chips.append("link: do \(VintedParser.formatNumber(priceTo)) zł")
            }
            if let priceFrom = JSONValue.double(params["price_from"]), priceFrom > 0 {
                chips.append("link: od \(VintedParser.formatNumber(priceFrom)) zł")
            }
            let currency = JSONValue.string(params["currency"])
            if !currency.isEmpty && currency != "PLN" { chips.append(currency) }
        } else {
            let query = JSONValue.string(params["query"]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !query.isEmpty { chips.append("„\(query)”") }
            let must = JSONValue.string(params["required_keyword"]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !must.isEmpty { chips.append("musi mieć „\(must)”") }
            if let maxPrice = JSONValue.double(params["max_price"]), maxPrice > 0 {
                chips.append("link: do \(VintedParser.formatNumber(maxPrice)) zł")
            }
            if let minPrice = JSONValue.double(params["min_price"]), minPrice > 0 {
                chips.append("link: od \(VintedParser.formatNumber(minPrice)) zł")
            }
            let excludes = JSONValue.stringArray(params["exclude_keywords"])
            if !excludes.isEmpty {
                chips.append("bez \(excludes.count) \(Fmt.plural(excludes.count, "słowo", "słowa", "słów"))")
            }
        }
        return Array(chips.prefix(9))
    }

    private static func listText(_ any: Any?) -> String {
        if let list = any as? [String] { return list.joined(separator: ",") }
        if let list = any as? [Any] { return list.map { JSONValue.string($0) }.joined(separator: ",") }
        return JSONValue.string(any)
    }
}
