import SwiftUI

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab = 0
    @State private var didSetup = false

    var body: some View {
        TabView(selection: $selectedTab) {
            TodayView()
                .tabItem { Label("Dzisiaj", systemImage: "square.grid.2x2") }
                .tag(0)
            HuntsView()
                .tabItem { Label("Polowania", systemImage: "scope") }
                .tag(1)
            FavouritesView()
                .tabItem { Label("Ulubione", systemImage: "heart") }
                .tag(2)
            FinanceView()
                .tabItem { Label("Finanse", systemImage: "chart.line.uptrend.xyaxis") }
                .tag(3)
            DraftsView()
                .tabItem { Label("Szkice", systemImage: "photo.on.rectangle.angled") }
                .tag(4)
        }
        .tint(Theme.accent)
        .environment(\.locale, Locale(identifier: "pl_PL"))
        .toastOverlay()
        .onAppear {
            guard !didSetup else { return }
            didSetup = true
            let screen = UserDefaults.standard.string(forKey: "wieszakScreen") ?? ""
            switch screen {
            case "hunts", "add-hunt", "edit-hunt":
                selectedTab = 1
            case "favourites":
                selectedTab = 2
            case "finance", "add-purchase", "add-sale", "add-bundle":
                selectedTab = 3
            case "drafts":
                selectedTab = 4
            default:
                selectedTab = 0
            }
            if !model.isDemo {
                model.startMonitoring()
                model.scheduleBackgroundRefresh()
            }
            Task { await model.refreshNotificationStatus() }
        }
        .onChange(of: scenePhase) { _, phase in
            model.handleScenePhase(phase)
        }
    }
}

struct ToastOverlayModifier: ViewModifier {
    @EnvironmentObject var model: AppModel

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if let toast = model.toast {
                    ToastView(toast: toast)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .zIndex(10)
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.86), value: model.toast)
    }
}

extension View {
    func toastOverlay() -> some View {
        modifier(ToastOverlayModifier())
    }
}
