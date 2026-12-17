import Foundation

// MARK: - Item (oferta / rzecz znaleziona)

struct Item: Identifiable, Equatable {
    var id: String                 // "vinted:123" / "olx:456"
    var platform: String           // "vinted" | "olx"
    var itemId: String
    var searchId: String
    var title: String
    var brand: String
    var size: String
    var condition: String
    var price: Double?
    var totalPrice: Double?
    var currency: String
    var photo: String
    var photos: [String]
    var url: String
    var sellerLogin: String
    var sellerId: String
    var sellerCountry: String
    var location: String
    var description: String
    var summary: String
    var listedAt: Double?
    var foundAt: Double
    var isNew: Bool
    var seen: Bool
    var hidden: Bool
    var favourite: Bool
    var shippingPrice: Double?
    var shippingCurrency: String
    var shippingChecked: Double?

    var platformTitle: String { platform == "olx" ? "OLX" : "Vinted" }
    var isUnreadNew: Bool { isNew && !seen }
    var buyerPrice: Double? { totalPrice ?? price }
    var timestamp: Double { listedAt ?? foundAt }
    var mainPhoto: String { photo.isEmpty ? (photos.first ?? "") : photo }
    var allPhotos: [String] {
        if !photos.isEmpty { return photos }
        return photo.isEmpty ? [] : [photo]
    }

    static func key(_ platform: String, _ itemId: String) -> String {
        "\(platform):\(itemId)"
    }

    static func empty() -> Item {
        Item(id: "", platform: "vinted", itemId: "", searchId: "", title: "", brand: "",
             size: "", condition: "", price: nil, totalPrice: nil, currency: "PLN", photo: "",
             photos: [], url: "", sellerLogin: "", sellerId: "", sellerCountry: "",
             location: "", description: "", summary: "", listedAt: nil, foundAt: 0,
             isNew: false, seen: false, hidden: false, favourite: false,
             shippingPrice: nil, shippingCurrency: "", shippingChecked: nil)
    }
}

// MARK: - Hunt (polowanie)

struct SearchHunt: Identifiable, Equatable {
    var id: String
    var platform: String
    var name: String
    var url: String
    var enabled: Bool
    var intervalS: Int
    var created: Double
    var params: [String: Any]
    var lastCheck: Double?
    var lastStatus: String
    var lastError: String
    var hits: Int
    var currentHits: Int
    var initialDone: Bool
    var forceCheck: Bool

    static func == (lhs: SearchHunt, rhs: SearchHunt) -> Bool {
        lhs.id == rhs.id && lhs.name == rhs.name && lhs.enabled == rhs.enabled &&
        lhs.intervalS == rhs.intervalS && lhs.lastCheck == rhs.lastCheck &&
        lhs.lastStatus == rhs.lastStatus && lhs.lastError == rhs.lastError &&
        lhs.hits == rhs.hits && lhs.currentHits == rhs.currentHits &&
        lhs.initialDone == rhs.initialDone && lhs.paramsJSON == rhs.paramsJSON &&
        lhs.url == rhs.url && lhs.platform == rhs.platform
    }

    var paramsJSON: String {
        guard JSONSerialization.isValidJSONObject(params),
              let data = try? JSONSerialization.data(withJSONObject: params, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }

    var platformTitle: String { platform == "olx" ? "OLX" : "Vinted" }
}

// MARK: - Logs

struct LogLine: Identifiable, Equatable {
    var id: Int64
    var at: Double
    var source: String
    var level: String
    var message: String

    var sourceLabel: String {
        switch source {
        case "vinted": return "vinted"
        case "olx": return "olx"
        case "chat": return "czat"
        default: return "app"
        }
    }

    var levelLabel: String {
        switch level {
        case "debug": return "DEBUG"
        case "warn": return "WARN"
        case "error": return "BŁĄD"
        default: return "INFO"
        }
    }
}

// MARK: - Sketches (szkice)

struct Post: Identifiable, Equatable {
    var id: String
    var created: Double
    var status: String
    var file: String
    var sourceName: String
    var title: String
    var price: String
    var brand: String
    var size: String
    var color: String
    var condition: String
    var category: String
    var defects: String
    var tags: String
    var description: String

    var statusLabel: String {
        switch status {
        case "posted": return "Wystawione"
        case "analyzing": return "Analizuję"
        case "published": return "Opublikowane"
        default: return "Szkic"
        }
    }
}

// MARK: - Counts

struct Counts: Equatable {
    var all: Int = 0
    var today: Int = 0
    var unread: Int = 0
    var favourites: Int = 0
    var lastFound: Double?
}

// MARK: - Finance

struct FinanceRecord: Identifiable, Equatable {
    var id: String
    var source: String
    var orderId: String
    var itemId: String
    var title: String
    var photo: String
    var photoHash: String
    var date: Double?
    var price: Double
    var shipping: Double
    var fee: Double
    var total: Double?
    var bundleId: String
    var note: String
    var raw: String
    var created: Double
    var updated: Double

    /// Koszt zakupu: cena + wysyłka + opłata.
    var cost: Double { price + shipping + fee }
    /// Przychód netto ze sprzedaży: cena − wysyłka − opłata.
    var netRevenue: Double { price - shipping - fee }
}

struct FinanceLink: Equatable {
    var purchaseId: String
    var saleId: String
    var confidence: Double
    var method: String
    var created: Double
}

struct FinanceDeal: Identifiable, Equatable {
    var id: String
    var purchase: FinanceRecord?
    var sale: FinanceRecord?
    var cost: Double?
    var revenue: Double?
    var profit: Double?
    var roi: Double?
    var status: String       // "sold" | "stock" | "unmatched"
    var link: FinanceLink?

    var statusLabel: String {
        switch status {
        case "sold": return "Sprzedane"
        case "stock": return "W szafie"
        default: return "Brak zakupu"
        }
    }

    var itemTitle: String { sale?.title ?? purchase?.title ?? "Rzecz" }
    var photo: String { (sale?.photo.isEmpty == false ? sale?.photo : purchase?.photo) ?? "" }
    var displaySource: String {
        let item = sale ?? purchase
        return item?.source == "vinted" ? "Vinted" : "ręczne"
    }
    var when: Double { sale?.date ?? purchase?.date ?? 0 }
}

struct FinanceSummary: Equatable {
    var spent: Double = 0
    var revenue: Double = 0
    var profit: Double = 0
    var sold: Int = 0
    var inStock: Int = 0
    var unmatched: Int = 0
    var roi: Double = 0
}

struct FinanceData: Equatable {
    var deals: [FinanceDeal]
    var purchases: [FinanceRecord]
    var sales: [FinanceRecord]
    var links: [FinanceLink]
    var summary: FinanceSummary

    static func empty() -> FinanceData {
        FinanceData(deals: [], purchases: [], sales: [], links: [], summary: FinanceSummary())
    }
}

struct MonthPoint: Identifiable {
    var id: String
    var label: String
    var revenue: Double
    var costs: Double
    var profit: Double
}

// MARK: - Speed

struct SpeedMode {
    let key: String
    let label: String
    let vinted: Int
    let olx: Int

    static let all: [SpeedMode] = [
        SpeedMode(key: "fast", label: "Szybko", vinted: 2, olx: 10),
        SpeedMode(key: "normal", label: "Normalnie", vinted: 5, olx: 30),
        SpeedMode(key: "eco", label: "Oszczędnie", vinted: 10, olx: 60),
    ]

    static func mode(_ key: String) -> SpeedMode {
        all.first(where: { $0.key == key }) ?? all[0]
    }
}

// MARK: - UI helpers

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var subtitle: String = ""
    var kind: String = "info" // info | error

    static func == (lhs: ToastMessage, rhs: ToastMessage) -> Bool { lhs.id == rhs.id }
}
