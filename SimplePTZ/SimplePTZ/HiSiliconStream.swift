import CoreMedia
import Foundation

nonisolated enum StreamError: LocalizedError {
    case invalidSettings, invalidResponse, http(Int), invalidStream, ended, decoder(OSStatus)

    var errorDescription: String? {
        switch self {
        case .invalidSettings: "Enter a camera host, a valid port, and a stream path starting with /."
        case .invalidResponse: "The camera did not return an HTTP response."
        case .http(401): "The camera rejected the username or password."
        case .http(let status): "The camera returned HTTP \(status)."
        case .invalidStream: "The camera did not send the expected HiSilicon video stream."
        case .ended: "The camera closed the video stream."
        case .decoder(let status): "Could not prepare H.264 video (error \(status))."
        }
    }
}

nonisolated struct HiSiliconStream {
    private var bytes = Data()
    private var hasPreamble = false
    private let terminator = Data([13, 10, 13, 10])

    mutating func append(_ data: Data, onVideo: (Data) throws -> Void) throws {
        bytes.append(data)
        if !hasPreamble {
            guard let end = bytes.range(of: terminator)?.upperBound else {
                if bytes.count > 8192 { throw StreamError.invalidStream }
                return
            }
            guard end - bytes.startIndex <= 8192,
                  bytes[..<end].range(of: Data("H264/".utf8)) != nil else {
                throw StreamError.invalidStream
            }
            bytes.removeSubrange(..<end)
            hasPreamble = true
        }

        var offset = bytes.startIndex
        while bytes.endIndex - offset >= 8 {
            // HiSilicon uses an 8-byte interleaved header, then a full RTP packet.
            guard bytes[offset] == 0x24 else { throw StreamError.invalidStream }
            let size = bytes[(offset + 4)..<(offset + 8)].reduce(0) { ($0 << 8) | Int($1) }
            guard (12...4_194_304).contains(size) else { throw StreamError.invalidStream }
            let start = offset + 8
            guard bytes.endIndex - start >= size else { break }
            offset = start + size
            guard bytes[start + 1] & 0x7f == 96 else { continue }
            guard bytes[start] == 0x80, size > 12 else { throw StreamError.invalidStream }
            try onVideo(bytes[(start + 12)..<offset])
        }
        bytes.removeSubrange(..<offset)
    }
}

nonisolated struct H264Samples {
    private var sps: Data?
    private var pps: Data?
    private var format: CMVideoFormatDescription?

    mutating func sample(from payload: Data) throws -> CMSampleBuffer? {
        let bytes = [UInt8](payload)
        var starts: [(prefix: Int, nal: Int)] = []
        var i = 0
        while i + 2 < bytes.count {
            if bytes[i] == 0 && bytes[i + 1] == 0 {
                let prefixSize = bytes[i + 2] == 1 ? 3 :
                    (i + 3 < bytes.count && bytes[i + 2] == 0 && bytes[i + 3] == 1 ? 4 : 0)
                if prefixSize > 0 {
                    starts.append((i, i + prefixSize))
                    i += prefixSize
                    continue
                }
            }
            i += 1
        }

        var frame = Data()
        var hasSlice = false
        var isKeyframe = false
        for (index, start) in starts.enumerated() {
            let end = index + 1 < starts.count ? starts[index + 1].prefix : bytes.count
            guard start.nal < end else { continue }
            let nal = Data(bytes[start.nal..<end])
            switch bytes[start.nal] & 0x1f {
            case 7:
                if sps != nal { sps = nal; format = nil }
            case 8:
                if pps != nal { pps = nal; format = nil }
            case 1, 5, 6:
                let type = bytes[start.nal] & 0x1f
                hasSlice = hasSlice || type == 1 || type == 5
                isKeyframe = isKeyframe || type == 5
                var length = UInt32(nal.count).bigEndian
                withUnsafeBytes(of: &length) { frame.append(contentsOf: $0) }
                frame.append(nal)
            default: break
            }
        }
        guard hasSlice else { return nil }
        if format == nil {
            guard isKeyframe, let sps, let pps else { return nil }
            let status = sps.withUnsafeBytes { spsBytes in
                pps.withUnsafeBytes { ppsBytes in
                    guard let spsBase = spsBytes.bindMemory(to: UInt8.self).baseAddress,
                          let ppsBase = ppsBytes.bindMemory(to: UInt8.self).baseAddress else {
                        return kCMFormatDescriptionError_InvalidParameter
                    }
                    return CMVideoFormatDescriptionCreateFromH264ParameterSets(
                        allocator: kCFAllocatorDefault, parameterSetCount: 2,
                        parameterSetPointers: [spsBase, ppsBase],
                        parameterSetSizes: [sps.count, pps.count], nalUnitHeaderLength: 4,
                        formatDescriptionOut: &format)
                }
            }
            guard status == noErr else { throw StreamError.decoder(status) }
        }
        guard let format else { throw StreamError.invalidStream }

        var block: CMBlockBuffer?
        var status = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: frame.count,
            blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0,
            dataLength: frame.count, flags: 0, blockBufferOut: &block)
        guard status == noErr, let block else { throw StreamError.decoder(status) }
        status = frame.withUnsafeBytes { raw in
            guard let address = raw.baseAddress else { return kCMBlockBufferBadPointerParameterErr }
            return CMBlockBufferReplaceDataBytes(with: address, blockBuffer: block,
                                                  offsetIntoDestination: 0, dataLength: frame.count)
        }
        guard status == noErr else { throw StreamError.decoder(status) }

        var sample: CMSampleBuffer?
        var size = frame.count
        var timing = CMSampleTimingInfo(duration: .invalid,
                                        presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
                                        decodeTimeStamp: .invalid)
        status = CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: block,
                                          formatDescription: format, sampleCount: 1,
                                          sampleTimingEntryCount: 1, sampleTimingArray: &timing,
                                          sampleSizeEntryCount: 1, sampleSizeArray: &size,
                                          sampleBufferOut: &sample)
        guard status == noErr, let sample else { throw StreamError.decoder(status) }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) as? [NSMutableDictionary],
           let first = attachments.first {
            first[kCMSampleAttachmentKey_DisplayImmediately] = true
            first[kCMSampleAttachmentKey_NotSync] = !isKeyframe
        }
        return sample
    }
}
