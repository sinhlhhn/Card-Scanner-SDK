//
//  CameraView.swift
//  CardScannerSDK
//
//  Created by SinhLH.AVI on 12/8/25.
//

import SwiftUI

// MARK: - SwiftUI wrapping UIViewRepresentable for easy use
struct CameraView: UIViewRepresentable {
    // callback: quad in view coords, and whether it is stable & aligned
    var onDetectedQuad: (Quadrilateral?, Bool) -> Void
    var onCaptured: ((UIImage) -> Void)

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> CameraPreviewView {
        let preview = CameraPreviewView(frame: .zero)
        context.coordinator.sessionManager = CameraSessionManager(previewView: preview)
        // forward detections
        context.coordinator.sessionManager?.onDetectedQuad = { quad, stable in
            DispatchQueue.main.async { self.onDetectedQuad(quad, stable) }
        }
        context.coordinator.sessionManager?.onCaptured = { image in
            DispatchQueue.main.async { self.onCaptured(image) }
        }
        return preview
    }

    func updateUIView(_ uiView: CameraPreviewView, context: Context) {}

    static func dismantleUIView(_ uiView: CameraPreviewView, coordinator: Coordinator) {
        coordinator.sessionManager?.stop()
        coordinator.sessionManager = nil
    }

    class Coordinator {
        var parent: CameraView
        var sessionManager: CameraSessionManager?

        init(_ parent: CameraView) { self.parent = parent }
    }
}
