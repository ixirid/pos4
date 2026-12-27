import Combine
import CoreBluetooth
import Network
import UIKit

struct FoundDevice: Identifiable {
    let id: UUID
    let name: String
}

final class PrinterManager: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published var status = ""
    @Published var busy = false
    @Published var devices: [FoundDevice] = []

    private let yhkService = CBUUID(string: "49535343-FE7D-4AE5-8FA9-9FAFD205E455")
    private let yhkWrite = CBUUID(string: "49535343-8841-43F4-A8D4-ECBE34729BB3")

    // создаётся при первом обращении, чтобы не спрашивать Bluetooth при запуске
    private var central: CBCentralManager?
    private var found: [UUID: CBPeripheral] = [:]
    private var peripheral: CBPeripheral?
    private var characteristic: CBCharacteristic?
    private var config = PrinterSettings()
    private var job: UIImage?
    private var queue: [Data] = []
    private var writeType = CBCharacteristicWriteType.withResponse
    private var scanningForList = false
    private var watchdog: DispatchWorkItem?

    // MARK: печать
    func printImage(_ image: UIImage, settings: PrinterSettings) {
        guard !busy else { status = "Принтер занят"; return }
        config = settings
        switch settings.kind {
        case .airprint: airPrint(image)
        case .network: networkPrint(image)
        case .yhk, .escpos:
            guard let id = settings.deviceID else { status = "Выберите принтер в «Ещё → Принтер»"; return }
            busy = true
            job = image
            scanningForList = false
            status = "Подключение…"
            arm()
            if central == nil { central = CBCentralManager(delegate: self, queue: .main) }
            else if let p = peripheral, p.identifier == id, p.state == .connected, characteristic != nil { startJob() }
            else { connect() }
        }
    }

    func scan() {
        devices = []
        found = [:]
        scanningForList = true
        status = "Поиск принтеров…"
        if central == nil { central = CBCentralManager(delegate: self, queue: .main) }
        else { startScan() }
    }
    func stopScan() {
        scanningForList = false
        central?.stopScan()
    }

    private func startScan() {
        guard let central, central.state == .poweredOn else { status = "Включите Bluetooth"; return }
        // уже подключённые к телефону принтеры не рекламируются
        central.retrieveConnectedPeripherals(withServices: [yhkService]).forEach { register($0, $0.name) }
        central.scanForPeripherals(withServices: nil)
    }

    private func register(_ p: CBPeripheral, _ name: String?) {
        guard let name, found[p.identifier] == nil else { return }
        found[p.identifier] = p
        devices.append(FoundDevice(id: p.identifier, name: name))
        devices.sort { $0.name.hasPrefix("YHK") && !$1.name.hasPrefix("YHK") }
    }

    private func connect() {
        guard let central, central.state == .poweredOn, let id = config.deviceID else {
            fail("Включите Bluetooth"); return
        }
        characteristic = nil
        if let old = peripheral, old.identifier != id { central.cancelPeripheralConnection(old) }
        guard let p = found[id] ?? central.retrievePeripherals(withIdentifiers: [id]).first else {
            fail("Принтер не найден. Выберите его заново"); return
        }
        peripheral = p
        p.delegate = self
        if p.state == .connected { p.discoverServices(nil) } else { central.connect(p) }
    }

    private func startJob() {
        guard let image = job, let p = peripheral, let c = characteristic else { return }
        job = nil
        status = "Печать…"
        let mtu = p.maximumWriteValueLength(for: .withoutResponse)

        if config.kind == .yhk {
            // одна команда = одна запись, одна строка картинки = один пакет (56 байт)
            guard mtu >= 56 else { fail("Слишком маленький BLE-пакет: \(mtu) байт"); return }
            let rows = Raster.rows(from: image, width: 384, dither: false)
            guard !rows.isEmpty else { fail("Не удалось подготовить чек"); return }
            var one: [Data] = [Data([0x1D, 0x49, 0xF0, UInt8(clamping: config.density)])]
            if config.oldFirmware { one.append(Data([0x1D, 0x49, 0xF1, 0x1E])) }
            one.append(Data([0x1B, 0x40]))
            one += rows.map { Data([0x1D, 0x76, 0x30, 0x00, 0x30, 0x00, 0x01, 0x00]) + $0 }
            // каждый перевод строки отдельным пакетом
            for _ in 0..<max(1, config.feed) { one.append(Data([0x0A])) }
            queue = Array([[Data]](repeating: one, count: max(1, config.copies)).joined())
        } else {
            let data = escpos(image)
            let size = max(20, mtu)
            queue = stride(from: 0, to: data.count, by: size).map { data.subdata(in: $0..<min($0 + size, data.count)) }
        }
        writeType = c.properties.contains(.write) ? .withResponse : .withoutResponse
        sendNext()
    }

    private func sendNext() {
        guard busy, let p = peripheral, let c = characteristic else { return }
        if queue.isEmpty { finish("Отправлено на принтер"); return }
        arm()
        p.writeValue(queue.removeFirst(), for: c, type: writeType)
        if writeType == .withoutResponse {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in self?.sendNext() }
        }
    }

    private func finish(_ message: String) {
        watchdog?.cancel()
        queue = []
        job = nil
        busy = false
        status = message
    }
    private func fail(_ message: String) { finish(message) }

    private func arm() {
        watchdog?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if let p = self.peripheral { self.central?.cancelPeripheralConnection(p) }
            self.characteristic = nil
            self.fail("Принтер не отвечает. Проверьте питание и закройте WalkPrint")
        }
        watchdog = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 12, execute: work)
    }

    // MARK: ESC/POS и сеть
    private func escpos(_ image: UIImage) -> Data {
        let width = config.width
        let rows = Raster.rows(from: image, width: width, dither: false)
        var one = Data([0x1B, 0x40])
        var y = 0
        while y < rows.count {
            let n = min(128, rows.count - y)
            one += Data([0x1D, 0x76, 0x30, 0x00, UInt8(width / 8), 0x00, UInt8(n), 0x00])
            rows[y..<y + n].forEach { one += $0 }
            y += n
        }
        one += Data(repeating: 0x0A, count: max(1, config.feed))
        one += Data([0x1D, 0x56, 0x42, 0x00])
        var all = Data()
        for _ in 0..<max(1, config.copies) { all += one }
        return all
    }

    private func networkPrint(_ image: UIImage) {
        guard !config.host.isEmpty, let port = NWEndpoint.Port(rawValue: UInt16(clamping: config.port)) else {
            status = "Укажите IP принтера"; return
        }
        busy = true
        status = "Подключение…"
        let data = escpos(image)
        let conn = NWConnection(host: NWEndpoint.Host(config.host), port: port, using: .tcp)
        watchdog?.cancel()
        let timeout = DispatchWorkItem { [weak self] in conn.cancel(); self?.fail("Нет связи с \(self?.config.host ?? "")") }
        watchdog = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: timeout)
        conn.stateUpdateHandler = { [weak self] state in
            guard case .ready = state else { return }
            conn.send(content: data, completion: .contentProcessed { error in
                DispatchQueue.main.async {
                    self?.finish(error == nil ? "Отправлено на принтер" : "Ошибка сети")
                    conn.cancel()
                }
            })
        }
        conn.start(queue: .main)
    }

    private func airPrint(_ image: UIImage) {
        let controller = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .grayscale
        info.jobName = "Чек"
        controller.printInfo = info
        controller.printingItem = ReceiptImage.pdf(image)
        controller.present(animated: true)
    }

    // MARK: Bluetooth
    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        if c.state == .poweredOn {
            if scanningForList { startScan() } else if job != nil { connect() }
        } else if c.state != .unknown && c.state != .resetting {
            characteristic = nil
            fail("Bluetooth выключен или не разрешён")
        }
    }
    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral,
                        advertisementData: [String: Any], rssi: NSNumber) {
        register(p, advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? p.name)
    }
    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) { p.discoverServices(nil) }
    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        fail("Не удалось подключиться")
    }
    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        guard p.identifier == peripheral?.identifier else { return }
        characteristic = nil
        if busy { fail("Принтер отключился") }
    }
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        let services = p.services ?? []
        if error != nil || services.isEmpty { fail("Сервис печати не найден"); return }
        if config.kind == .yhk {
            guard let s = services.first(where: { $0.uuid == yhkService }) else { fail("Это не YHK-принтер"); return }
            p.discoverCharacteristics([yhkWrite], for: s)
        } else {
            services.forEach { p.discoverCharacteristics(nil, for: $0) }
        }
    }
    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        guard characteristic == nil else { return }
        let all = s.characteristics ?? []
        if config.kind == .yhk {
            characteristic = all.first { $0.uuid == yhkWrite }
        } else if s.uuid != CBUUID(string: "1800") && s.uuid != CBUUID(string: "1801") {
            characteristic = all.first { $0.properties.contains(.write) || $0.properties.contains(.writeWithoutResponse) }
        }
        if characteristic != nil { startJob() }
    }
    func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        if let error { fail("Ошибка: \(error.localizedDescription)") } else { sendNext() }
    }
}
