import SwiftUI
import CryptoKit

struct Totals {
    var subtotal: Decimal = 0
    var discount: Decimal = 0
    var pointsUsed: Decimal = 0
    var tax: Decimal = 0
    var total: Decimal = 0
    var pointsEarned: Decimal = 0
}

extension Decimal {
    func rounded(_ scale: Int = 2) -> Decimal {
        var value = self, result = Decimal()
        NSDecimalRound(&result, &value, scale, .plain)
        return result
    }
    static func parse(_ text: String) -> Decimal {
        let clean = text.replacingOccurrences(of: ",", with: ".").filter { "0123456789.".contains($0) }
        return Decimal(string: clean, locale: Locale(identifier: "en_US_POSIX")) ?? 0
    }
    var plain: String {
        formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "ru_RU")))
    }
}

final class Store: ObservableObject {
    @Published var db: Database { didSet { scheduleSave() } }
    @Published var cart = Ticket()
    @Published var current: Employee?
    @Published var loadError: String?

    private var pending: DispatchWorkItem?
    private let images = NSCache<NSString, UIImage>()

    static var folder: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    private var file: URL { Self.folder.appendingPathComponent("db.json") }

    init() {
        let url = Self.folder.appendingPathComponent("db.json")
        var loaded: Database?
        var problem: String?
        if let data = try? Data(contentsOf: url) {
            do { loaded = try Self.decode(data) }
            catch {
                // не затираем повреждённую базу: сохраняем копию
                try? data.write(to: Self.folder.appendingPathComponent("db-broken-\(Int(Date().timeIntervalSince1970)).json"))
                problem = "База не прочиталась, копия сохранена в файлах приложения."
            }
        }
        if let loaded { db = loaded } else {
            var fresh = Database()
            fresh.employees = [Employee(name: "Владелец", role: .owner, pinHash: Self.hash("1234"))]
            fresh.categories = [Category(name: "Напитки", color: 0), Category(name: "Еда", color: 1)]
            db = fresh
        }
        loadError = problem
    }

    // если в новой версии появились поля, берём для них значения по умолчанию
    static func decode(_ data: Data) throws -> Database {
        if let db = try? JSONDecoder().decode(Database.self, from: data) { return db }
        func merge(_ base: Any, _ over: Any) -> Any {
            guard var b = base as? [String: Any], let o = over as? [String: Any] else { return over }
            for (k, v) in o { b[k] = b[k].map { merge($0, v) } ?? v }
            return b
        }
        let defaults = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Database()))
        let merged = merge(defaults, try JSONSerialization.jsonObject(with: data))
        return try JSONDecoder().decode(Database.self, from: JSONSerialization.data(withJSONObject: merged))
    }

    // MARK: сохранение
    private func scheduleSave() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }
    func saveNow() {
        pending?.cancel()
        guard let data = try? JSONEncoder().encode(db) else { return }
        try? data.write(to: file, options: .atomic)
    }

    // MARK: сотрудники
    static func hash(_ pin: String) -> String {
        SHA256.hash(data: Data(pin.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    func login(_ pin: String) -> Bool {
        guard let e = db.employees.first(where: { $0.pinHash == Self.hash(pin) }) else { return false }
        current = e
        return true
    }
    var isManager: Bool { current?.role != .cashier }
    var isOwner: Bool { current?.role == .owner }

    // MARK: деньги
    func money(_ v: Decimal) -> String { "\(v.plain) \(db.settings.currency)" }

    func customer(_ id: UUID?) -> Customer? { db.customers.first { $0.id == id } }

    func totals(_ t: Ticket) -> Totals {
        let s = db.settings
        var r = Totals()
        r.subtotal = t.lines.reduce(0) { $0 + $1.total }
        r.discount = (r.subtotal * t.discountPercent / 100).rounded()
        var due = r.subtotal - r.discount
        if s.loyaltyOn, t.usePoints, !s.cardRequired || t.verifiedCard == true, let c = customer(t.customerID) {
            r.pointsUsed = max(0, min(c.points, (due * s.pointsLimit / 100).rounded()))
            due -= r.pointsUsed
        }
        let taxable = t.lines.filter(\.taxable).reduce(Decimal(0)) { $0 + $1.total }
        if s.taxPercent > 0, r.subtotal > 0 {
            let base = due * taxable / r.subtotal
            if s.taxIncluded {
                r.tax = (base * s.taxPercent / (100 + s.taxPercent)).rounded()
            } else {
                r.tax = (base * s.taxPercent / 100).rounded()
                due += r.tax
            }
        }
        r.total = due.rounded()
        if s.loyaltyOn, t.customerID != nil { r.pointsEarned = (r.total * s.earnPercent / 100).rounded(0) }
        return r
    }

    // MARK: корзина
    func add(_ item: Item) {
        if let i = cart.lines.firstIndex(where: { $0.itemID == item.id && $0.price == item.price }) {
            cart.lines[i].qty += 1
        } else {
            cart.lines.append(Line(itemID: item.id, name: item.name, price: item.price,
                                   cost: item.cost, taxable: item.taxable))
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    func find(barcode: String) -> Item? {
        // UPC-A читается камерой как EAN-13 с ведущим нулём
        func norm(_ s: String) -> String { String(s.trimmingCharacters(in: .whitespaces).drop { $0 == "0" }) }
        let code = norm(barcode)
        guard !code.isEmpty else { return nil }
        return db.items.first { norm($0.barcode) == code }
    }

    func holdCart() {
        guard !cart.lines.isEmpty else { return }
        cart.date = Date()
        db.openTickets.append(cart)
        cart = Ticket()
    }
    func resume(_ t: Ticket) {
        holdCart()
        cart = t
        db.openTickets.removeAll { $0.id == t.id }
    }

    // MARK: продажа и возврат
    func pay(method: String, received: Decimal) -> Receipt? {
        guard !cart.lines.isEmpty else { return nil }
        let t = totals(cart)
        guard received >= t.total else { return nil }
        var new = db
        var balance: Decimal = 0
        var name = ""
        if let i = new.customers.firstIndex(where: { $0.id == cart.customerID }) {
            new.customers[i].points += t.pointsEarned - t.pointsUsed
            new.customers[i].visits += 1
            new.customers[i].spent += t.total
            balance = new.customers[i].points
            name = new.customers[i].name
        }
        for line in cart.lines {
            if let i = new.items.firstIndex(where: { $0.id == line.itemID }), new.items[i].trackStock {
                new.items[i].stock -= line.qty
            }
        }
        let receipt = Receipt(number: new.nextNumber, lines: cart.lines, subtotal: t.subtotal,
            discount: t.discount, pointsUsed: t.pointsUsed, pointsEarned: t.pointsEarned,
            pointsBalance: balance, tax: t.tax, total: t.total, payment: method, received: received,
            change: received - t.total, customerID: cart.customerID, customerName: name,
            cashier: current?.name ?? "", note: cart.note)
        new.nextNumber += 1
        new.receipts.insert(receipt, at: 0)
        db = new
        cart = Ticket()
        saveNow()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        return receipt
    }

    func refund(_ id: UUID) {
        var new = db
        guard let r = new.receipts.firstIndex(where: { $0.id == id }), !new.receipts[r].refunded else { return }
        let receipt = new.receipts[r]
        new.receipts[r].refunded = true
        new.receipts[r].refundDate = Date()
        if let i = new.customers.firstIndex(where: { $0.id == receipt.customerID }) {
            new.customers[i].points += receipt.pointsUsed - receipt.pointsEarned
            new.customers[i].visits -= 1
            new.customers[i].spent -= receipt.total
        }
        for line in receipt.lines {
            if let i = new.items.firstIndex(where: { $0.id == line.itemID }), new.items[i].trackStock {
                new.items[i].stock += line.qty
            }
        }
        db = new
        saveNow()
    }

    // MARK: картинки
    private func imageURL(_ name: String) -> URL { Self.folder.appendingPathComponent(name) }
    func image(_ name: String?) -> UIImage? {
        guard let name else { return nil }
        if let cached = images.object(forKey: name as NSString) { return cached }
        guard let img = UIImage(contentsOfFile: imageURL(name).path) else { return nil }
        images.setObject(img, forKey: name as NSString)
        return img
    }
    func saveImage(_ data: Data) -> String? {
        guard let img = UIImage(data: data), img.size.width > 0 else { return nil }
        let k = min(1, 700 / max(img.size.width, img.size.height))
        let size = CGSize(width: img.size.width * k, height: img.size.height * k)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            img.draw(in: CGRect(origin: .zero, size: size))
        }
        let name = "img-\(UUID().uuidString).jpg"
        guard let jpg = small.jpegData(compressionQuality: 0.8),
              (try? jpg.write(to: imageURL(name))) != nil else { return nil }
        return name
    }

    // MARK: резервная копия
    private struct Backup: Codable { var db: Database; var images: [String: Data] }

    func makeBackup() -> URL? {
        var files: [String: Data] = [:]
        for name in db.items.compactMap(\.imageName) + [db.settings.logoName].compactMap({ $0 }) {
            files[name] = try? Data(contentsOf: imageURL(name))
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("KassaPOS-backup.json")
        guard let data = try? JSONEncoder().encode(Backup(db: db, images: files)),
              (try? data.write(to: url)) != nil else { return nil }
        return url
    }
    func restore(from url: URL) -> Bool {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url),
              let b = try? JSONDecoder().decode(Backup.self, from: data) else { return false }
        for (name, bytes) in b.images { try? bytes.write(to: imageURL((name as NSString).lastPathComponent)) }
        db = b.db
        cart = Ticket()
        current = nil
        saveNow()
        return true
    }
}
