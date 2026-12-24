//
//  FFmpegManager.swift
//  SimplePTZ
//

import Foundation
import AVFoundation

class FFmpegManager {
    static let shared = FFmpegManager()
    
    func executeFFmpegCommand(_ command: String, completion: @escaping (String?, Error?) -> Void) {
        // FFmpegKit will execute the command asynchronously
        // This is a placeholder for actual FFmpeg execution
        DispatchQueue.global().async {
            // In production, this would use FFmpegKit.executeAsync()
            completion("Command executed", nil)
        }
    }
    
    func createRTSPPlayCommand(url: String, outputPath: String) -> String {
        return "-rtsp_transport tcp -i \(url) -c copy \(outputPath)"
    }
}
