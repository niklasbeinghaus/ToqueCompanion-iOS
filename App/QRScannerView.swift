import AVFoundation
import SwiftUI

/// Camera preview that reports the first QR code it sees, once per view lifetime.
struct QRScannerView: UIViewRepresentable {
    let onCode: @MainActor (String) -> Void
    let onFailure: @MainActor (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode, onFailure: onFailure) }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        context.coordinator.attach(to: view)
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}

    static func dismantleUIView(_ uiView: PreviewView, coordinator: Coordinator) {
        coordinator.stop()
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    @MainActor
    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        private static let captureQueue = DispatchQueue(label: "app.toque.companion.camera", qos: .userInitiated)
        private let onCode: @MainActor (String) -> Void
        private let onFailure: @MainActor (String) -> Void
        private var session: AVCaptureSession?
        private var delivered = false

        init(onCode: @escaping @MainActor (String) -> Void, onFailure: @escaping @MainActor (String) -> Void) {
            self.onCode = onCode
            self.onFailure = onFailure
        }

        func attach(to view: PreviewView) {
            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device) else {
                onFailure(String(localized: "No camera available. Type the address and code instead."))
                return
            }
            let session = AVCaptureSession()
            session.beginConfiguration()
            guard session.canAddInput(input) else {
                onFailure(String(localized: "The camera cannot be used. Type the address and code instead."))
                return
            }
            session.addInput(input)
            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else {
                onFailure(String(localized: "The camera cannot read codes. Type the address and code instead."))
                return
            }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.qr]
            session.commitConfiguration()
            view.previewLayer.session = session
            view.previewLayer.videoGravity = .resizeAspectFill
            self.session = session
            // Serialize start and stop off the main thread so rapid tab changes cannot leave the camera running.
            nonisolated(unsafe) let running = session
            Self.captureQueue.async { running.startRunning() }
        }

        func stop() {
            guard let session else { return }
            nonisolated(unsafe) let stopping = session
            Self.captureQueue.async { stopping.stopRunning() }
            self.session = nil
        }

        nonisolated func metadataOutput(_ output: AVCaptureMetadataOutput,
                                        didOutput metadataObjects: [AVMetadataObject],
                                        from connection: AVCaptureConnection) {
            let text = metadataObjects.compactMap { ($0 as? AVMetadataMachineReadableCodeObject)?.stringValue }.first
            MainActor.assumeIsolated {
                guard session != nil, !delivered, let text else { return }
                delivered = true
                onCode(text)
            }
        }
    }
}
