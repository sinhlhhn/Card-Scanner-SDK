//
//  CameraSessionManager.swift
//  CardScannerSDK
//
//  Created by SinhLH.AVI on 12/8/25.
//

import Foundation
import AVFoundation
import Vision

// MARK: - Session manager (detect rectangles and forward quad)
final class CameraSessionManager: NSObject {
    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "slh.camera.session.queue")
    private let videoOutputQueue = DispatchQueue(label: "slh.camera.videoOutput.queue")
    private weak var previewView: CameraPreviewView?

    // Vision request
    private var rectangleRequest = VNDetectRectanglesRequest()
    private var requestHandler = VNSequenceRequestHandler()
    private var requestInFlight = false

    // simple stability heuristic state
    private var lastMatchTime: Date?
    private let stableThreshold: TimeInterval = 0.35 // how long quad must match the guide

    // callbacks
    var onDetectedQuad: ((Quadrilateral?, Bool) -> Void)?

    // outputs for capture (left for later if you want to auto capture)
    private let photoOutput = AVCapturePhotoOutput()

    init(previewView: CameraPreviewView) {
        self.previewView = previewView
        super.init()
        configureVision()
        checkPermissionsAndStart()
    }

    func stop() {
        sessionQueue.async {
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    private func checkPermissionsAndStart() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                if granted { self.configureSession() }
            }
        default:
            // user denied — you should show UI to explain
            break
        }
    }

    private func configureSession() {
        sessionQueue.async {
            self.session.beginConfiguration()
            self.session.sessionPreset = .high

            // input
            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
                print("No back camera")
                self.session.commitConfiguration()
                return
            }
            do {
                let input = try AVCaptureDeviceInput(device: device)
                if self.session.canAddInput(input) { self.session.addInput(input) }
            } catch {
                print("Error creating device input: \(error)")
            }

            // video data output (for Vision)
            let videoOutput = AVCaptureVideoDataOutput()
            videoOutput.alwaysDiscardsLateVideoFrames = true
            videoOutput.setSampleBufferDelegate(self, queue: self.videoOutputQueue)
            videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            if self.session.canAddOutput(videoOutput) { self.session.addOutput(videoOutput) }

            // photo output (optional for capture later)
            if self.session.canAddOutput(self.photoOutput) { self.session.addOutput(self.photoOutput) }

            self.session.commitConfiguration()

            DispatchQueue.main.async {
                if let pv = self.previewView {
                    pv.previewLayer.session = self.session
                    pv.previewLayer.videoGravity = .resizeAspectFill
                }
            }

            self.session.startRunning()
        }
    }

    private func configureVision() {
        rectangleRequest = VNDetectRectanglesRequest(completionHandler: handleRectangles)
        rectangleRequest.maximumObservations = 1
        rectangleRequest.minimumConfidence = 0.65
        rectangleRequest.minimumAspectRatio = 0.45   // lenient: tune for your card shape
        rectangleRequest.maximumAspectRatio = 2.2
        rectangleRequest.quadratureTolerance = 20.0
    }

    // convert device orientation to Vision orientation (simplified for portrait-back camera)
    private func currentImageOrientation() -> CGImagePropertyOrientation {
        // If you support portrait-only you can leave .right (common for back camera)
        // If you support rotation, map UIDevice orientation -> CGImagePropertyOrientation here.
        return .up
    }

    private func handleRectangles(request: VNRequest, error: Error?) {
        defer { requestInFlight = false }
        guard let results = request.results as? [VNRectangleObservation], let obs = results.first, let view = previewView else {
            // no rectangle found
            DispatchQueue.main.async {
                self.previewView?.drawDetectedQuad(nil)
                self.onDetectedQuad?(nil, false)
            }
            lastMatchTime = nil
            return
        }

        // convert normalized points -> view coordinates
        let tl = view.viewPointFromVisionNormalized(obs.topLeft)
        let tr = view.viewPointFromVisionNormalized(obs.topRight)
        let br = view.viewPointFromVisionNormalized(obs.bottomRight)
        let bl = view.viewPointFromVisionNormalized(obs.bottomLeft)
        let quad = Quadrilateral(topLeft: tl, topRight: tr, bottomRight: br, bottomLeft: bl)

        DispatchQueue.main.async {
            self.previewView?.drawDetectedQuad(quad)

            // compare detected bounding box with guide rect (iou)
            guard let guide = self.previewView?.guideRect else {
                self.onDetectedQuad?(quad, false)
                return
            }
            let detectedBox = quad.boundingBox
            let iou = detectedBox.iou(with: guide)
            let isMatch = iou > 0.55 // tune this threshold for tighter/looser matching

            if isMatch {
                if let last = self.lastMatchTime {
                    if Date().timeIntervalSince(last) >= self.stableThreshold {
                        // stable match -> ready to capture
                        self.onDetectedQuad?(quad, true)
                    } else {
                        self.onDetectedQuad?(quad, false)
                    }
                } else {
                    // just started matching
                    self.lastMatchTime = Date()
                    self.onDetectedQuad?(quad, false)
                }
            } else {
                self.lastMatchTime = nil
                self.onDetectedQuad?(quad, false)
            }
        }
    }
}

// MARK: - AVCaptureVideoDataOutputSampleBufferDelegate
extension CameraSessionManager: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        // throttle: don't run a new request until previous completed
        if requestInFlight { return }
        requestInFlight = true

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            requestInFlight = false
            return
        }

        let orientation = currentImageOrientation()
        let requestHandler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: orientation, options: [:])
        DispatchQueue.main.async {
            do {
                try requestHandler.perform([self.rectangleRequest])
            } catch {
                self.requestInFlight = false
                print("Vision perform error: \(error)")
            }
        }
    }
}
