import SwiftUI

struct ItemDetailView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    let itemId: String
    var fallback: Item? = nil

    @State private var liveItem: Item?
    @State private var showBought = false
    @State private var didMarkSeen = false

    private var item: Item? {
        liveItem ?? model.item(id: itemId) ?? fallback
    }

    var body: some View {
        NavigationStack {
            Group {
                if let item = item {
                    content(item)
                } else {
                    EmptyStateView(icon: "hanger", title: "Nie ma tej rzeczy", message: "Mogła zostać usunięta z bazy.")
                }
            }
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle("Rzecz")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Zamknij") { dismiss() }
                }
            }
            .toastOverlay()
        }
        .onAppear {
            liveItem = model.item(id: itemId)
            if let current = liveItem, current.isNew && !current.seen && !didMarkSeen {
                didMarkSeen = true
                model.markSeen(current)
                liveItem = model.item(id: itemId)
            }
        }
        .onChange(of: model.dataVersion) { _, _ in
            liveItem = model.item(id: itemId)
        }
        .sheet(isPresented: $showBought) {
            AddFinanceView(kind: .purchase,
                           prefillTitle: item?.title ?? "",
                           prefillPrice: item?.price ?? 0,
                           prefillShipping: item?.shippingPrice ?? 0)
                .environmentObject(model)
        }
    }

    // MARK: - Content

    @ViewBuilder
    private func content(_ item: Item) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                photoPager(item)

                HStack(spacing: 8) {
                    PlatformBadge(platform: item.platform)
                    Text("znaleziono \(Fmt.timeAgo(item.foundAt))")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.ink2)
                    Spacer()
                }

                Text(item.title)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(Fmt.money(item.price, currency: item.currency))
                        .font(.system(size: 27, weight: .bold))
                        .foregroundStyle(Theme.ink)
                    let total = Fmt.totalLine(item)
                    if !total.isEmpty {
                        Text(total)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.ink2)
                    }
                }

                actions(item)

                metaGrid(item)

                if !item.displayDescription.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Opis")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        Text(item.displayDescription)
                            .font(.system(size: 13.5))
                            .foregroundStyle(Theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .card(padding: 13)
                } else if !item.cleanSummary.isEmpty && item.platform == "vinted" {
                    Text(item.cleanSummary)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)
            .padding(.bottom, 12)
        }
    }

    @ViewBuilder
    private func photoPager(_ item: Item) -> some View {
        let urls = item.allPhotos
        if urls.count > 1 {
            TabView {
                ForEach(Array(urls.enumerated()), id: \.offset) { _, url in
                    RemoteImage(urlString: url)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .automatic))
            .frame(height: 400)
            .background(Theme.mediaBg)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        } else {
            RemoteImage(urlString: item.mainPhoto)
                .frame(height: 400)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.line, lineWidth: 0.6))
        }
    }

    @ViewBuilder
    private func actions(_ item: Item) -> some View {
        VStack(spacing: 9) {
            Button {
                if let url = URL(string: item.url) { openURL(url) }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "arrow.up.right.square")
                    Text("Otwórz na \(item.platformTitle)")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle())

            HStack(spacing: 8) {
                Button {
                    model.toggleFavourite(item)
                    liveItem = model.item(id: item.id)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: item.favourite ? "heart.fill" : "heart")
                        Text(item.favourite ? "Zapisane" : "Zapisz")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle(tint: item.favourite ? Theme.heart : Theme.ink))

                Button {
                    showBought = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.circle")
                        Text("Kupiłem za…")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())

                Button {
                    model.hideItem(item)
                    dismiss()
                } label: {
                    Image(systemName: "eye.slash")
                        .frame(width: 20)
                }
                .buttonStyle(SecondaryButtonStyle(tint: Theme.ink2))
                .accessibilityLabel("Ukryj rzecz")
            }
        }
    }

    private func metaPairs(_ item: Item) -> [(String, String)] {
        var pairs: [(String, String)] = []
        if !item.brand.isEmpty { pairs.append(("Marka", item.brand)) }
        if !item.size.isEmpty { pairs.append(("Rozmiar", item.size)) }
        if !item.condition.isEmpty { pairs.append(("Stan", item.condition)) }
        if !item.sellerLogin.isEmpty { pairs.append(("Sprzedawca", item.sellerLogin)) }
        if !item.sellerCountry.isEmpty { pairs.append(("Kraj", CountryList.name(item.sellerCountry))) }
        if let shipping = item.shippingPrice {
            let currency = item.shippingCurrency.isEmpty ? "PLN" : item.shippingCurrency
            pairs.append(("Wysyłka od", shipping <= 0 ? "gratis" : Fmt.money(shipping, currency: currency)))
        } else if item.platform == "vinted" && item.shippingChecked != nil {
            pairs.append(("Wysyłka", "brak danych"))
        }
        if !item.location.isEmpty { pairs.append(("Lokalizacja", item.location)) }
        pairs.append(("Znaleziono", Fmt.dateTime(item.foundAt)))
        if let hunt = model.hunts.first(where: { $0.id == item.searchId }) {
            pairs.append(("Polowanie", hunt.name))
        }
        if item.platform == "vinted" {
            let protection = (item.totalPrice ?? 0) > 0 ? Fmt.money(item.totalPrice, currency: item.currency) : "w cenie"
            pairs.append(("Ochrona", protection))
        }
        return pairs
    }

    @ViewBuilder
    private func metaGrid(_ item: Item) -> some View {
        let pairs = metaPairs(item)
        let columns = [GridItem(.flexible(), spacing: 8, alignment: .top), GridItem(.flexible(), spacing: 8, alignment: .top)]
        LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
            ForEach(Array(pairs.enumerated()), id: \.offset) { _, pair in
                VStack(alignment: .leading, spacing: 2) {
                    Text(pair.0.uppercased())
                        .font(.system(size: 9.5, weight: .semibold))
                        .tracking(0.4)
                        .foregroundStyle(Theme.ink3)
                    Text(pair.1)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }
}
