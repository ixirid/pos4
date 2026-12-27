import SwiftUI

struct SaleView: View {
    @EnvironmentObject var store: Store
    @State private var search = ""
    @State private var category: UUID?
    @State private var favorites = false
    @State private var scanning = false
    @State private var showCart = false
    @State private var newItem: Item?
    @State private var scanNote = ""
    @State private var custom = false

    private var shown: [Item] {
        store.db.items.filter { item in
            (category == nil || item.categoryID == category) &&
            (!favorites || item.favorite) &&
            (search.isEmpty || item.name.localizedCaseInsensitiveContains(search)
             || item.sku.localizedCaseInsensitiveContains(search) || item.barcode.contains(search))
        }.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        NavStack {
            ScrollView {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        Chip(title: "Все", selected: category == nil && !favorites) { category = nil; favorites = false }
                        Chip(title: "★ Избранное", selected: favorites) { favorites = true; category = nil }
                        ForEach(store.db.categories) { c in
                            Chip(title: c.name, selected: category == c.id) { category = c.id; favorites = false }
                        }
                    }.padding(.horizontal)
                }
                if shown.isEmpty {
                    EmptyState(title: "Добавьте товары на вкладке «Товары»", icon: "shippingbox")
                } else if store.db.settings.listMode {
                    LazyVStack(spacing: 8) { ForEach(shown) { row($0) } }.padding(.horizontal)
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10),
                                             count: store.db.settings.columns), spacing: 10) {
                        ForEach(shown) { tile($0) }
                    }.padding(.horizontal)
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Касса")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, prompt: "Название, артикул, штрих-код")
            // Bluetooth-сканер в режиме клавиатуры: код + Enter
            .onSubmit(of: .search) {
                if let item = store.find(barcode: search) { store.add(item); search = "" }
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Menu {
                        IconButton("Отложить чек", "pause.circle") { store.holdCart() }
                            .disabled(store.cart.lines.isEmpty)
                        ForEach(store.db.openTickets) { t in
                            Button("\(t.date.formatted(date: .omitted, time: .shortened)) · \(store.money(store.totals(t).total))") {
                                store.resume(t)
                            }
                        }
                    } label: { Image(systemName: store.db.openTickets.isEmpty ? "tray" : "tray.full.fill") }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack {
                        Button { custom = true } label: { Image(systemName: "plus.circle") }
                        Button { scanNote = ""; scanning = true } label: { Image(systemName: "barcode.viewfinder") }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { if !store.cart.lines.isEmpty { cartBar } }
            .sheet(isPresented: $scanning) {
                ScannerSheet(note: scanNote) { code in
                    if let item = store.find(barcode: code) {
                        store.add(item)
                        scanNote = "Добавлено: \(item.name)"
                    } else if store.isManager {
                        scanning = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { newItem = Item(barcode: code) }
                    } else {
                        scanNote = "Не найден: \(code)"
                    }
                }
            }
            .sheet(item: $newItem) { ItemEditor(item: $0) }
            .sheet(isPresented: $showCart) { CartView() }
            .sheet(isPresented: $custom) { CustomAmountView() }
        }
    }

    private var cartBar: some View {
        Button { showCart = true } label: {
            HStack {
                Text("\(store.cart.lines.reduce(0) { $0 + $1.qty })")
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(.white.opacity(0.25), in: Capsule())
                Text("Чек")
                Spacer()
                Text(store.money(store.totals(store.cart).total)).monospacedDigit()
            }.padding(.horizontal, 18)
        }
        .buttonStyle(PrimaryButton())
        .padding(.horizontal).padding(.bottom, 8)
    }

    // чистый квадрат: фото или цвет, название и цена прямо на плитке
    private func tile(_ item: Item) -> some View {
        let photo = store.image(item.imageName)
        let shape = RoundedRectangle(cornerRadius: store.db.settings.corner, style: .continuous)
        return Button { store.add(item) } label: {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if let photo { Image(uiImage: photo).resizable().scaledToFill() }
                    else { Theme.color(item.color) }
                }
                .overlay(alignment: photo == nil ? .center : .bottom) {
                    VStack(spacing: 1) {
                        Text(item.name).font(.caption.weight(.semibold)).lineLimit(2)
                            .multilineTextAlignment(.center)
                        Text(store.money(item.price)).font(.caption2.bold())
                            .lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .foregroundColor(.white)
                    .padding(5)
                    .frame(maxWidth: .infinity)
                    .background(Color.black.opacity(photo == nil ? 0 : 0.55))
                }
                .overlay(alignment: .topTrailing) {
                    if item.trackStock {
                        Text("\(item.stock)").font(.caption2.bold()).foregroundColor(.white)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(item.stock <= item.lowStock ? Color.red : Color.black.opacity(0.45), in: Capsule())
                            .padding(4)
                    }
                }
                .clipShape(shape)
                .contentShape(shape)
        }.buttonStyle(.plain)
    }

    private func row(_ item: Item) -> some View {
        Button { store.add(item) } label: {
            HStack(spacing: 12) {
                ItemArt(item: item).frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 12))
                Text(item.name).lineLimit(2)
                Spacer()
                Text(store.money(item.price)).bold()
            }
            .padding(10)
            .background(Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: store.db.settings.corner))
        }.buttonStyle(.plain)
    }
}

struct CartView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var picking = false
    @State private var paying = false
    @State private var done: Receipt?
    @State private var cardMessage = ""

    var body: some View {
        NavStack {
            if let done {
                ReceiptDetail(receipt: done, justSold: true)
                    .toolbar { Button("Новая продажа") { dismiss() } }
            } else {
                cart
            }
        }
        .interactiveDismissDisabled(paying)
    }

    private func tapCard() {
        cardMessage = ""
        CardReader.shared.read(onError: { cardMessage = $0 }) { uid in
            guard let c = store.db.customers.first(where: { $0.cardID == uid }) else {
                cardMessage = "Карта не привязана ни к одному клиенту"
                return
            }
            store.cart.customerID = c.id
            store.cart.verifiedCard = true
        }
    }

    private var cart: some View {
        let t = store.totals(store.cart)
        let customer = store.customer(store.cart.customerID)
        return List {
            Section {
                ForEach($store.cart.lines) { $line in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(line.name)
                            Text(store.money(line.price)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Stepper("\(line.qty)", value: $line.qty, in: 1...9999).fixedSize()
                    }
                }.onDelete { store.cart.lines.remove(atOffsets: $0) }
            }
            Section {
                IconButton("Приложить карту клиента", "wave.3.right.circle") { tapCard() }
                if !cardMessage.isEmpty { Text(cardMessage).font(.footnote).foregroundColor(.red) }
                Button { picking = true } label: {
                    Label(customer.map { "\($0.name) · \($0.points.plain) баллов" } ?? "Выбрать клиента",
                          systemImage: "person.crop.circle.badge.plus")
                }
                if let customer {
                    Button("Убрать клиента", role: .destructive) {
                        store.cart.customerID = nil; store.cart.usePoints = false; store.cart.verifiedCard = nil
                    }
                }
                Picker("Скидка", selection: $store.cart.discountPercent) {
                    ForEach([0, 3, 5, 10, 15, 20, 30, 50] as [Decimal], id: \.self) { Text("\($0.plain) %").tag($0) }
                }.disabled(!store.isManager)
                TextField("Комментарий к чеку", text: $store.cart.note)
            }
            Section {
                InfoRow("Подытог", value: store.money(t.subtotal))
                if t.discount > 0 { InfoRow("Скидка", value: "−" + store.money(t.discount)) }
                if t.pointsUsed > 0 { InfoRow("Баллами", value: "−" + store.money(t.pointsUsed)) }
                if t.tax > 0 { InfoRow(store.db.settings.taxName, value: store.money(t.tax)) }
                InfoRow("Итого", value: store.money(t.total)).font(.title3.bold())
                if t.pointsEarned > 0 { InfoRow("Будет начислено", value: t.pointsEarned.plain) }
            }
        }
        .navigationTitle("Текущий чек")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) { Button("Закрыть") { dismiss() } }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("Очистить", role: .destructive) { store.cart = Ticket(); dismiss() }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button("Оплатить \(store.money(t.total))") { paying = true }
                .buttonStyle(PrimaryButton()).padding()
                .disabled(store.cart.lines.isEmpty)
        }
        .sheet(isPresented: $picking) {
            CustomerPicker {
                store.cart.customerID = $0.id
                store.cart.usePoints = false
                store.cart.verifiedCard = nil
            }
        }
        .sheet(isPresented: $paying) {
            PaymentView { method, received in
                done = store.pay(method: method, received: received)
                paying = false
            }
        }
    }
}

struct PaymentView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let onPay: (String, Decimal) -> Void
    @State private var method = ""
    @State private var received = ""
    @State private var askCustomer = false
    @State private var picking = false
    @State private var message = ""

    private let points = "Баллы"
    private var totals: Totals { store.totals(store.cart) }
    private var usingPoints: Bool { method == points }
    private var needsCash: Bool { (method == "Наличные" || usingPoints) && totals.total > 0 }
    private var amount: Decimal { !needsCash || received.isEmpty ? totals.total : .parse(received) }

    var body: some View {
        NavStack {
            Form {
                Section {
                    VStack(spacing: 2) {
                        Text(usingPoints ? "Осталось наличными" : "К оплате").font(.footnote).foregroundColor(.secondary)
                        Text(store.money(totals.total)).font(.system(size: 34, weight: .bold, design: .rounded))
                            .minimumScaleFactor(0.5).lineLimit(1)
                    }.frame(maxWidth: .infinity)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        if store.db.settings.loyaltyOn { option(points, "star.fill") { tapPoints() } }
                        ForEach(store.db.settings.payments, id: \.self) { name in
                            option(name, name == "Наличные" ? "banknote.fill" : "creditcard.fill") { choose(name) }
                        }
                    }.padding(.vertical, 4)
                    if !message.isEmpty { Text(message).font(.footnote).foregroundColor(.red) }
                }
                if usingPoints, let c = store.customer(store.cart.customerID) {
                    Section {
                        InfoRow(c.name, value: "баллов: \(c.points.plain)")
                        InfoRow("Спишется баллами", value: store.money(totals.pointsUsed))
                        InfoRow("Доплата наличными", value: store.money(totals.total))
                    }
                }
                if needsCash {
                    Section(header: Text("Получено наличными")) {
                        TextField(totals.total.plain, text: $received).keyboardType(.decimalPad).font(.title2)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach([500, 1000, 2000, 5000, 10000, 20000].filter { Decimal($0) >= totals.total }, id: \.self) { v in
                                    Chip(title: "\(v)", selected: false) { received = "\(v)" }
                                }
                            }
                        }
                        InfoRow("Сдача", value: store.money(max(0, amount - totals.total)))
                    }
                }
            }
            .navigationTitle("Оплата")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { store.cart.usePoints = false; dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(buttonTitle) {
                    // остаток после баллов идёт в кассу как наличные
                    onPay(usingPoints ? (totals.total > 0 ? "Наличные" : points) : method, amount)
                }
                .buttonStyle(PrimaryButton()).padding()
                .disabled(method.isEmpty || amount < totals.total)
            }
            .confirmationDialog("Клиент не выбран", isPresented: $askCustomer, titleVisibility: .visible) {
                Button("Отсканировать метку") { scanCard() }
                if !store.db.settings.cardRequired { Button("Выбрать вручную") { picking = true } }
            }
            .sheet(isPresented: $picking) {
                CustomerPicker {
                    store.cart.customerID = $0.id
                    store.cart.verifiedCard = nil
                    usePoints()
                }
            }
            .onAppear { store.cart.usePoints = false }
        }
        .interactiveDismissDisabled()
    }

    private var buttonTitle: String {
        if method.isEmpty { return "Выберите способ оплаты" }
        if usingPoints && totals.total == 0 { return "Списать \(totals.pointsUsed.plain) баллов" }
        return "Принять \(store.money(totals.total))"
    }

    private func option(_ name: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.title3)
                Text(name).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 58)
            .foregroundColor(method == name ? .white : .primary)
            .background(method == name ? Color.accentColor : Color(.tertiarySystemFill),
                        in: RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(.plain)
    }

    private func choose(_ name: String) {
        message = ""
        received = ""
        store.cart.usePoints = false
        method = name
    }

    private func tapPoints() {
        message = ""
        if store.cart.customerID == nil { askCustomer = true }
        else if store.db.settings.cardRequired && store.cart.verifiedCard != true { scanCard() }
        else { usePoints() }
    }

    private func scanCard() {
        CardReader.shared.read(onError: { message = $0 }) { uid in
            guard let c = store.db.customers.first(where: { $0.cardID == uid }) else {
                message = "Метка не привязана ни к одному клиенту"
                return
            }
            store.cart.customerID = c.id
            store.cart.verifiedCard = true
            usePoints()
        }
    }

    private func usePoints() {
        received = ""
        guard let c = store.customer(store.cart.customerID), c.points > 0 else {
            choose("")
            message = "У клиента нет баллов"
            return
        }
        message = ""
        method = points
        store.cart.usePoints = true
    }
}
