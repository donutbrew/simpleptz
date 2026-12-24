//
//  RTSPClient.swift
//  SimplePTZ
//

import Foundation
import AVFoundation

class RTSPClient: NSObject, ObservableObject {
    @Published var isConnected = false
    @Published var errorMessage: String?
    @Published var frameBuffer: CVPixelBuffer?
    
    private var urlAsset: AVURLAsset?
    private var reader: AVAssetReader?
    private var output: AVAssetReaderVideoCompositionOutput?
    private var videoTrack: AVAssetTrack?
    
    func connect(to url: URL) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.setupRTSPStream(url: url)
        }
    }
    
    private func setupRTSPStream(url: URL) {
        do {
            // Create asset from RTSP URL
            let asset = AVURLAsset(url: url, options: [
                AVURLAssetHTTPHeaderFieldsKey: [
                    "User-Agent": "SimplePTZ/1.0"
                ]
            ])
            
            self.urlAsset = asset
            
            // Load tracks asynchronously
            let tracks = try asset.loadTracks(withMediaType: .video)
            
            guard let videoTrack = tracks.first else {
                DispatchQueue.main.async {
                    self.errorMessage = "No video track found in stream"
                }
                return
            }
            
            self.videoTrack = videoTrack
            
            // Create asset reader
            let reader = try AVAssetReader(asset: asset)
            self.reader = reader
            
            // Create video output
            let output = AVAssetReaderVideoCompositionOutput(videoTracks: [videoTrack], videoSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ])
            
            if reader.canAdd(output) {
                reader.add(output)
                self.output = output
                
                // Start reading
                if reader.startReading() {
                    DispatchQueue.main.async {
                        self.isConnected = true
                        self.errorMessage = nil
                    }
                    self.readFrames()
                } else {
                    DispatchQueue.main.async {
                        self.errorMessage = "Failed to start reading: \(reader.error?.localizedDescription ?? "Unknown error")"
                    }
                }
            }
        } catch {
            DispatchQueue.main.async {
                self.errorMessage = "Connection error: \(error.localizedDescription)"
            }
        }
    }
    
    private func readFrames() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self, let output = self.output else { return }
            
            while self.isConnected {
                if let sampleBuffer = output.copyNextSampleBuffer() {
                    if let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) {
                        DispatchQueue.main.async {
                            self.frameBuffer = pixelBuffer
                        }
                    }
                }
                
                if self.reader?.status == .completed || self.reader?.status == .failed {
                    DispatchQueue.main.async {
                        self.isConnected = false
                    }
                    break
                }
            }
        }
    }
    
    func disconnect() {
        isConnected = false
        reader?.cancelReading()
        reader = nil
        output = nil
    }
}
