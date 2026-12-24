import AVFoundation
import Foundation
import Security
import UIKit

nonisolated enum CameraProtocol: String, Codable, CaseIterable, Sendable {
    case hiSilicon = "HiSilicon"
    case smtav = "SMTAV"

    var supportsPreview: Bool { self == .hiSilicon }
}

nonisolated struct CameraSettings: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var name = "Camera 1"
    var cameraProtocol = CameraProtocol.hiSilicon
    var host = "192.168.0.177"
    var port = "80"
    var path = "/livestream/11"
    var username = "admin"
    var password = ""

    private enum CodingKeys: String, CodingKey {
        case id, name, cameraProtocol, host, port, path, username
    }

    private static let profilesKey = "camera.profiles"
    private static let legacyID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1))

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

    private var keychainQuery: [String: String] {
        [kSecClass as String: kSecClassGenericPassword as String,
         kSecAttrService as String: "SimplePTZ.CameraSettings",
         kSecAttrAccount as String: id == Self.legacyID ? "camera" : id.uuidString]
    }

    static func loadAll(defaults: UserDefaults = .standard) throws -> [Self] {
        if let data = defaults.data(forKey: profilesKey) {
            return try JSONDecoder().decode([Self].self, from: data).map { try $0.withPassword() }
        }

        var legacy = Self(id: legacyID)
        legacy.host = defaults.string(forKey: "camera.host") ?? legacy.host
        legacy.port = defaults.string(forKey: "camera.httpPort") ?? legacy.port
        legacy.path = defaults.string(forKey: "camera.path") ?? legacy.path
        legacy.username = defaults.string(forKey: "camera.username") ?? legacy.username
        return [try legacy.withPassword()]
    }

    private func withPassword() throws -> Self {
        var query: [String: Any] = keychainQuery
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return self }
        guard status == errSecSuccess, let bytes = result as? Data,
              let password = String(data: bytes, encoding: .utf8) else {
            throw SettingsError.keychain
        }
        var settings = self
        settings.password = password
        return settings
    }

    func save(in profiles: [Self], defaults: UserDefaults = .standard) throws -> [Self] {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SettingsError.missingName
        }
        _ = try request(path: cameraProtocol.supportsPreview ? path : "/")
        var updated = profiles
        if let index = updated.firstIndex(where: { $0.id == id }) {
            updated[index] = self
        } else {
            updated.append(self)
        }
        let data = try JSONEncoder().encode(updated)
        let attributes: [String: Any] = [kSecValueData as String: Data(password.utf8)]
        let status = SecItemUpdate(keychainQuery as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var item: [String: Any] = keychainQuery
            item.merge(attributes) { _, value in value }
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw SettingsError.keychain }
        } else if status != errSecSuccess {
            throw SettingsError.keychain
        }
        defaults.set(data, forKey: Self.profilesKey)
        return updated
    }

    func delete(from profiles: [Self], defaults: UserDefaults = .standard) throws -> [Self] {
        let remaining = profiles.filter { $0.id != id }
        let data = try JSONEncoder().encode(remaining)
        let status = SecItemDelete(keychainQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw SettingsError.keychain }
        defaults.set(data, forKey: Self.profilesKey)
        return remaining
    }

    private enum SettingsError: LocalizedError {
        case keychain, missingName

        var errorDescription: String? {
            switch self {
            case .keychain: "Could not access the camera password in Keychain."
            case .missingName: "Enter a name for the camera."
            }
        }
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
        guard camera.cameraProtocol.supportsPreview else { return }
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

    static func controlRequests(_ movement: Movement, stopping: Bool, camera: CameraSettings) throws -> [URLRequest] {
        if camera.cameraProtocol == .hiSilicon {
            let action: Movement = stopping ? .stop : movement
            return [try camera.request(path: "/cgi-bin/hi3510/ptzctrl.cgi", query: [
                URLQueryItem(name: "-step", value: action == .stop ? "0" : "1"),
                URLQueryItem(name: "-speed", value: action == .stop ? "1" : "3"),
                URLQueryItem(name: "-act", value: action.rawValue)
            ])]
        }

        let commands: [[String]]
        switch movement {
        case .stop:
            commands = [["ptzstop", "0", "0"], ["zoomstop"], ["focusstop"]]
        case .up, .down, .left, .right:
            commands = [stopping ? ["ptzstop", "0", "0"] : [movement.rawValue, "3", "3"]]
        case .zoomIn, .zoomOut:
            commands = [stopping ? ["zoomstop"] : [movement.rawValue, "3"]]
        case .focusIn, .focusOut:
            commands = [stopping ? ["focusstop"] : [movement.rawValue, "3"]]
        }
        return try commands.map { command in
            try camera.request(path: "/cgi-bin/ptzctrl.cgi", query: (["ptzcmd"] + command).map {
                URLQueryItem(name: $0, value: nil)
            })
        }
    }

    static func move(_ movement: Movement, stopping: Bool = false, camera: CameraSettings) async throws {
        var firstError: (any Error)?
        for request in try controlRequests(movement, stopping: stopping, camera: camera) {
            do {
                let (body, response) = try await session.data(for: request)
                try check(response)
                let text = String(decoding: body, as: UTF8.self).lowercased()
                if text.contains("var error") || text.contains("status=\"error\"") {
                    throw StreamError.invalidResponse
                }
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        if let firstError { throw firstError }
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
