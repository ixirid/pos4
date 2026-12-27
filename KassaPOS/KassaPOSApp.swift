import SwiftUI

@main
struct KassaPOSApp: App {
    @StateObject private var store = Store()
    @StateObject private var printer = PrinterManager()
    @Environment(\.scenePhase) private var phase

    private var scheme: ColorScheme? {
        switch store.db.settings.theme {
        case 1: return .light
        case 2: return .dark
        default: return nil
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if store.current == nil { LockView() } else { MainView() }
            }
            .environmentObject(store)
            .environmentObject(printer)
            .accentColor(Theme.color(store.db.settings.accent))
            .tint(Theme.color(store.db.settings.accent))
            .preferredColorScheme(scheme)
            .onChange(of: phase) { p in if p != .active { store.saveNow() } }
        }
    }
}

struct MainView: View {
    var body: some View {
        TabView {
            SaleView().tabItem { Label("Касса", systemImage: "cart.fill") }
            ReceiptsView().tabItem { Label("Чеки", systemImage: "doc.text.fill") }
            ItemsView().tabItem { Label("Товары", systemImage: "square.grid.2x2.fill") }
            CustomersView().tabItem { Label("Клиенты", systemImage: "person.2.fill") }
            MoreView().tabItem { Label("Ещё", systemImage: "ellipsis.circle.fill") }
        }
    }
}

struct LockView: View {
    @EnvironmentObject var store: Store
    @State private var pin = ""
    @State private var wrong = false

    var body: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "bag.fill").font(.system(size: 44)).foregroundColor(.accentColor)
            Text(store.db.settings.storeName).font(.title.bold())
            Text(wrong ? "Неверный PIN" : "Введите PIN").foregroundStyle(wrong ? .red : .secondary)
            HStack(spacing: 18) {
                ForEach(0..<4, id: \.self) { i in
                    Circle().fill(i < pin.count ? Color.accentColor : Color.gray.opacity(0.25))
                        .frame(width: 16, height: 16)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(66), spacing: 22), count: 3), spacing: 10) {
                ForEach(["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", "⌫"], id: \.self) { key in
                    if key.isEmpty { Color.clear.frame(height: 66) } else {
                        Button { tap(key) } label: {
                            Text(key).font(.system(.title, design: .rounded))
                                .frame(width: 66, height: 66)
                                .background(Color(.secondarySystemBackground), in: Circle())
                        }.buttonStyle(.plain)
                    }
                }
            }
            if store.db.employees.contains(where: { $0.pinHash == Store.hash("1234") }) {
                Text("Первый вход: 1234. Смените PIN в «Ещё → Сотрудники».")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            if let e = store.loadError { Text(e).font(.footnote).foregroundStyle(.red) }
            Spacer()
        }.padding()
    }

    private func tap(_ key: String) {
        wrong = false
        if key == "⌫" { if !pin.isEmpty { pin.removeLast() }; return }
        pin += key
        if pin.count == 4 {
            if !store.login(pin) {
                wrong = true
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
            pin = ""
        }
    }
}
