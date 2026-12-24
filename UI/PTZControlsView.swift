//
//  PTZControlsView.swift
//  SimplePTZ
//

import SwiftUI

struct PTZControlsView: View {
    var onPan: (Double, Double) -> Void = { _, _ in }
    var onZoom: (Double) -> Void = { _ in }
    var onFocus: (Double) -> Void = { _ in }
    
    @State private var panX: Double = 0
    @State private var panY: Double = 0
    @State private var zoomLevel: Double = 1
    @State private var focusLevel: Double = 50
    
    var body: some View {
        VStack(spacing: 20) {
            // Pan/Tilt Controls
            VStack(spacing: 8) {
                Text("Pan & Tilt")
                    .font(.headline)
                
                VStack(spacing: 4) {
                    // Up
                    Button(action: { sendCommand("tilt", value: 50) }) {
                        Image(systemName: "arrowtriangle.up.fill")
                            .font(.title2)
                            .frame(width: 50, height: 50)
                    }
                    .buttonStyle(.bordered)
                    
                    // Left, Center, Right
                    HStack(spacing: 4) {
                        Button(action: { sendCommand("pan", value: -50) }) {
                            Image(systemName: "arrowtriangle.left.fill")
                                .font(.title2)
                                .frame(width: 50, height: 50)
                        }
                        .buttonStyle(.bordered)
                        
                        Button(action: { sendCommand("pan", value: 0) }) {
                            Image(systemName: "circle.fill")
                                .font(.title2)
                                .frame(width: 50, height: 50)
                        }
                        .buttonStyle(.bordered)
                        
                        Button(action: { sendCommand("pan", value: 50) }) {
                            Image(systemName: "arrowtriangle.right.fill")
                                .font(.title2)
                                .frame(width: 50, height: 50)
                        }
                        .buttonStyle(.bordered)
                    }
                    
                    // Down
                    Button(action: { sendCommand("tilt", value: -50) }) {
                        Image(systemName: "arrowtriangle.down.fill")
                            .font(.title2)
                            .frame(width: 50, height: 50)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding()
            .background(Color.gray.opacity(0.2))
            .cornerRadius(8)
            
            // Zoom Control
            VStack(spacing: 8) {
                Text("Zoom")
                    .font(.headline)
                
                HStack {
                    Button(action: { 
                        zoomLevel = max(1, zoomLevel - 1)
                        sendCommand("zoom", value: zoomLevel)
                    }) {
                        Image(systemName: "minus.magnifyingglass")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    
                    Slider(value: $zoomLevel, in: 1...10, step: 0.1)
                        .onChange(of: zoomLevel) { newValue in
                            sendCommand("zoom", value: newValue)
                        }
                    
                    Button(action: { 
                        zoomLevel = min(10, zoomLevel + 1)
                        sendCommand("zoom", value: zoomLevel)
                    }) {
                        Image(systemName: "plus.magnifyingglass")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding()
            .background(Color.gray.opacity(0.2))
            .cornerRadius(8)
            
            // Focus Control
            VStack(spacing: 8) {
                Text("Focus: \(String(format: "%.0f", focusLevel))%")
                    .font(.headline)
                
                Slider(value: $focusLevel, in: 0...100, step: 1)
                    .onChange(of: focusLevel) { newValue in
                        sendCommand("focus", value: newValue)
                    }
            }
            .padding()
            .background(Color.gray.opacity(0.2))
            .cornerRadius(8)
        }
        .padding()
    }
    
    private func sendCommand(_ command: String, value: Double) {
        // Commands would be sent to camera via HTTP API or serial
        print("Command: \(command), Value: \(value)")
    }
}

#Preview {
    PTZControlsView()
}
