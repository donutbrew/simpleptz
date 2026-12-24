//
//  SettingsView.swift
//  SimplePTZ
//

import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: CameraSettings
    @Environment(\.dismiss) var dismiss
    
    var body: some View {
        NavigationView {
            Form {
                Section("Camera Connection") {
                    TextField("IP Address", text: $settings.ipAddress)
                        .keyboardType(.decimalPad)
                    
                    TextField("Username", text: $settings.username)
                        .autocapitalization(.none)
                    
                    SecureField("Password", text: $settings.password)
                    
                    Stepper("Port: \(settings.port)", value: $settings.port, in: 1...65535)
                    
                    TextField("Stream Path", text: $settings.streamPath)
                        .autocapitalization(.none)
                }
                
                Section("Current Connection") {
                    Text(settings.displayURL)
                        .font(.caption)
                        .foregroundColor(.gray)
                        .lineLimit(2)
                }
                
                Section {
                    Button(role: .destructive) {
                        settings.ipAddress = "192.168.0.177"
                        settings.username = "admin"
                        settings.password = ""
                        settings.port = 554
                        settings.streamPath = "/livestream/11"
                    } label: {
                        HStack {
                            Image(systemName: "arrow.clockwise")
                            Text("Reset to Defaults")
                        }
                    }
                }
            }
            .navigationTitle("Camera Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        settings.save()
                        dismiss()
                    }
                }
            }
        }
    }
}

#Preview {
    SettingsView(settings: CameraSettings())
}
