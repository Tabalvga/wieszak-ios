import Foundation

/// Teksty Wieszaka: tytuły, opisy i tagi szkiców (port content.py i promptów z ai.py).
enum ContentEngine {
    static let titleLimit = 100
    static let tagTarget = 55

    static let tagBlacklist: Set<String> = [
        "dron", "drone", "flight", "hobby", "tech", "gadget", "car", "auto",
        "phone", "laptop", "computer", "console", "gaming", "furniture",
        "kitchen", "toy", "toys", "beauty", "cosmetic", "cosmetics", "perfume",
    ]

    static let defaultTags = "#vintage #wintydz #retro #boxy #baggy #fit #streetwear #workwear #style #fashion #swag #emo #alternative #tanio #basic #grunge #unisex #skate #drip #90s #00s #rap #oversize #hiphop #y2k #archive #classic #bluza"

    static let extraTags = "#vintagestyle #y2kstyle #streetstyle #ootd #outfit #fashionstyle #styleinspo #thrift #thrifted #secondhand #preloved #slowfashion #vintageclothing #retrostyle #90sstyle #00sstyle #grungefashion #skaterstyle #hiphopstyle #oversized #unisexstyle #casualstyle #basics #classicstyle #timeless #rarestyle #collector #ecofashion #vinted #moda #ubrania #secondhandpl #vintageshop #vintagepolska #streetwearpolska #y2kfashion #ootdpolska #outfitinspo #fashioninspo #vintagelover #styledaily #lookoftheday #fashiondaily #outfitideas"

    static let titleFillers: [String] = [
        "vintage", "y2k", "streetwear", "oversize", "retro", "unisex", "90s",
        "00s", "basic", "casual", "grunge", "skater", "hiphop", "archive",
        "classic", "style", "fashion", "vibe", "rare", "collector",
    ]

    static let closingSentence = "W razie pytań np wymiary proszę pisać i zapraszam do zakupu."
    static let requiredTags = ["vintage", "wintydz", "retro"]

    static let conditionsPL: [String: String] = [
        "new with tags": "Nowy z metką",
        "new without tags": "Nowy bez metki",
        "new with box": "Nowy z pudełkiem",
        "very good": "Bardzo dobry",
        "good": "Dobry",
        "satisfactory": "Zadowalający",
        "brand new": "Nowy",
        "nuevo con etiquetas": "Nowy z metką",
        "neuf avec étiquette": "Nowy z metką",
    ]

    static let postPrompt = "Jesteś asystentem sprzedawcy używanych ubrań na Vinted. Na podstawie zdjęcia przygotuj szkic ogłoszenia po polsku. Zwróć WYŁĄCZNIE poprawny JSON z polami: title (DOKŁADNIE 100 znaków licząc spacje, nigdy więcej; zawiera markę, typ, kolor, styl i epokę, a jeśli brakuje miejsca, dopisz trafne słowa kluczowe, nie lorem ipsum), brand, size (jeśli widać metkę; inaczej pusty string), color, condition (Nowy z metką / Nowy bez metki / Bardzo dobry / Dobry / Zadowalający), category, price (sugerowana cena w PLN, sama liczba), defects (krótko, np. 'brak'), tags (45-55 hashtagów po angielsku, małe litery, tylko pasujące do przedmiotu, bez marek, których nie ma na zdjęciu). Nie dodawaj komentarzy ani markdown. Jeśli czegoś nie widać, zostaw pusty string."

    static func conditionPL(_ value: String?) -> String {
        let text = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return "" }
        return conditionsPL[text.lowercased()] ?? text
    }

    static func hashtags(in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: "#[^\\s#]+", options: []) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length)).map {
            ns.substring(with: $0.range)
        }
    }

    static func cleanTags(_ value: Any?) -> [String] {
        let raw: [String]
        if let list = value as? [String] {
            raw = list
        } else if let list = value as? [Any] {
            raw = list.map { JSONValue.string($0) }
        } else {
            raw = hashtags(in: JSONValue.string(value))
        }
        var tags: [String] = []
        var seen = Set<String>()
        for entry in raw {
            var tag = entry.trimmingCharacters(in: .whitespacesAndNewlines)
            while tag.hasPrefix("#") { tag.removeFirst() }
            var filtered = ""
            for scalar in tag.unicodeScalars where CharacterSet.alphanumerics.contains(scalar) || scalar == "_" {
                filtered.unicodeScalars.append(scalar)
            }
            let cleaned = filtered.lowercased()
            if cleaned.isEmpty || seen.contains(cleaned) || tagBlacklist.contains(cleaned) { continue }
            seen.insert(cleaned)
            tags.append("#" + cleaned)
        }
        return tags
    }

    static func normalizeTags(_ value: Any?) -> String {
        var tags = cleanTags(value)
        var seen = Set(tags.map { String($0.dropFirst()).lowercased() })
        let pool = (defaultTags + " " + extraTags).split(whereSeparator: { $0 == " " || $0 == "\n" })
        for rawToken in pool {
            if tags.count >= tagTarget { break }
            var tag = String(rawToken).trimmingCharacters(in: .whitespacesAndNewlines)
            if tag.isEmpty { continue }
            if !tag.hasPrefix("#") { tag = "#" + tag }
            let key = tag.dropFirst().lowercased()
            if seen.contains(key) || tagBlacklist.contains(key) { continue }
            seen.insert(key)
            tags.append(tag)
        }
        return tags.prefix(60).joined(separator: " ")
    }

    static func trimChars(_ text: String, _ chars: String) -> String {
        text.trimmingCharacters(in: CharacterSet(charactersIn: chars))
    }

    /// Tytuł dopasowany do limitu 100 znaków Vinted (port `fit_title`).
    static func fitTitle(_ value: String, draft: [String: Any]) -> String {
        var title = PolishText.collapseSpaces(value)
        if title.isEmpty { return title }
        if title.count > titleLimit {
            let cut = String(title.prefix(titleLimit))
            if let spaceIndex = cut.lastIndex(of: " ") {
                let trimmed = String(cut[..<spaceIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
            return String(title.prefix(titleLimit))
        }
        var candidates: [String] = []
        for field in ["brand", "color", "category", "size", "condition"] {
            let text = JSONValue.string(draft[field]).replacingOccurrences(of: ">", with: " ")
            candidates.append(contentsOf: text.split(whereSeparator: { $0.isWhitespace }).map { String($0) })
        }
        for tag in hashtags(in: JSONValue.string(draft["tags"])) {
            candidates.append(String(tag.dropFirst()).replacingOccurrences(of: "_", with: " "))
        }
        candidates.append(contentsOf: titleFillers)
        var seen = Set(title.lowercased().split(whereSeparator: { $0.isWhitespace }).map { String($0) })
        for rawWord in candidates {
            let word = trimChars(rawWord, " ,.;:-")
            if word.isEmpty || seen.contains(word.lowercased()) { continue }
            let candidate = title + " " + word
            if candidate.count <= titleLimit {
                title = candidate
                seen.insert(word.lowercased())
            }
            if title.count >= titleLimit { break }
        }
        for tiny in ["y2k", "90s", "00s", "vintage", "retro"] {
            if title.count >= titleLimit { break }
            if title.count + 1 + tiny.count <= titleLimit && !seen.contains(tiny.lowercased()) {
                title = title + " " + tiny
                seen.insert(tiny.lowercased())
            }
        }
        let exactFillers: [Int: [String]] = [
            2: ["pl", "eu"],
            3: ["90s", "y2k", "00s"],
            4: ["vibe", "moda"],
            5: ["retro", "style"],
            6: ["hoodie", "shirt"],
            7: ["vintage"],
            8: ["streetwear"],
            9: ["oversized"],
        ]
        let words = title.split(separator: " ").map { String($0) }
        for remove in 0..<min(4, words.count) {
            let base = remove == 0 ? title : words.prefix(words.count - remove).joined(separator: " ")
            let remaining = titleLimit - base.count - 1
            if remaining <= 0 { continue }
            let baseSeen = Set(base.lowercased().split(whereSeparator: { $0.isWhitespace }).map { String($0) })
            for token in exactFillers[remaining] ?? [] where !baseSeen.contains(token.lowercased()) {
                return base + " " + token
            }
        }
        return title
    }

    static func composePostDescription(size: String?, defects: String?, tags: String?) -> String {
        let sizeText: String = {
            let value = (size ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? "—" : value
        }()
        let defectsRaw = (defects ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let defectsText = defectsRaw.isEmpty ? "brak" : defectsRaw
        let tagsRaw = (tags ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let tagsText = tagsRaw.isEmpty ? defaultTags : tagsRaw
        return "[-] Rozmiar \(sizeText)\n[-] Wady: \(defectsText)\n[-] \(closingSentence)\nTagi: \(tagsText)"
    }

    static func composePostDescription(_ post: Post) -> String {
        composePostDescription(size: post.size, defects: post.defects, tags: post.tags)
    }

    /// Szkic bez klucza Gemini — z nazwy pliku (port `heuristic_post`).
    static func heuristicPost(filename: String) -> Post {
        var stem = (filename.isEmpty ? "" : filename)
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: ".jpg", with: "")
            .replacingOccurrences(of: ".png", with: "")
            .replacingOccurrences(of: ".jpeg", with: "")
            .replacingOccurrences(of: ".webp", with: "")
        stem = stem.replacingOccurrences(of: "\\b\\d{3,}\\b", with: "", options: .regularExpression)
        stem = PolishText.collapseSpaces(stem).trimmingCharacters(in: .whitespacesAndNewlines)
        let rawTitle = stem.isEmpty ? "Nowa rzecz vintage" : stem.capitalized
        let title = String(rawTitle.prefix(titleLimit))
        var post = Post(id: UUID().uuidString, created: Date().timeIntervalSince1970, status: "draft",
                        file: "", sourceName: filename, title: title, price: "", brand: "", size: "",
                        color: "", condition: "Bardzo dobry", category: "", defects: "brak",
                        tags: defaultTags, description: "")
        post.tags = normalizeTags(post.tags)
        var draftDict: [String: Any] = ["title": post.title, "brand": post.brand, "color": post.color,
                                        "category": post.category, "size": post.size, "condition": post.condition,
                                        "tags": post.tags]
        post.title = fitTitle(post.title, draft: draftDict)
        draftDict["title"] = post.title
        post.description = composePostDescription(post)
        return post
    }

    /// Zastosowanie wyniku Gemini do szkicu (port `/api/posts/analyze`).
    static func applyAnalysis(_ result: [String: Any], to post: inout Post) {
        let fields = ["title", "price", "brand", "size", "color", "condition", "category", "defects", "tags"]
        for field in fields {
            guard var value = result[field] else { continue }
            if let list = value as? [Any] {
                value = list.map { JSONValue.string($0) }.joined(separator: " ")
            }
            if value is NSNull { continue }
            var text = JSONValue.string(value).trimmingCharacters(in: .whitespacesAndNewlines)
            if field == "price" {
                text = text.replacingOccurrences(of: "[^0-9,.]", with: "", options: .regularExpression)
                    .replacingOccurrences(of: ",", with: ".")
            }
            if text.isEmpty { continue }
            switch field {
            case "title": post.title = text
            case "price": post.price = text
            case "brand": post.brand = text
            case "size": post.size = text
            case "color": post.color = text
            case "condition": post.condition = text
            case "category": post.category = text
            case "defects": post.defects = text
            case "tags": post.tags = text
            default: break
            }
        }
        post.tags = normalizeTags(post.tags)
        let draftDict: [String: Any] = ["title": post.title, "brand": post.brand, "color": post.color,
                                        "category": post.category, "size": post.size, "condition": post.condition,
                                        "tags": post.tags]
        post.title = fitTitle(post.title, draft: draftDict)
        post.description = composePostDescription(post)
    }
}
