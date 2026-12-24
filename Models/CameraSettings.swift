//
//  CameraSettings.swift
//  SimplePTZ
//

import Foundation

class CameraSettings: ObservableObject, Codable {
    @Published var ipAddress: String = "192.168.0.177"
    @Published var username: String = "admin"
    @Published var password: String = ""
    @Published var port: Int = 554
    @Published var streamPath: String = "/livestream/11"
    
    enum CodingKeys: String, CodingKey {
        case ipAddress, username, password, port, streamPath
    }
    
    var rtspURL: URL? {
        let urlString = "rtsp://\(username):\(password)@\(ipAddress):\(port)\(streamPath)"
        return URL(string: urlString)
    }
    
    var displayURL: String {
        guard let url = rtspURL else { return "Invalid URL" }
        // Hide password for display
        return "rtsp://\(username):****@\(ipAddress):\(port)\(streamPath)"
    }
    
    init() {}
    
    required init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ipAddress = try container.decode(String.self, forKey: .ipAddress)
        username = try container.decode(String.self, forKey: .username)
        password = try container.decode(String.self, forKey: .password)
        port = try container.decode(Int.self, forKey: .port)
        streamPath = try container.decode(String.self, forKey: .streamPath)
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(ipAddress, forKey: .ipAddress)
        try container.encode(username, forKey: .username)
        try container.encode(password, forKey: .password)
        try container.encode(port, forKey: .port)
        try container.encode(streamPath, forKey: .streamPath)
    }
    
    func save() {
        if let encoded = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(encoded, forKey: "cameraSettings")
        }
    }
    
    static func load() -> CameraSettings {
        if let data = UserDefaults.standard.data(forKey: "cameraSettings"),
           let decoded = try? JSONDecoder().decode(CameraSettings.self, from: data) {
            return decoded
        }
        return CameraSettings()
    }
}
