//
//  CameraPreviewView.swift
//  CardScannerSDK
//
//  Created by SinhLH.AVI on 11/8/25.
//

import UIKit
import AVFoundation

// MARK: - Preview view (AVCaptureVideoPreviewLayer + overlays)
final class CameraPreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

    // overlay layers
    private let dimLayer = CAShapeLayer()
    private let guideLayer = CAShapeLayer()
    private let detectionLayer = CAShapeLayer()

    // store last computed guide rect (in view coords)
    private(set) var guideRect: CGRect = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        commonInit()
    }
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }
    private func commonInit() {
        // dim layer (outer dark mask with cutout)
        dimLayer.fillRule = .evenOdd
        dimLayer.fillColor = UIColor.black.withAlphaComponent(0.45).cgColor
        layer.addSublayer(dimLayer)

        // guide
        guideLayer.strokeColor = UIColor.white.cgColor
        guideLayer.lineWidth = 2
        guideLayer.fillColor = UIColor.clear.cgColor
        guideLayer.lineDashPattern = [6, 4] as [NSNumber]
        layer.addSublayer(guideLayer)

        // detection
        detectionLayer.strokeColor = UIColor.systemGreen.cgColor
        detectionLayer.lineWidth = 3
        detectionLayer.fillColor = UIColor.clear.cgColor
        layer.addSublayer(detectionLayer)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer.frame = bounds
        updateGuidePath()
    }

    // compute centered guide rect matching ID aspect ratio (CR80)
    private func updateGuidePath() {
        let idAspect: CGFloat = 85.6 / 54.0 // ~1.585
        // width tries to use most of the width but not exceed ~60% of height
        let maxWidth = bounds.width * 0.92
        var guideW = maxWidth
        var guideH = guideW / idAspect
        if guideH > bounds.height * 0.6 {
            guideH = bounds.height * 0.6
            guideW = guideH * idAspect
        }
        let r = CGRect(x: (bounds.width - guideW)/2, y: (bounds.height - guideH)/2, width: guideW, height: guideH)
        guideRect = r

        let outer = UIBezierPath(rect: bounds)
        let hole = UIBezierPath(roundedRect: r, cornerRadius: 8)
        outer.append(hole)
        dimLayer.path = outer.cgPath
        guideLayer.path = hole.cgPath
    }

    // draw/erase the detected quad
    func drawDetectedQuad(_ quad: Quadrilateral?) {
        DispatchQueue.main.async {
            if let q = quad {
                self.detectionLayer.path = q.path.cgPath
                self.detectionLayer.isHidden = false
            } else {
                self.detectionLayer.path = nil
                self.detectionLayer.isHidden = true
            }
        }
    }

    // helper: convert Vision-normalized point (origin bottom-left) -> view point
    func viewPointFromVisionNormalized(_ normalized: CGPoint) -> CGPoint {
        // convert to capture-device coordinate (origin top-left): flip y
        let capture = CGPoint(x: normalized.x, y: 1 - normalized.y)
        return previewLayer.layerPointConverted(fromCaptureDevicePoint: capture)
    }
}
