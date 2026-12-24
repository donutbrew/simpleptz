//
//  VideoFrameView.swift
//  SimplePTZ
//

import SwiftUI
import AVFoundation

struct VideoFrameView: UIViewRepresentable {
    @ObservedObject var rtspClient: RTSPClient
    
    func makeUIView(context: Context) -> UIView {
        let view = VideoDisplayView()
        return view
    }
    
    func updateUIView(_ uiView: UIView, context: Context) {
        guard let videoView = uiView as? VideoDisplayView else { return }
        
        if let frameBuffer = rtspClient.frameBuffer {
            videoView.updateFrame(frameBuffer)
        }
    }
}

class VideoDisplayView: UIView {
    private let videoLayer = AVSampleBufferDisplayLayer()
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        setupLayers()
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupLayers()
    }
    
    private func setupLayers() {
        videoLayer.videoGravity = .resizeAspect
        layer.addSublayer(videoLayer)
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        videoLayer.frame = bounds
    }
    
    func updateFrame(_ pixelBuffer: CVPixelBuffer) {
        // Create CMSampleBuffer from pixel buffer for display
        var formatDesc: CMFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pixelBuffer, formatDescriptionOut: &formatDesc)
        
        guard let formatDesc = formatDesc else { return }
        
        var timingInfo = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 30),
            presentationTimeStamp: CMTime.zero,
            decodeTimeStamp: .invalid
        )
        
        var sampleBuffer: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescription: formatDesc,
            sampleTiming: &timingInfo,
            sampleBufferOut: &sampleBuffer
        )
        
        if let sampleBuffer = sampleBuffer {
            videoLayer.enqueue(sampleBuffer)
        }
    }
}
