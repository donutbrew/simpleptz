//
//  ContentView.swift
//  SimplePTZ
//

import SwiftUI

struct ContentView: View {
    @StateObject private var settings = {
        let saved = CameraSettings.load()
        return saved
    }()
    @StateObject private var rtspClient = RTSPClient()
    
    @State private var showSettings = false
    @State private var showControls = false
    
    var body: some View {
        ZStack {
            // Video Preview Background
            Color.black
                .ignoresSafeArea()
            
            VStack(spacing: 0) {
                // Video Preview Area
                ZStack {
                    Color.black
                    
                    if rtspClient.isConnected {
                        VideoFrameView(rtspClient: rtspClient)
                            .ignoresSafeArea()
                    } else {
                        VStack(spacing: 20) {
                            Image(systemName: "video.slash")
                                .font(.system(size: 60))
                                .foregroundColor(.gray)
                            
                            Text("No Stream")
                                .font(.headline)
                                .foregroundColor(.gray)
                            
                            if let error = rtspClient.errorMessage {
                                Text(error)
                                    .font(.caption)
                                    .foregroundColor(.red)
                                    .multilineTextAlignment(.center)
                                    .padding()
                            } else {
                                Text("Connecting to: \(settings.displayURL)")
                                    .font(.caption)
                                    .foregroundColor(.gray)
                                    .multilineTextAlignment(.center)
                                    .padding()
                                
                                ProgressView()
                                    .tint(.white)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                
                // Control Panel
                VStack(spacing: 12) {
                    // Status Bar
                    HStack {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(rtspClient.isConnected ? Color.green : Color.red)
                                .frame(width: 8, height: 8)
                            
                            Text(rtspClient.isConnected ? "Connected" : "Disconnected")
                                .font(.caption)
                        }
                        
                        Spacer()
                        
                        HStack(spacing: 10) {
                            Button(action: { showControls.toggle() }) {
                                Image(systemName: "gamecontroller.fill")
                                    .font(.title3)
                            }
                            .buttonStyle(.bordered)
                            
                            Button(action: { showSettings = true }) {
                                Image(systemName: "gear")
                                    .font(.title3)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    
                    // PTZ Controls (Collapsible)
                    if showControls {
                        PTZControlsView()
                    }
                }
                .background(Color.gray.opacity(0.1))
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(settings: settings)
        }
        .onAppear {
            connectToCamera()
        }
        .onChange(of: settings.rtspURL) { _ in
            reconnectToCamera()
        }
    }
    
    private func connectToCamera() {
        guard let url = settings.rtspURL else {
            rtspClient.errorMessage = "Invalid camera configuration"
            return
        }
        
        print("Connecting to RTSP: \(url)")
        rtspClient.connect(to: url)
    }
    
    private func reconnectToCamera() {
        rtspClient.disconnect()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            connectToCamera()
        }
    }
}

#Preview {
    ContentView()
}
