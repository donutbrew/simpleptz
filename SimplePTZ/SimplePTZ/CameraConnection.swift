import AVFoundation
import Foundation
import Security
import UIKit

nonisolated struct CameraSettings: Equatable, Sendable {
    var host = "192.168.0.177"
    var port = "80"
    var path = "/livestream/11"
    var username = "admin"
    var password = ""

    func request(path: String, query: [URLQueryItem] = []) throws -> URLRequest {
        let host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty, !host.contains(where: { "/?#@ \t\r\n".contains($0) }),
              let port = Int(port), (1...65535).contains(port), path.hasPrefix("/") else {
            throw StreamError.invalidSettings
        }
        var components = URLComponents()
        components.scheme = "http"
        components.host = host
        components.port = port
        components.path = path
        components.queryItems = query.isEmpty ? nil : query
        guard let url = components.url, url.host != nil else { throw StreamError.invalidSettings }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        if !username.isEmpty {
            let credentials = Data("\(username):\(password)".utf8).base64EncodedString()
            request.setValue("Basic \(credentials)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private static let keychainQuery: [String: String] = [
        kSecClass as String: kSecClassGenericPassword as String,
        kSecAttrService as String: "SimplePTZ.CameraSettings",
        kSecAttrAccount as String: "camera"
    ]

    static func load() throws -> Self {
        let defaults = UserDefaults.standard
        var settings = Self()
        settings.host = defaults.string(forKey: "camera.host") ?? settings.host
        settings.port = defaults.string(forKey: "camera.httpPort") ?? settings.port
        settings.path = defaults.string(forKey: "camera.path") ?? settings.path
        settings.username = defaults.string(forKey: "camera.username") ?? settings.username
        var query: [String: Any] = keychainQuery
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return settings }
        guard status == errSecSuccess, let bytes = result as? Data,
              let password = String(data: bytes, encoding: .utf8) else {
            throw SettingsError.keychain
        }
        settings.password = password
        return settings
    }

    func save() throws {
        _ = try request(path: path)
        let attributes: [String: Any] = [kSecValueData as String: Data(password.utf8)]
        let status = SecItemUpdate(Self.keychainQuery as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var item: [String: Any] = Self.keychainQuery
            item.merge(attributes) { _, value in value }
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw SettingsError.keychain }
        } else if status != errSecSuccess {
            throw SettingsError.keychain
        }
        let defaults = UserDefaults.standard
        defaults.set(host, forKey: "camera.host")
        defaults.set(port, forKey: "camera.httpPort")
        defaults.set(path, forKey: "camera.path")
        defaults.set(username, forKey: "camera.username")
    }

    private enum SettingsError: LocalizedError {
        case keychain

        var errorDescription: String? { "Could not access the camera password in Keychain." }
    }
}

nonisolated private final class RejectRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

nonisolated enum CameraConnection {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 7 * 24 * 60 * 60
        return URLSession(configuration: configuration, delegate: RejectRedirects(), delegateQueue: nil)
    }()

    @concurrent static func watch(_ camera: CameraSettings,
                                  onFrame: @MainActor @Sendable (sending CMSampleBuffer) -> Void) async throws {
        let (stream, response) = try await session.bytes(for: camera.request(path: camera.path))
        defer { stream.task.cancel() }
        try check(response)
        var parser = HiSiliconStream()
        var samples = H264Samples()
        var chunk = Data()
        var batch: [CMSampleBuffer] = []
        for try await byte in stream {
            chunk.append(byte)
            guard chunk.count == 512 else { continue }
            try Task.checkCancellation()
            try parser.append(chunk) { packet in
                if let sample = try samples.sample(from: packet) { batch.append(sample) }
            }
            chunk.removeAll(keepingCapacity: true)
            for sample in batch { await onFrame(sample) }
            batch.removeAll(keepingCapacity: true)
        }
        throw StreamError.ended
    }

    enum Movement: String {
        case up, down, left, right, stop
        case zoomIn = "zoomin"
        case zoomOut = "zoomout"
        case focusIn = "focusin"
        case focusOut = "focusout"
    }

    static func move(_ movement: Movement, camera: CameraSettings) async throws {
        let request = try camera.request(path: "/cgi-bin/hi3510/ptzctrl.cgi", query: [
            URLQueryItem(name: "-step", value: movement == .stop ? "0" : "1"),
            URLQueryItem(name: "-speed", value: movement == .stop ? "1" : "3"),
            URLQueryItem(name: "-act", value: movement.rawValue)
        ])
        let (body, response) = try await session.data(for: request)
        try check(response)
        let text = String(decoding: body, as: UTF8.self).lowercased()
        if text.contains("var error") || text.contains("status=\"error\"") {
            throw StreamError.invalidResponse
        }
    }

    private static func check(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw StreamError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw StreamError.http(http.statusCode) }
    }
}

final class CameraSurface: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
    var videoLayer: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
}
