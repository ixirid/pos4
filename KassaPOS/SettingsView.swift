import SwiftUI
import UniformTypeIdentifiers

struct MoreView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        NavStack {
            List {
                Section {
                    InfoRow(store.current?.name ?? "", value: store.current?.role.title ?? "")
                    IconButton("Заблокировать", "lock.fill") { store.current = nil }
                }
                if store.isManager {
                    NavigationLink { ReportsView() } label: { Label("Отчёты", systemImage: "chart.bar.fill") }
                }
                NavigationLink { ShiftView() } label: { Label("Смена и наличные", systemImage: "banknote.fill") }
                NavigationLink { PrinterView() } label: { Label("Принтер", systemImage: "printer.fill") }
                if store.isOwner {
                    Section("Настройки") {
                        NavigationLink { EmployeesView() } label: { Label("Сотрудники", systemImage: "person.badge.key.fill") }
                        NavigationLink { StoreSettings() } label: { Label("Магазин и чек", systemImage: "storefront.fill") }
                        NavigationLink { SalesSettings() } label: { Label("Налоги, оплата, лояльность", systemImage: "creditcard.fill") }
                        NavigationLink { DesignSettings() } label: { Label("Оформление", systemImage: "paintpalette.fill") }
                        NavigationLink { BackupView() } label: { Label("Резервная копия", systemImage: "externaldrive.fill") }
                    }
                }
            }.navigationTitle("Ещё")
        }
    }
}

struct PrinterView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var printer: PrinterManager

    var body: some View {
        let kind = store.db.settings.printer.kind
        return Form {
            Picker("Тип принтера", selection: $store.db.settings.printer.kind) {
                ForEach(PrinterKind.allCases) { Text($0.title).tag($0) }
            }
            if kind == .yhk || kind == .escpos {
                Section("Устройство") {
                    InfoRow("Выбран", value: store.db.settings.printer.deviceName.isEmpty ? "—" : store.db.settings.printer.deviceName)
                    IconButton("Найти принтеры", "magnifyingglass") { printer.scan() }
                    ForEach(printer.devices.filter { kind != .yhk || $0.name.hasPrefix("YHK") }) { d in
                        Button(d.name) {
                            store.db.settings.printer.deviceID = d.id
                            store.db.settings.printer.deviceName = d.name
                            printer.stopScan()
                            printer.status = "Выбран \(d.name)"
                        }
                    }
                }
            }
            if kind == .network {
                Section("Сеть") {
                    TextField("IP-адрес", text: $store.db.settings.printer.host).keyboardType(.numbersAndPunctuation)
                    TextField("Порт", value: $store.db.settings.printer.port, format: .number.grouping(.never))
                }
            }
            Section("Печать") {
                if kind == .yhk {
                    Picker("Плотность", selection: $store.db.settings.printer.density) {
                        ForEach([5, 10, 12, 15, 18, 20, 25, 30], id: \.self) { Text("\($0)").tag($0) }
                    }
                    Toggle("Прошивка ниже 1.19", isOn: $store.db.settings.printer.oldFirmware)
                } else {
                    Picker("Ширина ленты", selection: $store.db.settings.printer.width) {
                        Text("58 мм").tag(384); Text("80 мм").tag(576)
                    }
                }
                if kind != .airprint {
                    Stepper("Копий: \(store.db.settings.printer.copies)", value: $store.db.settings.printer.copies, in: 1...5)
                }
                Toggle("Печатать сразу после оплаты", isOn: $store.db.settings.printer.autoPrint)
                IconButton("Пробный чек", "printer") { test() }.disabled(printer.busy)
                Stepper("Отступ после чека: \(store.db.settings.printer.feed)", value: $store.db.settings.printer.feed, in: 1...6)
                if !printer.status.isEmpty { Text(printer.status).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("Принтер")
        .onChange(of: kind) { new in if new == .yhk { store.db.settings.printer.width = 384 } }
        .onDisappear { printer.stopScan() }
    }

    private func test() {
        let line = Line(name: "Проверка: РЯ F 123", price: 100, cost: 0)
        let r = Receipt(number: 0, lines: [line], subtotal: 100, discount: 0, pointsUsed: 0, pointsEarned: 0,
                        pointsBalance: 0, tax: 0, total: 100, payment: "Наличные", received: 100, change: 0,
                        customerName: "", cashier: store.current?.name ?? "", note: "")
        let img = ReceiptImage.render(r, settings: store.db.settings, logo: store.image(store.db.settings.logoName))
        printer.printImage(img, settings: store.db.settings.printer)
    }
}

struct EmployeesView: View {
    @EnvironmentObject var store: Store
    @State private var editing: Employee?
    var body: some View {
        List(store.db.employees) { e in
            Button { editing = e } label: { InfoRow(e.name, value: e.role.title) }.buttonStyle(.plain)
        }
        .navigationTitle("Сотрудники")
        .toolbar { Button { editing = Employee() } label: { Image(systemName: "plus") } }
        .sheet(item: $editing) { EmployeeEditor(employee: $0) }
    }
}

struct EmployeeEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State var employee: Employee
    @State private var pin = ""

    private var exists: Bool { store.db.employees.contains { $0.id == employee.id } }
    private var lastOwner: Bool {
        store.db.employees.filter { $0.role == .owner }.map(\.id) == [employee.id]
    }
    private var taken: Bool {
        store.db.employees.contains { $0.id != employee.id && $0.pinHash == Store.hash(pin) }
    }
    private var valid: Bool {
        !employee.name.isEmpty && !taken && (pin.count == 4 || (pin.isEmpty && exists))
    }

    var body: some View {
        NavStack {
            Form {
                TextField("Имя", text: $employee.name)
                Picker("Роль", selection: $employee.role) {
                    ForEach(Role.allCases) { Text($0.title).tag($0) }
                }.disabled(lastOwner)
                Section {
                    SecureField(exists ? "Новый PIN (если менять)" : "PIN, 4 цифры", text: $pin)
                        .keyboardType(.numberPad)
                        .onChange(of: pin) { v in pin = String(v.filter { "0123456789".contains($0) }.prefix(4)) }
                    if taken { Text("Такой PIN уже занят").foregroundStyle(.red) }
                } footer: {
                    Text("Кассир: продажи, чеки, клиенты. Менеджер: ещё товары, скидки, возвраты, отчёты. Владелец: всё.")
                }
                if exists && !lastOwner && employee.id != store.current?.id {
                    Button("Удалить сотрудника", role: .destructive) {
                        store.db.employees.removeAll { $0.id == employee.id }
                        dismiss()
                    }
                }
            }
            .navigationTitle("Сотрудник")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        if !pin.isEmpty { employee.pinHash = Store.hash(pin) }
                        if let i = store.db.employees.firstIndex(where: { $0.id == employee.id }) { store.db.employees[i] = employee }
                        else { store.db.employees.append(employee) }
                        if employee.id == store.current?.id { store.current = employee }
                        dismiss()
                    }.disabled(!valid)
                }
            }
        }
    }
}

struct StoreSettings: View {
    @EnvironmentObject var store: Store
    @State private var pickFrom: PickSource?
    var body: some View {
        Form {
            Section("Магазин") {
                TextField("Название", text: $store.db.settings.storeName)
                TextField("Адрес", text: $store.db.settings.address)
                TextField("Телефон", text: $store.db.settings.phone)
                TextField("Валюта", text: $store.db.settings.currency)
            }
            Section("Чек") {
                if let logo = store.image(store.db.settings.logoName) {
                    Image(uiImage: logo).resizable().scaledToFit().frame(height: 80)
                    Button("Убрать логотип", role: .destructive) { store.db.settings.logoName = nil }
                }
                IconButton("Выбрать логотип", "photo") { pickFrom = .library }.buttonStyle(.borderless)
                TextField("Текст сверху", text: $store.db.settings.header)
                TextField("Текст снизу", text: $store.db.settings.footer)
                TextField("QR-код: ссылка или текст", text: $store.db.settings.qrText)
                Picker("Шрифт", selection: $store.db.settings.receiptSize) {
                    Text("Мелкий").tag(0); Text("Средний").tag(1); Text("Крупный").tag(2)
                }.pickerStyle(.segmented)
            }
            Section(header: Text("Что печатать")) {
                Toggle("Логотип", isOn: $store.db.settings.showLogo)
                Toggle("Название магазина", isOn: $store.db.settings.showStoreName)
                Toggle("Номер и дата", isOn: $store.db.settings.showNumber)
                Toggle("Клиент", isOn: $store.db.settings.showCustomer)
                Toggle("Цена за штуку", isOn: $store.db.settings.showUnitPrice)
                Toggle("Налог", isOn: $store.db.settings.showTax)
                Toggle("Оплата и сдача", isOn: $store.db.settings.showPayment)
                Toggle("Баллы", isOn: $store.db.settings.showBonus)
                Toggle("Разделители", isOn: $store.db.settings.showLines)
            }
            Section(header: Text("Как будет выглядеть")) {
                Image(uiImage: preview).resizable().scaledToFit().frame(maxWidth: 260)
                    .background(Color.white).frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("Магазин и чек")
        .fullScreenCover(item: $pickFrom) { source in
            ImagePicker(source: source) { store.db.settings.logoName = store.saveImage($0) }.ignoresSafeArea()
        }
    }

    private var preview: UIImage {
        let line = Line(name: "Капучино", price: 700, cost: 0, qty: 2)
        let r = Receipt(number: 1, lines: [line], subtotal: 1400, discount: 0, pointsUsed: 0, pointsEarned: 70,
                        pointsBalance: 410, tax: 150, total: 1400, payment: "Наличные", received: 2000, change: 600,
                        customerName: "Айгерим", cashier: "", note: "")
        return ReceiptImage.render(r, settings: store.db.settings, logo: store.image(store.db.settings.logoName))
    }
}

struct SalesSettings: View {
    @EnvironmentObject var store: Store
    @State private var newPayment = ""
    var body: some View {
        Form {
            Section("Налог") {
                TextField("Название", text: $store.db.settings.taxName)
                DecimalField(title: "Ставка, %", value: $store.db.settings.taxPercent)
                Toggle("Уже включён в цену", isOn: $store.db.settings.taxIncluded)
            }
            Section("Способы оплаты") {
                ForEach(store.db.settings.payments, id: \.self) { Text($0) }
                    .onDelete { if store.db.settings.payments.count > $0.count { store.db.settings.payments.remove(atOffsets: $0) } }
                HStack {
                    TextField("Новый способ", text: $newPayment)
                    Button("Добавить") { store.db.settings.payments.append(newPayment); newPayment = "" }
                        .disabled(newPayment.isEmpty || store.db.settings.payments.contains(newPayment))
                }
            }
            Section("Лояльность") {
                Toggle("Бонусная программа", isOn: $store.db.settings.loyaltyOn)
                DecimalField(title: "Начислять, % от чека", value: $store.db.settings.earnPercent)
                DecimalField(title: "Оплата баллами, макс. %", value: $store.db.settings.pointsLimit)
                Toggle("Списывать только по NFC-карте", isOn: $store.db.settings.cardRequired)
            }
        }.navigationTitle("Продажи")
    }
}

struct DesignSettings: View {
    @EnvironmentObject var store: Store
    var body: some View {
        Form {
            Section("Цвет") { ColorDots(selection: $store.db.settings.accent) }
            Picker("Тема", selection: $store.db.settings.theme) {
                Text("Как в системе").tag(0); Text("Светлая").tag(1); Text("Тёмная").tag(2)
            }
            Section("Экран кассы") {
                Toggle("Список вместо плиток", isOn: $store.db.settings.listMode)
                Stepper("Плиток в ряд: \(store.db.settings.columns)", value: $store.db.settings.columns, in: 2...4)
                InfoRow("Скругление") { Slider(value: $store.db.settings.corner, in: 0...30) }
            }
        }.navigationTitle("Оформление")
    }
}

struct BackupView: View {
    @EnvironmentObject var store: Store
    @State private var url: URL?
    @State private var importing = false
    @State private var picked: URL?
    @State private var message = ""
    var body: some View {
        Form {
            Section {
                Button("Создать копию") { url = store.makeBackup(); message = url == nil ? "Не получилось" : "Копия готова" }
                if let url { Button("Сохранить файл") { Share.present(url) } }
                Button("Восстановить из файла") { importing = true }
                if !message.isEmpty { Text(message) }
            } footer: {
                Text("Все данные лежат только на этом телефоне. Делайте копию регулярно.")
            }
        }
        .navigationTitle("Резервная копия")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            if case .success(let file) = result { picked = file }
        }
        .confirmationDialog("Заменить все текущие данные?",
                            isPresented: Binding(get: { picked != nil }, set: { if !$0 { picked = nil } }),
                            titleVisibility: .visible) {
            Button("Заменить", role: .destructive) {
                if let picked, !store.restore(from: picked) { message = "Файл не подходит" }
                picked = nil
            }
        }
    }
}
