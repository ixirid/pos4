import Foundation

enum Role: String, Codable, CaseIterable, Identifiable {
    case owner, manager, cashier
    var id: String { rawValue }
    var title: String {
        switch self {
        case .owner: return "Владелец"
        case .manager: return "Менеджер"
        case .cashier: return "Кассир"
        }
    }
}

struct Employee: Codable, Identifiable, Hashable {
    var id = UUID()
    var name = ""
    var role = Role.cashier
    var pinHash = ""
}

struct Category: Codable, Identifiable, Hashable {
    var id = UUID()
    var name = ""
    var color = 0
}

struct Item: Codable, Identifiable, Hashable {
    var id = UUID()
    var name = ""
    var categoryID: UUID?
    var price: Decimal = 0
    var cost: Decimal = 0
    var sku = ""
    var barcode = ""
    var trackStock = false
    var stock = 0
    var lowStock = 0
    var imageName: String?
    var color = 0
    var favorite = false
    var taxable = true
}

struct Customer: Codable, Identifiable, Hashable {
    var id = UUID()
    var name = ""
    var phone = ""
    var note = ""
    var points: Decimal = 0
    var visits = 0
    var spent: Decimal = 0
    var cardID: String?
}

struct Line: Codable, Identifiable, Hashable {
    var id = UUID()
    var itemID: UUID?
    var name: String
    var price: Decimal
    var cost: Decimal
    var qty = 1
    var taxable = true
    var total: Decimal { price * Decimal(qty) }
}

struct Ticket: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    var lines: [Line] = []
    var customerID: UUID?
    var discountPercent: Decimal = 0
    var usePoints = false
    var note = ""
    var verifiedCard: Bool?
}

struct Receipt: Codable, Identifiable {
    var id = UUID()
    var number: Int
    var date = Date()
    var lines: [Line]
    var subtotal: Decimal
    var discount: Decimal
    var pointsUsed: Decimal
    var pointsEarned: Decimal
    var pointsBalance: Decimal
    var tax: Decimal
    var total: Decimal
    var payment: String
    var received: Decimal
    var change: Decimal
    var customerID: UUID?
    var customerName: String
    var cashier: String
    var note: String
    var refunded = false
    var refundDate: Date?
}

struct CashMove: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    var amount: Decimal
    var note = ""
}

struct Shift: Codable, Identifiable {
    var id = UUID()
    var opened = Date()
    var closed: Date?
    var startCash: Decimal
    var moves: [CashMove] = []
    var counted: Decimal?
}

struct Settings: Codable {
    var storeName = "Мой магазин"
    var address = ""
    var phone = ""
    var currency = "₸"

    var header = ""
    var footer = "Спасибо за покупку!"
    var logoName: String?
    var showCustomer = true
    var showLogo = true
    var showStoreName = true
    var showNumber = true
    var showUnitPrice = true
    var showTax = true
    var showPayment = true
    var showBonus = true
    var showLines = true
    var receiptSize = 0    // 0 мелкий, 1 средний, 2 крупный
    var qrText = ""
    var cardRequired = false

    var taxName = "НДС"
    var taxPercent: Decimal = 0
    var taxIncluded = true

    var payments = ["Наличные", "Карта", "Kaspi QR"]

    var loyaltyOn = true
    var earnPercent: Decimal = 5
    var pointsLimit: Decimal = 100    // сколько % чека можно закрыть баллами

    var accent = 0
    var theme = 0          // 0 система, 1 светлая, 2 тёмная
    var columns = 3
    var corner = 18.0
    var listMode = false

    var printer = PrinterSettings()
}

enum PrinterKind: String, Codable, CaseIterable, Identifiable {
    case yhk, escpos, network, airprint
    var id: String { rawValue }
    var title: String {
        switch self {
        case .yhk: return "YHK / WalkPrint (Bluetooth)"
        case .escpos: return "ESC/POS (Bluetooth LE)"
        case .network: return "Сетевой ESC/POS (Wi‑Fi)"
        case .airprint: return "AirPrint"
        }
    }
}

struct PrinterSettings: Codable {
    var kind = PrinterKind.yhk
    var deviceID: UUID?
    var deviceName = ""
    var host = ""
    var port = 9100
    var width = 384        // 384 = 58 мм, 576 = 80 мм
    var density = 15
    var oldFirmware = false
    var copies = 1
    var feed = 3
    var autoPrint = false
}

struct Database: Codable {
    var settings = Settings()
    var categories: [Category] = []
    var items: [Item] = []
    var customers: [Customer] = []
    var employees: [Employee] = []
    var receipts: [Receipt] = []
    var openTickets: [Ticket] = []
    var shifts: [Shift] = []
    var nextNumber = 1
}
