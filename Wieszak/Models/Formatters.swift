import Foundation

enum Fmt {
    private static var moneyFormatters: [String: NumberFormatter] = [:]

    static func money(_ value: Double?, currency: String = "PLN") -> String {
        guard let value = value else { return "—" }
        let code = currency.isEmpty ? "PLN" : currency.uppercased()
        let formatter: NumberFormatter
        if let cached = moneyFormatters[code] {
            formatter = cached
        } else {
            let nf = NumberFormatter()
            nf.locale = Locale(identifier: "pl_PL")
            nf.numberStyle = .currency
            nf.currencyCode = code
            nf.minimumFractionDigits = 0
            nf.maximumFractionDigits = 2
            moneyFormatters[code] = nf
            formatter = nf
        }
        return formatter.string(from: NSNumber(value: value)) ?? plainAmount(value) + " " + (code == "PLN" ? "zł" : code)
    }

    /// Sama liczba, bez waluty (np. do pól formularzy).
    static func plainAmount(_ value: Double) -> String {
        let rounded = (value * 100).rounded() / 100
        if rounded == rounded.rounded() {
            return String(format: "%.0f", rounded)
        }
        var text = String(format: "%.2f", rounded)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text.replacingOccurrences(of: ".", with: ",")
    }

    static func totalLine(_ item: Item) -> String {
        guard let total = item.totalPrice, let price = item.price, abs(total - price) >= 0.01 else { return "" }
        return "z ochroną \(money(total, currency: item.currency))"
    }

    static func timeAgo(_ ts: Double?, now: Double = Date().timeIntervalSince1970) -> String {
        guard let ts = ts, ts > 0 else { return "" }
        let seconds = max(0, now - ts)
        if seconds < 45 { return "teraz" }
        if seconds < 3600 { return "\(Int(seconds / 60)) min" }
        if seconds < 86400 { return "\(Int(seconds / 3600)) godz." }
        if seconds < 172800 { return "wczoraj" }
        let date = Date(timeIntervalSince1970: ts)
        return shortDayFormatter.string(from: date)
    }

    private static let shortDayFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "pl_PL")
        df.dateFormat = "d MMM"
        return df
    }()

    private static let dateTimeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "pl_PL")
        df.dateFormat = "dd.MM, HH:mm"
        return df
    }()

    private static let clockFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "pl_PL")
        df.dateFormat = "HH:mm"
        return df
    }()

    private static let clockSecondsFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "pl_PL")
        df.dateFormat = "HH:mm:ss"
        return df
    }()

    private static let dayMonthFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "pl_PL")
        df.dateFormat = "dd.MM.yyyy"
        return df
    }()

    private static let longDayFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "pl_PL")
        df.dateFormat = "EEEE, d MMMM"
        return df
    }()

    private static let monthShortFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "pl_PL")
        df.dateFormat = "LLL"
        return df
    }()

    private static let monthKeyFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM"
        return df
    }()

    private static let keyDayFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        return df
    }()

    static func dateTime(_ ts: Double?) -> String {
        guard let ts = ts, ts > 0 else { return "" }
        return dateTimeFormatter.string(from: Date(timeIntervalSince1970: ts))
    }

    static func clock(_ ts: Double?) -> String {
        guard let ts = ts, ts > 0 else { return "—:—" }
        return clockFormatter.string(from: Date(timeIntervalSince1970: ts))
    }

    static func clockSeconds(_ ts: Double) -> String {
        clockSecondsFormatter.string(from: Date(timeIntervalSince1970: ts))
    }

    static func dayMonth(_ ts: Double) -> String {
        dayMonthFormatter.string(from: Date(timeIntervalSince1970: ts))
    }

    static func dayKey(_ ts: Double) -> String {
        keyDayFormatter.string(from: Date(timeIntervalSince1970: ts))
    }

    static func monthKey(_ ts: Double) -> String {
        monthKeyFormatter.string(from: Date(timeIntervalSince1970: ts))
    }

    static func monthShort(_ date: Date) -> String {
        monthShortFormatter.string(from: date).replacingOccurrences(of: ".", with: "").lowercased()
    }

    static func dayLabel(_ ts: Double) -> String {
        let date = Date(timeIntervalSince1970: ts)
        let now = Date()
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) { return "Dzisiaj" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "Wczoraj"
        }
        let text = longDayFormatter.string(from: date)
        return String(text.prefix(1)).uppercased() + String(text.dropFirst())
    }

    /// Odmiana polska: 1 rzecz, 2 rzeczy, 5 rzeczy.
    static func plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        if n == 1 { return one }
        let mod10 = n % 10
        let mod100 = n % 100
        if mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14) { return few }
        return many
    }

    static func percent(_ value: Double) -> String {
        if value == value.rounded() { return String(format: "%.0f%%", value) }
        return String(format: "%.1f%%", value).replacingOccurrences(of: ".", with: ",")
    }

    static func signedMoney(_ value: Double, currency: String = "PLN") -> String {
        (value >= 0 ? "+" : "") + money(value, currency: currency)
    }
}

// MARK: - Polish text helpers

enum PolishText {
    static func collapseSpaces(_ text: String) -> String {
        text.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" || $0 == "\r" }).joined(separator: " ")
    }

    static func stripHTML(_ html: String) -> String {
        var text = html
        text = text.replacingOccurrences(of: "(?i)<br\\s*/?>", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "(?i)</p\\s*>", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let entities: [(String, String)] = [
            ("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
            ("&quot;", "\""), ("&#39;", "'"), ("&oacute;", "ó"), ("&aacute;", "á"),
        ]
        for (entity, replacement) in entities {
            text = text.replacingOccurrences(of: entity, with: replacement)
        }
        // Encje numeryczne: &#123; i &#x1F;
        text = decodeNumericEntities(text)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeNumericEntities(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "&#(x?[0-9A-Fa-f]+);", options: []) else { return text }
        var result = text
        let matches = regex.matches(in: text, options: [], range: NSRange(text.startIndex..., in: text))
        for match in matches.reversed() {
            guard match.numberOfRanges > 1, let full = Range(match.range, in: result),
                  let codeRange = Range(match.range(at: 1), in: result) else { continue }
            let raw = String(result[codeRange])
            let value: UInt32?
            if raw.lowercased().hasPrefix("x") {
                value = UInt32(raw.dropFirst(), radix: 16)
            } else {
                value = UInt32(raw, radix: 10)
            }
            if let value = value, let scalar = UnicodeScalar(value) {
                result.replaceSubrange(full, with: String(Character(scalar)))
            }
        }
        return result
    }
}

// MARK: - JSON / Any helpers

enum JSONValue {
    static func int(_ any: Any?) -> Int? {
        if any == nil || any is NSNull { return nil }
        if let value = any as? Int { return value }
        if let value = any as? Int64 { return Int(value) }
        if let value = any as? Double { return Int(value) }
        if let value = any as? NSNumber { return value.intValue }
        if let value = any as? String { return Int(value.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return nil
    }

    static func double(_ any: Any?) -> Double? {
        if any == nil || any is NSNull { return nil }
        if let value = any as? Double { return value }
        if let value = any as? Int { return Double(value) }
        if let value = any as? Int64 { return Double(value) }
        if let value = any as? NSNumber { return value.doubleValue }
        if let value = any as? String {
            let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
            return Double(cleaned)
        }
        return nil
    }

    static func string(_ any: Any?) -> String {
        if any == nil || any is NSNull { return "" }
        if let value = any as? String { return value }
        if let value = any as? NSNumber { return value.stringValue }
        return ""
    }

    static func bool(_ any: Any?) -> Bool {
        if let value = any as? Bool { return value }
        if let value = any as? Int { return value != 0 }
        if let value = any as? Int64 { return value != 0 }
        if let value = any as? NSNumber { return value.boolValue }
        if let value = any as? String { return ["1", "true", "yes"].contains(value.lowercased()) }
        return false
    }

    static func cleanString(_ any: Any?) -> String {
        let text = string(any).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.uppercased() == "NO LABEL" ? "" : text
    }

    static func stringArray(_ any: Any?) -> [String] {
        if let list = any as? [String] { return list }
        if let list = any as? [Any] { return list.map { string($0) } }
        return []
    }

    static func randomHex(_ length: Int) -> String {
        let chars = Array("0123456789abcdef")
        return String((0..<length).map { _ in chars[Int.random(in: 0..<chars.count)] })
    }
}

func firstRegexGroup(_ pattern: String, in text: String, group: Int = 1, options: NSRegularExpression.Options = [.caseInsensitive]) -> String? {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
    let range = NSRange(text.startIndex..., in: text)
    guard let match = regex.firstMatch(in: text, options: [], range: range), match.numberOfRanges > group,
          let swiftRange = Range(match.range(at: group), in: text) else { return nil }
    return String(text[swiftRange])
}
