import SwiftUI
import Charts

enum FinanceKind {
    case purchase
    case sale
}

struct FinanceView: View {
    @EnvironmentObject var model: AppModel

    @State private var filter = "all"
    @State private var showAdd = false
    @State private var addKind: FinanceKind = .purchase
    @State private var prefillTitle = ""
    @State private var prefillPrice = 0.0
    @State private var prefillShipping = 0.0
    @State private var prefillPurchaseId = ""
    @State private var showBundle = false
    @State private var linkingSale: FinanceRecord?

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    header
                    summaryCard
                    chartCard
                    filterAndActions
                    dealsList
                    noteText
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 28)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showAdd) {
                AddFinanceView(kind: addKind, prefillTitle: prefillTitle, prefillPrice: prefillPrice,
                               prefillShipping: prefillShipping, purchaseId: prefillPurchaseId)
                    .environmentObject(model)
            }
            .sheet(isPresented: $showBundle) { AddBundleView().environmentObject(model) }
            .sheet(item: $linkingSale) { sale in LinkPurchaseView(sale: sale).environmentObject(model) }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Finanse")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(Theme.ink)
                Text("Kupione, sprzedane i zysk netto po opłatach oraz wysyłce.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            Menu {
                Button { openAdd(.purchase) } label: { Label("Dodaj zakup", systemImage: "bag") }
                Button { openAdd(.sale) } label: { Label("Dodaj sprzedaż", systemImage: "tag") }
                Button { showBundle = true } label: { Label("Dodaj zestaw", systemImage: "square.stack") }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.primaryInk)
                    .frame(width: 40, height: 40)
                    .background(Theme.primaryBg, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dodaj pozycję")
            .padding(.top, 4)
        }
    }

    private func openAdd(_ kind: FinanceKind, title: String = "", price: Double = 0, shipping: Double = 0, purchaseId: String = "") {
        addKind = kind
        prefillTitle = title
        prefillPrice = price
        prefillShipping = shipping
        prefillPurchaseId = purchaseId
        showAdd = true
    }

    // MARK: Summary

    private var summaryCard: some View {
        let summary = model.finance.summary
        let columns = Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3)
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
            summaryCell("Wydane", Fmt.money(summary.spent), Theme.ink)
            summaryCell("Sprzedane", Fmt.money(summary.revenue), Theme.ink)
            summaryCell("Zysk netto", Fmt.signedMoney(summary.profit), summary.profit >= 0 ? Theme.live : Theme.danger)
            summaryCell("W szafie", "\(summary.inStock)", Theme.ink)
            summaryCell("ROI", Fmt.percent(summary.roi), Theme.ink)
            summaryCell("Bez zakupu", "\(summary.unmatched)", summary.unmatched > 0 ? Theme.warn : Theme.ink)
        }
        .card(padding: 14)
    }

    private func summaryCell(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(Theme.ink3)
            Text(value)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    // MARK: Chart

    private func monthPoints(_ data: FinanceData) -> [MonthPoint] {
        let calendar = Calendar.current
        let now = Date()
        let startOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
        var points: [MonthPoint] = []
        var indexByKey: [String: Int] = [:]
        for offset in -5...0 {
            guard let date = calendar.date(byAdding: .month, value: offset, to: startOfMonth) else { continue }
            let key = Fmt.monthKey(date.timeIntervalSince1970)
            indexByKey[key] = points.count
            points.append(MonthPoint(id: key, label: Fmt.monthShort(date), revenue: 0, costs: 0, profit: 0))
        }
        func index(_ ts: Double?) -> Int? {
            guard let ts = ts, ts > 0 else { return nil }
            return indexByKey[Fmt.monthKey(ts)]
        }
        for sale in data.sales {
            if let idx = index(sale.date) {
                points[idx].revenue += max(0, sale.price - sale.shipping - sale.fee)
            }
        }
        for deal in data.deals {
            if let sale = deal.sale, let profit = deal.profit, let idx = index(sale.date) {
                points[idx].profit += profit
            }
        }
        for purchase in data.purchases {
            if let idx = index(purchase.date) {
                points[idx].costs += purchase.price + purchase.shipping + purchase.fee
            }
        }
        return points
    }

    private func legendDot(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.ink2)
        }
    }

    private var chartCard: some View {
        let points = monthPoints(model.finance)
        let hasData = points.contains { $0.revenue != 0 || $0.costs != 0 || $0.profit != 0 }
        return VStack(alignment: .leading, spacing: 8) {
            Text("Zysk i sprzedaż · ostatnie 6 miesięcy")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.ink)
            Text(hasData ? "sprzedaż netto, zakupy i zysk netto" : "brak danych — dodaj zakupy i sprzedaż")
                .font(.system(size: 12))
                .foregroundStyle(Theme.ink2)
            if hasData {
                Chart {
                    ForEach(points) { point in
                        BarMark(x: .value("Miesiąc", point.label), y: .value("PLN", point.revenue))
                            .foregroundStyle(Theme.accent)
                            .position(by: .value("Seria", "Sprzedaż"))
                            .cornerRadius(3)
                        BarMark(x: .value("Miesiąc", point.label), y: .value("PLN", point.costs))
                            .foregroundStyle(Color.orange.opacity(0.78))
                            .position(by: .value("Seria", "Zakupy"))
                            .cornerRadius(3)
                        LineMark(x: .value("Miesiąc", point.label), y: .value("PLN", point.profit))
                            .foregroundStyle(Theme.live)
                            .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                            .interpolationMethod(.catmullRom)
                        PointMark(x: .value("Miesiąc", point.label), y: .value("PLN", point.profit))
                            .foregroundStyle(Theme.live)
                            .symbolSize(34)
                    }
                }
                .chartLegend(.hidden)
                .chartYAxis {
                    AxisMarks(position: .leading) { _ in
                        AxisGridLine().foregroundStyle(Theme.line)
                        AxisValueLabel().foregroundStyle(Theme.ink3)
                    }
                }
                .chartXAxis {
                    AxisMarks { _ in
                        AxisValueLabel().foregroundStyle(Theme.ink3)
                    }
                }
                .frame(height: 210)
                .padding(.top, 4)
                HStack(spacing: 14) {
                    legendDot(Theme.accent, "Sprzedaż")
                    legendDot(Color.orange.opacity(0.78), "Zakupy")
                    legendDot(Theme.live, "Zysk netto")
                }
            }
        }
        .card(padding: 14)
    }

    // MARK: Filters and actions

    private var filterAndActions: some View {
        VStack(alignment: .leading, spacing: 9) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ChipToggle(title: "Wszystko", active: filter == "all") { filter = "all" }
                    ChipToggle(title: "W szafie", active: filter == "stock") { filter = "stock" }
                    ChipToggle(title: "Sprzedane", active: filter == "sold") { filter = "sold" }
                    ChipToggle(title: "Bez zakupu", active: filter == "unmatched") { filter = "unmatched" }
                }
                .padding(.vertical, 1)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    Button { openAdd(.purchase) } label: {
                        HStack(spacing: 4) { Image(systemName: "plus"); Text("Dodaj zakup") }
                    }
                    .buttonStyle(SecondaryButtonStyle(small: true))

                    Button { openAdd(.sale) } label: {
                        HStack(spacing: 4) { Image(systemName: "plus"); Text("Dodaj sprzedaż") }
                    }
                    .buttonStyle(SecondaryButtonStyle(small: true))

                    Button { showBundle = true } label: {
                        HStack(spacing: 4) { Image(systemName: "plus"); Text("Dodaj zestaw") }
                    }
                    .buttonStyle(SecondaryButtonStyle(small: true))
                }
                .padding(.vertical, 1)
            }
        }
    }

    private var filteredDeals: [FinanceDeal] {
        let deals = model.finance.deals
        if filter == "all" { return deals }
        return deals.filter { $0.status == filter }
    }

    @ViewBuilder
    private var dealsList: some View {
        let deals = filteredDeals
        if deals.isEmpty {
            EmptyStateView(
                icon: "tag",
                title: "Brak pozycji",
                message: "Dodaj zakup lub sprzedaż ręcznie — także własną rzecz z domu. Import zamówień z Vinted wymaga logowania na konto i jest dostępny w wersji desktopowej."
            )
        } else {
            VStack(spacing: 10) {
                ForEach(deals) { deal in
                    FinanceDealCard(
                        deal: deal,
                        onSell: {
                            if let purchase = deal.purchase {
                                openAdd(.sale, title: purchase.title, price: purchase.price, purchaseId: purchase.id)
                            }
                        },
                        onLink: { linkingSale = deal.sale },
                        onUnlink: {
                            if let sale = deal.sale { model.financeUnlink(saleId: sale.id) }
                        },
                        onDelete: {
                            let item = deal.sale ?? deal.purchase
                            guard let record = item else { return }
                            model.financeDelete(kind: deal.sale != nil ? "sale" : "purchase", id: record.id)
                        }
                    )
                }
            }
        }
    }

    private var noteText: some View {
        Text("Zysk netto = sprzedaż − opłata Vinted − wysyłka sprzedaży − zakup − wysyłka zakupu − opłata zakupu. Przy zestawach wysyłka i opłata są dzielone proporcjonalnie, więc liczą się tylko raz.")
            .font(.system(size: 11.5))
            .foregroundStyle(Theme.ink3)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 2)
    }
}

struct FinanceDealCard: View {
    let deal: FinanceDeal
    let onSell: () -> Void
    let onLink: () -> Void
    let onUnlink: () -> Void
    let onDelete: () -> Void
    @State private var showDeleteConfirm = false

    private var badgeColor: Color {
        switch deal.status {
        case "sold": return Theme.live
        case "unmatched": return Theme.warn
        default: return Theme.ink2
        }
    }

    private var itemDate: Double? {
        (deal.sale ?? deal.purchase)?.date
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .center, spacing: 10) {
                Group {
                    if deal.photo.isEmpty {
                        Image(systemName: "hanger").font(.system(size: 18)).foregroundStyle(Theme.ink3)
                    } else {
                        RemoteImage(urlString: deal.photo)
                    }
                }
                .frame(width: 46, height: 58)
                .background(Theme.surface2)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(deal.itemTitle)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                    Text("\(deal.displaySource)\(itemDate != nil ? " · \(Fmt.dayMonth(itemDate ?? 0))" : "")")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.ink3)
                }
                Spacer(minLength: 4)
                Text(deal.statusLabel)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(badgeColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(badgeColor.opacity(0.12), in: Capsule())
            }

            HStack(alignment: .top, spacing: 8) {
                column(title: "ZAKUP") {
                    if let purchase = deal.purchase, let cost = deal.cost {
                        Text(Fmt.money(cost))
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text("\(Fmt.money(purchase.price)) + \(Fmt.money(purchase.shipping)) wys. + \(Fmt.money(purchase.fee)) opł.")
                            .font(.system(size: 9.5))
                            .foregroundStyle(Theme.ink3)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("—").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Theme.ink3)
                    }
                }
                column(title: "SPRZEDAŻ") {
                    if let sale = deal.sale, let revenue = deal.revenue {
                        Text(Fmt.money(revenue))
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text("\(Fmt.money(sale.price)) − \(Fmt.money(sale.fee)) opł. − \(Fmt.money(sale.shipping)) wys.")
                            .font(.system(size: 9.5))
                            .foregroundStyle(Theme.ink3)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("—").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Theme.ink3)
                    }
                }
                column(title: "ZYSK NETTO") {
                    if let profit = deal.profit {
                        Text(Fmt.signedMoney(profit))
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(profit >= 0 ? Theme.live : Theme.danger)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        if let roi = deal.roi {
                            Text("\(roi > 0 ? "+" : "")\(Fmt.percent(roi)) ROI")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(Theme.ink2)
                        }
                    } else {
                        Text(deal.status == "unmatched" ? "nieznany" : "—")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(Theme.ink3)
                    }
                }
            }

            HStack(spacing: 8) {
                switch deal.status {
                case "sold":
                    Button("Rozłącz", action: onUnlink).buttonStyle(SecondaryButtonStyle(small: true))
                case "unmatched":
                    Button("Połącz", action: onLink).buttonStyle(SecondaryButtonStyle(tint: Theme.accent, small: true))
                default:
                    Button("Sprzedaj", action: onSell).buttonStyle(SecondaryButtonStyle(small: true))
                }
                Spacer()
                Button {
                    showDeleteConfirm = true
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12.5, weight: .semibold))
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(SecondaryButtonStyle(tint: Theme.danger, small: true))
                .accessibilityLabel("Usuń pozycję")
            }
        }
        .card(padding: 13)
        .confirmationDialog("Usunąć pozycję?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Usuń", role: .destructive, action: onDelete)
            Button("Anuluj", role: .cancel) { }
        } message: {
            Text("„\(deal.itemTitle)” zniknie z tabeli finansów.")
        }
    }

    @ViewBuilder
    private func column<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 9.5, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(Theme.ink3)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Add purchase / sale

private func parseAmount(_ text: String) -> Double {
    let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
    return max(0, Double(cleaned) ?? 0)
}

struct AddFinanceView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    let kind: FinanceKind
    var prefillTitle: String = ""
    var prefillPrice: Double = 0
    var prefillShipping: Double = 0
    var purchaseId: String = ""

    @State private var title = ""
    @State private var priceText = ""
    @State private var shippingText = "0"
    @State private var feeText = "0"
    @State private var date = Date()
    @State private var linkedPurchaseId = ""
    @State private var loaded = false

    private var isPurchase: Bool { kind == .purchase }

    private var linkedPurchaseLabel: String {
        if linkedPurchaseId.isEmpty { return "— brak / sprzedam później —" }
        if let row = model.finance.purchases.first(where: { $0.id == linkedPurchaseId }) {
            return "\(row.title) · \(Fmt.money(row.cost))"
        }
        return "— brak / sprzedam później —"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(isPurchase ? "Także własna rzecz z domu — wpisz koszt 0, jeśli go nie znasz." : "Sprzedaż, której nie ma w historii Vinted.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)

                    FormField(label: "Nazwa rzeczy", placeholder: "np. Bluza Hollister", text: $title)

                    HStack(alignment: .top, spacing: 10) {
                        FormField(label: isPurchase ? "Cena zakupu (zł)" : "Cena sprzedaży (zł)", placeholder: "0", text: $priceText, keyboard: .decimalPad)
                        FormField(label: isPurchase ? "Wysyłka zakupu (zł)" : "Wysyłka sprzedaży (zł)", placeholder: "0", text: $shippingText, keyboard: .decimalPad)
                    }

                    HStack(alignment: .bottom, spacing: 10) {
                        FormField(label: "Opłata Vinted (zł)", placeholder: "0", text: $feeText, keyboard: .decimalPad)
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Data")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(Theme.ink2)
                            DatePicker("Data", selection: $date, displayedComponents: .date)
                                .labelsHidden()
                                .datePickerStyle(.compact)
                                .frame(height: 40)
                        }
                    }

                    if !isPurchase {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Powiązany zakup (opcjonalnie)")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(Theme.ink2)
                            Menu {
                                Button("— brak / sprzedam później —") { linkedPurchaseId = "" }
                                ForEach(model.finance.purchases) { row in
                                    Button("\(row.title) · \(Fmt.money(row.cost))") { linkedPurchaseId = row.id }
                                }
                            } label: {
                                HStack {
                                    Text(linkedPurchaseLabel)
                                        .font(.system(size: 14))
                                        .foregroundStyle(linkedPurchaseId.isEmpty ? Theme.ink3 : Theme.ink)
                                        .lineLimit(1)
                                    Spacer()
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(Theme.ink3)
                                }
                                .padding(.horizontal, 11)
                                .frame(height: 40)
                                .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.line, lineWidth: 1))
                            }
                        }
                    }
                }
                .padding(16)
                .padding(.bottom, 24)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle(isPurchase ? "Dodaj zakup" : "Dodaj sprzedaż")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Anuluj") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Zapisz") { save() }
                        .font(.system(size: 15, weight: .semibold))
                }
            }
            .toastOverlay()
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            title = prefillTitle
            if prefillPrice > 0 { priceText = Fmt.plainAmount(prefillPrice) }
            if prefillShipping > 0 { shippingText = Fmt.plainAmount(prefillShipping) }
            linkedPurchaseId = purchaseId
        }
    }

    private func save() {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else {
            model.showToast("Podaj nazwę rzeczy", "", kind: "error")
            return
        }
        let price = parseAmount(priceText)
        let shipping = parseAmount(shippingText)
        let fee = parseAmount(feeText)
        if isPurchase {
            model.financeAddPurchase(title: cleanTitle, price: price, shipping: shipping, fee: fee, date: date.timeIntervalSince1970)
        } else {
            model.financeAddSale(title: cleanTitle, price: price, shipping: shipping, fee: fee, date: date.timeIntervalSince1970, purchaseId: linkedPurchaseId)
        }
        dismiss()
    }
}

// MARK: - Add bundle

struct AddBundleView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var kind = "purchase"
    @State private var itemsText = ""
    @State private var shippingText = "0"
    @State private var feeText = "0"
    @State private var date = Date()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Wpisz rzeczy po jednej w linii: nazwa | cena. Wysyłka i opłata zostaną podzielone proporcjonalnie do cen — zapłacisz je tylko raz.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(alignment: .leading, spacing: 5) {
                        Text("Co to jest?")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Theme.ink2)
                        PillSegmented(
                            options: [SegmentOption(id: "purchase", label: "Zakup zestawu"), SegmentOption(id: "sale", label: "Sprzedaż zestawu")],
                            selected: kind
                        ) { kind = $0 }
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text("Rzeczy (nazwa | cena)")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Theme.ink2)
                        TextEditor(text: $itemsText)
                            .font(.system(size: 14, design: .monospaced))
                            .frame(minHeight: 120)
                            .padding(8)
                            .scrollContentBackground(.hidden)
                            .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.line, lineWidth: 1))
                        Text("np.\nBluza Hollister | 35\nSpodnie Dickies | 25")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.ink3)
                    }

                    HStack(alignment: .top, spacing: 10) {
                        FormField(label: "Wysyłka całego zestawu (zł)", placeholder: "0", text: $shippingText, keyboard: .decimalPad)
                        FormField(label: "Opłata Vinted (zł)", placeholder: "0", text: $feeText, keyboard: .decimalPad)
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text("Data")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Theme.ink2)
                        DatePicker("Data", selection: $date, displayedComponents: .date)
                            .labelsHidden()
                            .datePickerStyle(.compact)
                    }
                }
                .padding(16)
                .padding(.bottom, 24)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle("Dodaj zestaw")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Anuluj") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Zapisz zestaw") { save() }
                        .font(.system(size: 15, weight: .semibold))
                }
            }
            .toastOverlay()
        }
    }

    private func save() {
        var items: [(title: String, price: Double)] = []
        for line in itemsText.split(separator: "\n", omittingEmptySubsequences: false) {
            let parts = String(line).split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            let title = (parts.first.map(String.init) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty { continue }
            var price = 0.0
            if parts.count > 1 {
                price = parseAmount(String(parts[1]))
            }
            items.append((title: title, price: price))
        }
        guard items.count >= 2 else {
            model.showToast("Dodaj co najmniej dwie rzeczy", "Każda linia: nazwa | cena.", kind: "error")
            return
        }
        let shipping = parseAmount(shippingText)
        let fee = parseAmount(feeText)
        if model.financeAddBundle(kind: kind, items: items, shipping: shipping, fee: fee, date: date.timeIntervalSince1970) {
            dismiss()
        }
    }
}

// MARK: - Link sale to purchase

struct LinkPurchaseView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    let sale: FinanceRecord

    private var suggestions: [(purchase: FinanceRecord, score: Double)] {
        model.financeSuggestions(saleId: sale.id)
    }

    private var others: [FinanceRecord] {
        let linked = Set(model.finance.links.map { $0.purchaseId })
        let suggested = Set(suggestions.map { $0.purchase.id })
        return model.finance.purchases.filter { !linked.contains($0.id) && !suggested.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Połącz sprzedaż „\(sale.title)” z zakupem. Podpowiedzi na podstawie nazwy; zawsze możesz wybrać ręcznie.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)

                    if suggestions.isEmpty && others.isEmpty {
                        EmptyStateView(icon: "link", title: "Brak wolnych zakupów", message: "Dodaj zakup, żeby móc go połączyć z tą sprzedażą.")
                    }

                    ForEach(Array(suggestions.enumerated()), id: \.offset) { _, entry in
                        purchaseRow(entry.purchase, score: entry.score)
                    }
                    ForEach(others) { row in
                        purchaseRow(row, score: nil)
                    }
                }
                .padding(16)
                .padding(.bottom, 24)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle("Połącz z zakupem")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Anuluj") { dismiss() } }
            }
            .toastOverlay()
        }
    }

    private func purchaseRow(_ purchase: FinanceRecord, score: Double?) -> some View {
        Button {
            model.financeLink(purchaseId: purchase.id, saleId: sale.id)
            dismiss()
        } label: {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(purchase.title)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text("\(Fmt.money(purchase.price)) + wys. \(Fmt.money(purchase.shipping)) + opł. \(Fmt.money(purchase.fee)) = \(Fmt.money(purchase.cost))")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.ink3)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                if let score = score {
                    Text("\(Int((score * 100).rounded()))%")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Theme.accent)
                }
            }
            .card(padding: 12, radius: 12)
        }
        .buttonStyle(.plain)
    }
}
