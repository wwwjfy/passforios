//
//  QRScannerView.swift
//  pass
//
//  Copyright © 2026 Bob Sun. All rights reserved.
//

import AVFoundation
import Observation
import PassCore
import SwiftUI
import UIKit

/// Scans QR codes with the camera until `check` accepts one.
@MainActor
@Observable
final class QRScannerModel {
    enum Detection: Equatable {
        case nothing
        case unreadable
        case code(String)
    }

    @ObservationIgnored private let check: (String) -> (accepted: Bool, message: String)
    @ObservationIgnored var onAccept: ((String) -> Void)?

    private(set) var message = "NoQrCodeDetected.".localize()
    private(set) var isFinished = false
    var showsCameraSettings: Bool

    init(
        cameraAuthorization: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .video),
        check: @escaping (String) -> (accepted: Bool, message: String)
    ) {
        self.check = check
        self.showsCameraSettings = cameraAuthorization == .denied
    }

    func detected(_ detection: Detection) {
        guard !isFinished else {
            return
        }
        switch detection {
        case .nothing:
            message = "NoQrCodeDetected.".localize()
        case .unreadable:
            message = "NoStringValue".localize()
        case let .code(code):
            let (accepted, message) = check(code)
            self.message = message
            if accepted {
                isFinished = true
                onAccept?(code)
            }
        }
    }

    func cameraUnavailable(_ reason: String) {
        message = reason
    }
}

struct QRScannerView: View {
    @Bindable var model: QRScannerModel
    let title: String

    var body: some View {
        ZStack(alignment: .bottom) {
            QRCodeCamera(isRunning: !model.isFinished, onDetection: model.detected, onUnavailable: model.cameraUnavailable)
                .ignoresSafeArea()
            Text(model.message)
                .multilineTextAlignment(.center)
                .padding(8)
                .frame(maxWidth: .infinity)
                .background(Color(white: 0.33).opacity(0.75), in: RoundedRectangle(cornerRadius: 10))
                .foregroundStyle(.white)
                .padding()
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .alert("Error".localize(), isPresented: $model.showsCameraSettings) {
            Button("Cancel".localize()) {}
            Button("Settings".localize(), role: .cancel) {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
        } message: {
            Text("CameraAccessDenied.".localize() | "WarningToggleCameraPermissionsResetsApp.".localize())
        }
    }
}

/// The camera preview; reports QR codes it sees and frames them.
private struct QRCodeCamera: UIViewRepresentable {
    let isRunning: Bool
    let onDetection: (QRScannerModel.Detection) -> Void
    let onUnavailable: (String) -> Void

    func makeUIView(context _: Context) -> QRCodeCameraView {
        let view = QRCodeCameraView()
        view.onDetection = onDetection
        if let failure = view.start() {
            onUnavailable(failure)
        }
        return view
    }

    func updateUIView(_ view: QRCodeCameraView, context _: Context) {
        view.onDetection = onDetection
        if !isRunning {
            view.stop()
        }
    }

    static func dismantleUIView(_ view: QRCodeCameraView, coordinator _: ()) {
        view.stop()
    }
}

private final class QRCodeCameraView: UIView {
    override static var layerClass: AnyClass {
        AVCaptureVideoPreviewLayer.self
    }

    var onDetection: ((QRScannerModel.Detection) -> Void)?
    private let captureSession = AVCaptureSession()
    private let codeFrame = UIView()

    private var previewLayer: AVCaptureVideoPreviewLayer {
        layer as! AVCaptureVideoPreviewLayer
    }

    /// Starts the camera; returns why it can't.
    func start() -> String? {
        guard let captureDevice = AVCaptureDevice.default(for: .video) else {
            return "CameraAccessDenied.".localize()
        }
        do {
            captureSession.addInput(try AVCaptureDeviceInput(device: captureDevice))
        } catch {
            return error.localizedDescription
        }
        let metadataOutput = AVCaptureMetadataOutput()
        captureSession.addOutput(metadataOutput)
        metadataOutput.setMetadataObjectsDelegate(self, queue: .main)
        metadataOutput.metadataObjectTypes = [.qr]

        previewLayer.session = captureSession
        previewLayer.videoGravity = .resizeAspectFill
        codeFrame.layer.borderColor = UIColor.green.cgColor
        codeFrame.layer.borderWidth = 2
        addSubview(codeFrame)
        captureSession.startRunning()
        return nil
    }

    func stop() {
        if captureSession.isRunning {
            captureSession.stopRunning()
        }
    }
}

extension QRCodeCameraView: @MainActor AVCaptureMetadataOutputObjectsDelegate {
    func metadataOutput(_: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from _: AVCaptureConnection) {
        guard let code = metadataObjects.first as? AVMetadataMachineReadableCodeObject, code.type == .qr,
              let bounds = previewLayer.transformedMetadataObject(for: code)?.bounds else {
            codeFrame.frame = .zero
            onDetection?(.nothing)
            return
        }
        codeFrame.frame = bounds
        onDetection?(code.stringValue.map(QRScannerModel.Detection.code) ?? .unreadable)
    }
}
