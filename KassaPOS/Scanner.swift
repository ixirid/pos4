import SwiftUI
import AVFoundation

struct ScannerSheet: View {
    let note: String
    let onCode: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var denied = false
    @State private var torch = false

    init(note: String, onCode: @escaping (String) -> Void) {
        self.note = note
        self.onCode = onCode
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraScanner(torch: torch, onCode: onCode, onDenied: { denied = true }).ignoresSafeArea()
            RoundedRectangle(cornerRadius: 24).stroke(.white.opacity(0.9), lineWidth: 3)
                .frame(width: 280, height: 170)
            VStack {
                HStack {
                    Button("Готово") { dismiss() }
                    Spacer()
                    Button { torch.toggle() } label: { Image(systemName: torch ? "bolt.fill" : "bolt.slash") }
                }.font(.headline).foregroundStyle(.white).padding()
                Spacer()
                Text(denied ? "Разрешите камеру: Настройки → Касса → Камера" : note.isEmpty ? "Наведите на штрих-код" : note)
                    .padding(12).background(.ultraThinMaterial, in: Capsule()).padding(.bottom, 30)
            }
        }
    }
}

struct CameraScanner: UIViewControllerRepresentable {
    let torch: Bool
    let onCode: (String) -> Void
    let onDenied: () -> Void

    func makeUIViewController(context: Context) -> ScannerController {
        let c = ScannerController()
        c.onCode = onCode
        c.onDenied = onDenied
        return c
    }
    func updateUIViewController(_ c: ScannerController, context: Context) {
        c.onCode = onCode
        c.setTorch(torch)
    }
}

final class ScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCode: ((String) -> Void)?
    var onDenied: (() -> Void)?
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "scanner")
    private var preview: AVCaptureVideoPreviewLayer?
    private var last = ""
    private var lastTime = Date.distantPast

    override func viewDidLoad() {
        super.viewDidLoad()
        AVCaptureDevice.requestAccess(for: .video) { [weak self] ok in
            DispatchQueue.main.async { ok ? self?.setup() : self?.onDenied?() }
        }
    }

    private func setup() {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return }
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        let wanted: [AVMetadataObject.ObjectType] = [.ean13, .ean8, .upce, .code128, .code39, .code93,
                                                     .itf14, .interleaved2of5, .qr, .dataMatrix]
        output.metadataObjectTypes = wanted.filter { output.availableMetadataObjectTypes.contains($0) }
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        preview = layer
        queue.async { [session] in session.startRunning() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame = view.bounds
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        queue.async { [session] in session.stopRunning() }
    }

    func setTorch(_ on: Bool) {
        guard let d = AVCaptureDevice.default(for: .video), d.hasTorch,
              (try? d.lockForConfiguration()) != nil else { return }
        d.torchMode = on ? .on : .off
        d.unlockForConfiguration()
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject],
                        from connection: AVCaptureConnection) {
        guard let code = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue else { return }
        // пока код в кадре, не добавляем его повторно
        let repeated = code == last && Date().timeIntervalSince(lastTime) < 1.5
        lastTime = Date()
        if repeated { return }
        last = code
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onCode?(code)
    }
}
