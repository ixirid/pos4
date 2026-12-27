import SwiftUI

extension Store {
    var openShift: Shift? { db.shifts.last { $0.closed == nil } }

    func expectedCash(_ s: Shift) -> Decimal {
        let end = s.closed ?? Date()
        func inside(_ d: Date) -> Bool { d >= s.opened && d <= end }
        var sum = s.startCash + s.moves.reduce(Decimal(0)) { $0 + $1.amount }
        for r in db.receipts where r.payment == "Наличные" {
            if inside(r.date) { sum += r.total }
            if let back = r.refundDate, inside(back) { sum -= r.total }
        }
        return sum
    }
}

struct ShiftView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var printer: PrinterManager
    @State private var amount: Decimal = 0
    @State private var note = ""
    @State private var reset = 0

    var body: some View {
        Form {
            if let shift = store.openShift {
                Section(header: Text("Смена открыта")) {
                    InfoRow("Открыта", value: shift.opened.formatted(date: .numeric, time: .shortened))
                    InfoRow("Наличных в начале", value: store.money(shift.startCash))
                    InfoRow("Должно быть сейчас", value: store.money(store.expectedCash(shift)))
                }
                Section(header: Text("Внесение, изъятие, закрытие")) {
                    DecimalField(title: "Сумма", value: $amount).id(reset)
                    TextField("Комментарий", text: $note)
                    Button("Внести в кассу") { move(amount) }.disabled(amount <= 0)
                    Button("Изъять из кассы") { move(-amount) }.disabled(amount <= 0)
                    Button("Закрыть смену (сумма = посчитано)", role: .destructive) { close() }
                }
            } else {
                Section(header: Text("Новая смена")) {
                    DecimalField(title: "Наличных в кассе", value: $amount).id(reset)
                    Button("Открыть смену") {
                        store.db.shifts.append(Shift(startCash: amount))
                        clear()
                    }
                }
            }
            Section(header: Text("Закрытые смены, нажмите для печати")) {
                ForEach(store.db.shifts.filter { $0.closed != nil }.reversed()) { s in
                    Button { report(s) } label: {
                        InfoRow(s.opened.formatted(date: .numeric, time: .shortened),
                                value: "разница " + store.money((s.counted ?? 0) - store.expectedCash(s)))
                    }
                }
                if !printer.status.isEmpty { Text(printer.status).foregroundColor(.secondary) }
            }
        }.navigationTitle("Смена")
    }

    private func clear() { amount = 0; note = ""; reset += 1 }
    private func move(_ value: Decimal) {
        guard let i = store.db.shifts.lastIndex(where: { $0.closed == nil }) else { return }
        store.db.shifts[i].moves.append(CashMove(amount: value, note: note))
        clear()
    }
    private func close() {
        guard let i = store.db.shifts.lastIndex(where: { $0.closed == nil }) else { return }
        store.db.shifts[i].closed = Date()
        store.db.shifts[i].counted = amount
        report(store.db.shifts[i])
        clear()
    }
    private func report(_ s: Shift) {
        let expected = store.expectedCash(s)
        var rows: [(String, String)] = [
            ("Открыта", s.opened.formatted(date: .numeric, time: .shortened)),
            ("Закрыта", s.closed?.formatted(date: .numeric, time: .shortened) ?? "-"),
            ("В начале", store.money(s.startCash))]
        rows += s.moves.map { ($0.note.isEmpty ? ($0.amount > 0 ? "Внесение" : "Изъятие") : $0.note, store.money($0.amount)) }
        rows += [("Ожидалось", store.money(expected)), ("Посчитано", store.money(s.counted ?? 0)),
                 ("Разница", store.money((s.counted ?? 0) - expected))]
        printer.printImage(ReceiptImage.table("Отчёт смены", rows, width: store.db.settings.printer.width),
                           settings: store.db.settings.printer)
    }
}

struct CustomAmountView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var price: Decimal = 0

    var body: some View {
        NavStack {
            Form {
                TextField("Название", text: $name)
                DecimalField(title: "Цена", value: $price)
                Button("Добавить в чек") {
                    store.cart.lines.append(Line(name: name.isEmpty ? "Товар" : name, price: price, cost: 0))
                    dismiss()
                }.disabled(price <= 0)
            }
            .navigationTitle("Свободная сумма")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } } }
        }
    }
}
