//
//  CameraSessionManager.swift
//  CardScannerSDK
//
//  Created by SinhLH.AVI on 12/8/25.
//

import Foundation
import AVFoundation
import Vision
import CoreImage
import UIKit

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
    private var lastStableObservation: VNRectangleObservation?

    private var isCapturing = false
    
    // callbacks
    var onDetectedQuad: ((Quadrilateral?, Bool) -> Void)?
    var onCaptured: ((UIImage) -> Void)?

    // auto capture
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

            // compare detected bounding box with guide rect (iou)
            guard let guide = self.previewView?.guideRect else {
                self.onDetectedQuad?(quad, false)
                return
            }
            let detectedBox = quad.boundingBox
            let iou = detectedBox.iou(with: guide)
            let isMatch = iou > 0.65 // tune this threshold for tighter/looser matching

            if isMatch {
                self.previewView?.drawDetectedQuad(quad)
                if let last = self.lastMatchTime {
                    if Date().timeIntervalSince(last) >= self.stableThreshold {
                        // stable match -> ready to capture
                        self.updateStableObservation(obs)
                        self.onDetectedQuad?(quad, true)
                        
                        self.capturePhoto()
                    } else {
                        self.onDetectedQuad?(quad, false)
                    }
                } else {
                    // just started matching
                    self.lastMatchTime = Date()
                    self.onDetectedQuad?(quad, false)
                }
            } else {
                self.previewView?.drawDetectedQuad(nil)
                self.lastMatchTime = nil
                self.onDetectedQuad?(quad, false)
            }
        }
    }
    
    func capturePhoto() {
        let settings = AVCapturePhotoSettings()
        
        if let photoOutputVideoConnection = photoOutput.connection(with: .video) {
            photoOutputVideoConnection.videoOrientation = AVCaptureVideoOrientation.portrait
        }
        
        photoOutput.capturePhoto(with: settings, delegate: self)
    }
    
    private func updateStableObservation(_ obs: VNRectangleObservation?) {
        if let obs = obs {
            self.lastStableObservation = obs
        }
    }
    
    private func warpImage(_ ciImage: CIImage, with observation: VNRectangleObservation) -> CIImage {
        // Convert normalized points to image pixel coordinates
        func imagePoint(from normalized: CGPoint) -> CGPoint {
            let capturePoint = CGPoint(x: normalized.x, y: 1 - normalized.y)
            return VNImagePointForNormalizedPoint(capturePoint, Int(ciImage.extent.width), Int(ciImage.extent.height))
        }
        
        let tl = imagePoint(from: observation.topLeft)
        let tr = imagePoint(from: observation.topRight)
        let br = imagePoint(from: observation.bottomRight)
        let bl = imagePoint(from: observation.bottomLeft)
        
        let filter = CIFilter(name: "CIPerspectiveCorrection")
        filter?.setValue(ciImage, forKey: kCIInputImageKey)
        filter?.setValue(CIVector(cgPoint: tl), forKey: "inputTopLeft")
        filter?.setValue(CIVector(cgPoint: tr), forKey: "inputTopRight")
        filter?.setValue(CIVector(cgPoint: br), forKey: "inputBottomRight")
        filter?.setValue(CIVector(cgPoint: bl), forKey: "inputBottomLeft")
        
        return filter?.outputImage ?? ciImage
    }
}

extension CameraSessionManager: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: (any Error)?) {
        if isCapturing { return }
        isCapturing = true
        
        guard error == nil,
              let cgImage = photo.cgImageRepresentation() else {
            debugPrint("Error capturing photo: \(error?.localizedDescription ?? "unknown error")")
            isCapturing = false
            return
        }
        
        let ciImage = CIImage(cgImage: cgImage)
        
        if let obs = lastStableObservation {
            let wraped = warpImage(ciImage, with: obs)
            
            let context = CIContext()
            if let cgWrapped = context.createCGImage(wraped, from: wraped.extent) {
                let image = UIImage(cgImage: cgWrapped)
                // Send warped image back to SwiftUI
                DispatchQueue.main.async {
                    debugPrint("capture image: \(image.size)")
                    self.onCaptured?(image)
                }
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
        
        // The orientation must be `up` for the portrait camera
        let requestHandler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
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
