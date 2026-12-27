import CoreNFC

/// Читает серийный номер (UID) NFC-карты
final class CardReader: NSObject, NFCTagReaderSessionDelegate {
    static let shared = CardReader()
    private var session: NFCTagReaderSession?
    private var onCard: ((String) -> Void)?
    private var onError: ((String) -> Void)?

    func read(onError: @escaping (String) -> Void, onCard: @escaping (String) -> Void) {
        guard NFCTagReaderSession.readingAvailable,
              let session = NFCTagReaderSession(pollingOption: [.iso14443, .iso15693], delegate: self, queue: .main)
        else { onError("NFC на этом устройстве недоступен"); return }
        self.onCard = onCard
        self.onError = onError
        self.session = session
        session.alertMessage = "Приложите карту к верху iPhone"
        session.begin()
    }

    func tagReaderSessionDidBecomeActive(_ session: NFCTagReaderSession) {}

    func tagReaderSession(_ session: NFCTagReaderSession, didInvalidateWithError error: Error) {
        let code = (error as? NFCReaderError)?.code
        if code != .readerSessionInvalidationErrorUserCanceled && onCard != nil {
            onError?("NFC: \(error.localizedDescription)")
        }
        onCard = nil
    }

    func tagReaderSession(_ session: NFCTagReaderSession, didDetect tags: [NFCTag]) {
        guard let tag = tags.first else { return }
        let uid: Data
        switch tag {
        case .miFare(let t): uid = t.identifier
        case .iso7816(let t): uid = t.identifier
        case .iso15693(let t): uid = t.identifier
        case .feliCa(let t): uid = t.currentIDm
        @unknown default: uid = Data()
        }
        // 4 байта с 0x08 в начале — случайный номер, он меняется при каждом касании
        if uid.isEmpty || (uid.count == 4 && uid.first == 0x08) {
            session.invalidate(errorMessage: "Эта карта не подходит: у неё нет постоянного номера")
            return
        }
        let done = onCard
        onCard = nil
        session.alertMessage = "Карта прочитана"
        session.invalidate()
        done?(uid.map { String(format: "%02X", $0) }.joined())
    }
}
