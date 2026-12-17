import SwiftUI

struct TodayView: View {
    @EnvironmentObject var model: AppModel
    @State private var searchText = ""
    @State private var showSettings = false
    @State private var showLogs = false
    @State private var showAddHunt = false
    @State private var selectedItem: Item?
    @State private var handledLaunch = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    header
                    liveStrip
                    SearchField(placeholder: "Szukaj w znaleziskach", text: $searchText)
                    filterControls
                    resultLine
                    content
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 28)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await model.manualRefresh() }
            .navigationDestination(isPresented: $showLogs) { LogsView().environmentObject(model) }
            .sheet(isPresented: $showSettings) { SettingsView().environmentObject(model) }
            .sheet(isPresented: $showAddHunt) { AddHuntView().environmentObject(model) }
            .sheet(item: $selectedItem) { item in
                ItemDetailView(itemId: item.id, fallback: item).environmentObject(model)
            }
        }
        .task(id: searchText) {
            if searchText != model.searchQuery {
                try? await Task.sleep(nanoseconds: 350_000_000)
                if !Task.isCancelled { model.setSearchQuery(searchText) }
            }
        }
        .onAppear {
            guard !handledLaunch else { return }
            handledLaunch = true
            let screen = UserDefaults.standard.string(forKey: "wieszakScreen") ?? ""
            switch screen {
            case "settings":
                showSettings = true
            case "logs":
                showLogs = true
            case "item-detail":
                if let first = model.feedItems.first { selectedItem = first }
            default:
                break
            }
        }
    }

    // MARK: Header

    private var activeHunts: Int {
        model.hunts.filter { $0.enabled }.count
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Dzisiaj")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(Theme.ink)
                Text("\(model.counts.today) \(Fmt.plural(model.counts.today, "rzecz", "rzeczy", "rzeczy")) dzisiaj · \(activeHunts) \(Fmt.plural(activeHunts, "aktywne polowanie", "aktywne polowania", "aktywnych polowań"))")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.ink2)
            }
            Spacer(minLength: 6)
            HStack(spacing: 8) {
                Button {
                    showLogs = true
                } label: {
                    Image(systemName: "list.bullet.rectangle")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 37, height: 37)
                        .background(Theme.surface, in: Circle())
                        .overlay(Circle().stroke(Theme.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dziennik")

                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 37, height: 37)
                        .background(Theme.surface, in: Circle())
                        .overlay(Circle().stroke(Theme.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Ustawienia")
            }
            .padding(.top, 4)
        }
    }

    // MARK: Live status

    private func intervalLabel(_ platform: String) -> String {
        let speed = model.store.speedMode()
        let fallback = platform == "olx" ? speed.olx : speed.vinted
        let active = model.hunts.filter { $0.enabled && $0.platform == platform }
        let intervals = active.map { $0.intervalS > 0 ? $0.intervalS : fallback }
        guard let low = intervals.min(), let high = intervals.max() else { return "co \(fallback) s" }
        return low == high ? "co \(low) s" : "co \(low)-\(high) s"
    }

    private func liveItem(_ platform: String, _ title: String) -> some View {
        let active = model.hunts.contains(where: { $0.platform == platform && $0.enabled })
        let problem = model.hunts.contains(where: { $0.platform == platform && $0.enabled && ["error", "blocked", "limited"].contains($0.lastStatus) })
        return HStack(spacing: 5) {
            LampDot(color: !active ? Theme.ink3 : (problem ? Theme.warn : Theme.live), size: 7)
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Theme.ink)
            Text(intervalLabel(platform))
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.ink2)
        }
    }

    private var liveStrip: some View {
        HStack(spacing: 12) {
            liveItem("vinted", "Vinted")
            liveItem("olx", "OLX")
            Spacer(minLength: 4)
            if !model.checkingIds.isEmpty {
                HStack(spacing: 5) {
                    ProgressView().controlSize(.mini)
                    Text("Sprawdzam…")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.ink2)
                }
            } else {
                Text(model.lastFoundAt != nil ? "znaleziono \(Fmt.timeAgo(model.lastFoundAt))" : "brak znalezisk")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.ink3)
                    .lineLimit(1)
            }
        }
        .card(padding: 10, radius: 12)
    }

    // MARK: Filters

    private var filterControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            PillSegmented(
                options: [
                    SegmentOption(id: "all", label: "Wszystko"),
                    SegmentOption(id: "vinted", label: "Vinted"),
                    SegmentOption(id: "olx", label: "OLX"),
                ],
                selected: model.platformFilter
            ) { value in
                model.setPlatform(value)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ChipToggle(title: "Nowe", active: model.onlyNew) {
                        model.setOnlyNew(!model.onlyNew)
                    }
                    ChipToggle(title: "Zapisane", active: model.onlyFavourites) {
                        model.setOnlyFavourites(!model.onlyFavourites)
                    }
                    if model.counts.unread > 0 {
                        Button {
                            model.markAllSeen()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "checkmark.circle")
                                    .font(.system(size: 11, weight: .semibold))
                                Text("Przeczytane · \(model.counts.unread)")
                                    .font(.system(size: 12.5, weight: .medium))
                            }
                            .foregroundStyle(Theme.ink2)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(Theme.surface, in: Capsule())
                            .overlay(Capsule().stroke(Theme.line, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                    sortMenu
                }
                .padding(.vertical, 1)
            }
        }
    }

    private func sortTitle(_ mode: String) -> String {
        switch mode {
        case "price_asc": return "Cena rosnąco"
        case "price_desc": return "Cena malejąco"
        case "oldest": return "Najstarsze"
        default: return "Najnowsze"
        }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sortowanie", selection: Binding(get: { model.sortMode }, set: { model.setSort($0) })) {
                Text("Najnowsze").tag("newest")
                Text("Cena rosnąco").tag("price_asc")
                Text("Cena malejąco").tag("price_desc")
                Text("Najstarsze").tag("oldest")
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 10.5, weight: .semibold))
                Text(sortTitle(model.sortMode))
                    .font(.system(size: 12.5, weight: .medium))
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
            }
            .foregroundStyle(Theme.ink2)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(Theme.surface, in: Capsule())
            .overlay(Capsule().stroke(Theme.line, lineWidth: 1))
        }
    }

    private var resultLine: some View {
        HStack {
            Text("\(model.feedTotal) \(Fmt.plural(model.feedTotal, "rzecz", "rzeczy", "rzeczy"))")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.ink3)
            Spacer()
        }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if model.feedItems.isEmpty {
            emptyState
        } else {
            FeedGrid(items: model.feedItems, sort: model.sortMode, onOpen: { selectedItem = $0 }, onHeart: { model.toggleFavourite($0) })
            if model.feedItems.count < model.feedTotal {
                Button {
                    model.loadMoreFeed()
                } label: {
                    Text("Pokaż więcej · \(model.feedTotal - model.feedItems.count)")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
        }
    }

    private var emptyState: some View {
        let hasActive = model.hunts.contains(where: { $0.enabled })
        let filtered = !model.searchQuery.isEmpty || model.onlyNew || model.onlyFavourites || model.platformFilter != "all"
        let title = filtered ? "Nic nie pasuje do filtra" : "Jeszcze nic tu nie ma"
        let message = hasActive
            ? "Radar sprawdza polowania co kilka sekund. Nowe rzeczy pojawią się tutaj same."
            : "Dodaj link do wyszukiwania Vinted albo OLX. Rzeczy pojawią się tutaj bez Discorda."
        let action: (() -> Void)? = filtered ? nil : { showAddHunt = true }
        return EmptyStateView(icon: "hanger", title: title, message: message,
                              buttonTitle: filtered ? nil : "Dodaj polowanie",
                              action: action)
    }
}
