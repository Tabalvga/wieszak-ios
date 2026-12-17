import Foundation

enum FilterEngine {
    static func splitWords(_ value: Any?) -> [String] {
        var text = ""
        if let list = value as? [String] {
            text = list.joined(separator: ",")
        } else if let list = value as? [Any] {
            text = list.map { JSONValue.string($0) }.joined(separator: ",")
        } else {
            text = JSONValue.string(value)
        }
        text = text.replacingOccurrences(of: ";", with: ",")
        return text.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
    }

    static func effectiveCountries(params: [String: Any], globalEnabled: Bool, globalCountries: Set<String>) -> [String] {
        let allowed = Set(CountryList.codes)
        if let own = params["app_countries"] as? [String], !own.isEmpty {
            return own.map { $0.uppercased() }.filter { allowed.contains($0) }
        }
        if let own = params["app_countries"] as? [Any], !own.isEmpty {
            let list = own.map { JSONValue.string($0).uppercased() }.filter { allowed.contains($0) }
            if !list.isEmpty { return list }
        }
        if globalEnabled {
            return CountryList.codes.filter { globalCountries.contains($0) }
        }
        return []
    }

    static func containsToken(_ haystack: String, _ needle: String) -> Bool {
        guard !needle.isEmpty else { return false }
        var searchStart = haystack.startIndex
        while let range = haystack.range(of: needle, range: searchStart..<haystack.endIndex) {
            let beforeOK: Bool
            if range.lowerBound == haystack.startIndex {
                beforeOK = true
            } else {
                let previous = haystack[haystack.index(before: range.lowerBound)]
                beforeOK = !isWordChar(previous)
            }
            let afterOK: Bool
            if range.upperBound == haystack.endIndex {
                afterOK = true
            } else {
                let next = haystack[range.upperBound]
                afterOK = !isWordChar(next)
            }
            if beforeOK && afterOK { return true }
            searchStart = haystack.index(after: range.lowerBound)
        }
        return false
    }

    private static func isWordChar(_ ch: Character) -> Bool {
        ch.isLetter || ch.isNumber || ch == "_"
    }

    /// Port `filters.filter_items` z desktopowego Wieszaka.
    static func filter(
        params: [String: Any],
        items: [Item],
        initial: Bool,
        globalCountryEnabled: Bool,
        globalCountries: Set<String>,
        countryLookup: (String) -> String? = { _ in nil }
    ) -> [Item] {
        let required = splitWords(params["app_required"])
        let excluded = splitWords(params["app_exclude"])
        let sizes = splitWords(params["app_sizes"])
        let selectedConditions: Set<String> = Set(JSONValue.stringArray(params["app_conditions"]).compactMap { key in
            HuntConditions.all.first(where: { $0.key == key })?.label
        })
        let maxPrice = JSONValue.double(params["app_max_price"])
        let minPrice = JSONValue.double(params["app_min_price"])
        let countries = Set(effectiveCountries(params: params, globalEnabled: globalCountryEnabled, globalCountries: globalCountries))

        var kept: [Item] = []
        for var item in items {
            let price = item.buyerPrice
            if let maxPrice = maxPrice, let price = price, price > maxPrice { continue }
            if let minPrice = minPrice, let price = price, price < minPrice { continue }

            let text = "\(item.title) \(item.summary) \(item.description)".lowercased()
            if !required.isEmpty && !required.allSatisfy({ text.contains($0) }) { continue }
            if !excluded.isEmpty && excluded.contains(where: { text.contains($0) }) { continue }

            if !sizes.isEmpty {
                let size = item.size.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if !size.isEmpty && !sizes.contains(where: { containsToken(size, $0) }) { continue }
            }

            if !selectedConditions.isEmpty {
                let condition = item.condition.trimmingCharacters(in: .whitespacesAndNewlines)
                if !condition.isEmpty && !selectedConditions.contains(condition) { continue }
            }

            if !countries.isEmpty && !initial {
                var country = item.sellerCountry.uppercased()
                if country.isEmpty, let looked = countryLookup(item.sellerId)?.uppercased(), !looked.isEmpty {
                    country = looked
                    item.sellerCountry = looked
                }
                if !country.isEmpty && !countries.contains(country) { continue }
            }
            kept.append(item)
        }
        return kept
    }
}
