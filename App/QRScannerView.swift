import AVFoundation
import SwiftUI

/// Camera preview that reports the first QR code it sees, once per view lifetime.
struct QRScannerView: UIViewRepresentable {
    let onCode: @MainActor (String) -> Void
    let onFailure: @MainActor (Failure) -> Void

    enum Failure {
        case denied, restricted, unavailable, setup, unsupported

        var message: String {
            switch self {
            case .denied:
                String(localized: "Camera access is off. Allow it in Settings or enter the code manually.")
            case .restricted:
                String(localized: "Camera access is restricted. Enter the code manually.")
            case .unavailable:
                String(localized: "No camera available. Type the address and code instead.")
            case .setup:
                String(localized: "The camera cannot be used. Type the address and code instead.")
            case .unsupported:
                String(localized: "The camera cannot read codes. Type the address and code instead.")
            }
        }
    }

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
        private let onFailure: @MainActor (Failure) -> Void
        private var setupTask: Task<Void, Never>?
        private var session: AVCaptureSession?
        private var delivered = false

        init(onCode: @escaping @MainActor (String) -> Void, onFailure: @escaping @MainActor (Failure) -> Void) {
            self.onCode = onCode
            self.onFailure = onFailure
        }

        func attach(to view: PreviewView) {
            setupTask = Task { [weak self, weak view] in
                guard let view, !Task.isCancelled else { return }
                guard let device = AVCaptureDevice.default(for: .video) else {
                    self?.onFailure(.unavailable)
                    return
                }
                switch AVCaptureDevice.authorizationStatus(for: .video) {
                case .authorized:
                    break
                case .notDetermined:
                    let granted = await AVCaptureDevice.requestAccess(for: .video)
                    guard !Task.isCancelled else { return }
                    guard granted else {
                        self?.onFailure(.denied)
                        return
                    }
                case .denied:
                    self?.onFailure(.denied)
                    return
                case .restricted:
                    self?.onFailure(.restricted)
                    return
                @unknown default:
                    self?.onFailure(.setup)
                    return
                }
                self?.startSession(for: view, device: device)
            }
        }

        private func startSession(for view: PreviewView, device: AVCaptureDevice) {
            let input: AVCaptureDeviceInput
            do {
                input = try AVCaptureDeviceInput(device: device)
            } catch {
                onFailure(.setup)
                return
            }
            let session = AVCaptureSession()
            guard session.canAddInput(input) else {
                onFailure(.setup)
                return
            }
            session.addInput(input)
            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else {
                onFailure(.unsupported)
                return
            }
            session.addOutput(output)
            guard output.availableMetadataObjectTypes.contains(.qr) else {
                onFailure(.unsupported)
                return
            }
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.qr]
            view.previewLayer.session = session
            view.previewLayer.videoGravity = .resizeAspectFill
            self.session = session
            // Serialize start and stop off the main thread, including across rapid scanner retries.
            nonisolated(unsafe) let running = session
            Self.captureQueue.async { running.startRunning() }
        }

        func stop() {
            setupTask?.cancel()
            setupTask = nil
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
