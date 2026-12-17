import SwiftUI

struct FavouritesView: View {
    @EnvironmentObject var model: AppModel
    @State private var selectedItem: Item?

    private let columns = [
        GridItem(.flexible(), spacing: 12, alignment: .top),
        GridItem(.flexible(), spacing: 12, alignment: .top),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Ulubione")
                            .font(.system(size: 32, weight: .bold))
                            .foregroundStyle(Theme.ink)
                        Text("\(model.favouriteItems.count) \(Fmt.plural(model.favouriteItems.count, "rzecz", "rzeczy", "rzeczy")) · zapisane sercem zostają poza oknem 400")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.ink2)
                    }

                    if model.favouriteItems.isEmpty {
                        EmptyStateView(
                            icon: "heart",
                            title: "Nie masz jeszcze ulubionych",
                            message: "Kliknij serce na dowolnej rzeczy. Zapisane rzeczy nigdy nie znikają przy przewijaniu okna 400. Synchronizacja z kontem Vinted jest dostępna w wersji desktopowej."
                        )
                    } else {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                            ForEach(model.favouriteItems) { item in
                                ItemTile(
                                    item: item,
                                    onOpen: { selectedItem = item },
                                    onHeart: { model.toggleFavourite(item) }
                                )
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 28)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $selectedItem) { item in
                ItemDetailView(itemId: item.id, fallback: item).environmentObject(model)
            }
        }
    }
}
