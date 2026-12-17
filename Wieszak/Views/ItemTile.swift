import SwiftUI

extension Item {
    /// "Marka · Rozmiar · Lokalizacja · Kraj" — to, co widać pod ceną na kafelku.
    var metaLine: String {
        var parts: [String] = []
        if !brand.isEmpty { parts.append(brand) }
        if !size.isEmpty { parts.append(size) }
        if !location.isEmpty { parts.append(location) }
        if !sellerCountry.isEmpty { parts.append(CountryList.name(sellerCountry)) }
        return parts.isEmpty ? platformTitle : parts.joined(separator: " · ")
    }

    var shippingLine: String {
        guard platform == "vinted" else { return "" }
        if let price = shippingPrice {
            if price <= 0 { return "Wysyłka gratis" }
            return "Wysyłka od \(Fmt.money(price, currency: shippingCurrency.isEmpty ? "PLN" : shippingCurrency))"
        }
        if shippingChecked != nil { return "Wysyłka: brak danych" }
        return "Wysyłka: sprawdzam…"
    }

    var displayDescription: String {
        PolishText.stripHTML(description)
    }

    var cleanSummary: String {
        PolishText.stripHTML(summary)
    }
}

struct RemoteImage: View {
    let urlString: String
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            Theme.mediaBg
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            } else if failed || urlString.isEmpty {
                Image(systemName: "hanger")
                    .font(.system(size: 26, weight: .regular))
                    .foregroundStyle(Theme.ink3)
            } else {
                ProgressView()
                    .controlSize(.small)
                    .tint(Theme.ink3)
            }
        }
        .task(id: urlString) {
            await load()
        }
    }

    private func load() async {
        if let cached = ImageCache.shared.cachedImage(for: urlString) {
            image = cached
            failed = false
            return
        }
        if urlString.isEmpty {
            image = nil
            failed = true
            return
        }
        image = nil
        failed = false
        let loaded = await ImageCache.shared.image(for: urlString)
        if Task.isCancelled { return }
        image = loaded
        failed = loaded == nil
    }
}

struct ItemTile: View {
    let item: Item
    let onOpen: () -> Void
    let onHeart: () -> Void

    private var totalLine: String { Fmt.totalLine(item) }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ZStack {
                Color.clear
                    .aspectRatio(310.0 / 430.0, contentMode: .fit)
                    .overlay(RemoteImage(urlString: item.mainPhoto))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.line, lineWidth: 0.6))
            }
            .overlay(alignment: .topLeading) {
                if item.isUnreadNew {
                    Text("Nowe")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Theme.accent, in: Capsule())
                        .padding(7)
                }
            }
            .overlay(alignment: .bottomLeading) {
                PlatformBadge(platform: item.platform).padding(7)
            }
            .overlay(alignment: .topTrailing) {
                Button(action: onHeart) {
                    Image(systemName: item.favourite ? "heart.fill" : "heart")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(item.favourite ? Theme.heart : Theme.ink)
                        .frame(width: 29, height: 29)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .padding(6)
                .accessibilityLabel(item.favourite ? "Usuń z zapisanych" : "Zapisz")
            }

            Text(item.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 34, alignment: .topLeading)

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(Fmt.money(item.price, currency: item.currency))
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(Theme.ink)
                    Spacer(minLength: 1)
                    Text(Fmt.timeAgo(item.timestamp))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.ink3)
                        .lineLimit(1)
                }
                if !totalLine.isEmpty {
                    Text(totalLine)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.ink2)
                        .lineLimit(1)
                }
                Text(item.metaLine)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.ink2)
                    .lineLimit(1)
                if item.platform == "vinted" {
                    Text(item.shippingLine)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.ink3)
                        .lineLimit(1)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .accessibilityElement(children: .contain)
    }
}

struct DayGroup: Identifiable {
    let id: String
    let title: String?
    let items: [Item]
}

enum FeedGrouping {
    static func groups(items: [Item], sort: String) -> [DayGroup] {
        guard sort == "newest" else {
            return [DayGroup(id: "all", title: nil, items: items)]
        }
        var groups: [DayGroup] = []
        var currentKey = ""
        var bucket: [Item] = []
        func flush() {
            guard let first = bucket.first else { return }
            groups.append(DayGroup(id: "day-\(currentKey)", title: Fmt.dayLabel(first.timestamp), items: bucket))
            bucket = []
        }
        for item in items {
            let key = Fmt.dayKey(item.timestamp)
            if !currentKey.isEmpty && key != currentKey { flush() }
            currentKey = key
            bucket.append(item)
        }
        flush()
        return groups
    }
}

struct FeedGrid: View {
    let items: [Item]
    let sort: String
    let onOpen: (Item) -> Void
    let onHeart: (Item) -> Void

    private let columns = [
        GridItem(.flexible(), spacing: 12, alignment: .top),
        GridItem(.flexible(), spacing: 12, alignment: .top),
    ]

    var body: some View {
        let groups = FeedGrouping.groups(items: items, sort: sort)
        LazyVStack(alignment: .leading, spacing: 16) {
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 10) {
                    if let title = group.title {
                        HStack(spacing: 6) {
                            Text(title)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.ink)
                            Text("\(group.items.count)")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Theme.ink3)
                        }
                    }
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                        ForEach(group.items) { item in
                            ItemTile(item: item, onOpen: { onOpen(item) }, onHeart: { onHeart(item) })
                        }
                    }
                }
            }
        }
    }
}
