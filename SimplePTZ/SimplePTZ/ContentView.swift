import AVFoundation
import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var camera = CameraSettings()
    @State private var draft = CameraSettings()
    @State private var preview = CameraSurface()
    @State private var showSettings = false
    @State private var previewEnabled = false
    @State private var streaming = false
    @State private var streamError: String?
    @State private var settingsError: String?
    @State private var controlError: String?
    @State private var moving = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    PreviewSurface(surface: preview)
                        .aspectRatio(16 / 9, contentMode: .fit)
                        .background(.black)
                        .clipShape(.rect(cornerRadius: 12))
                        .accessibilityLabel("Camera preview")
                    if let streamError {
                        Text(streamError).foregroundStyle(.red)
                    } else if previewEnabled && !streaming {
                        ProgressView("Connecting to camera")
                    } else if streaming {
                        Label("Live", systemImage: "video.fill").foregroundStyle(.green)
                    }
                    Button(previewEnabled ? "Stop Preview" : "Start Preview") {
                        previewEnabled.toggle()
                    }
                    .buttonStyle(.borderedProminent)

                    VStack(spacing: 8) {
                        control(.up, "Tilt up", "arrow.up")
                        HStack {
                            control(.left, "Pan left", "arrow.left")
                            control(.stop, "Stop", "stop.fill")
                            control(.right, "Pan right", "arrow.right")
                        }
                        control(.down, "Tilt down", "arrow.down")
                        HStack {
                            control(.zoomOut, "Zoom out", "minus.magnifyingglass")
                            control(.zoomIn, "Zoom in", "plus.magnifyingglass")
                        }
                        HStack {
                            control(.focusOut, "Focus out", "minus")
                            Text("Focus")
                            control(.focusIn, "Focus in", "plus")
                        }
                    }
                    .buttonStyle(.bordered)
                    if let controlError {
                        Text(controlError).foregroundStyle(.red)
                    }
                    if let settingsError {
                        Text(settingsError).foregroundStyle(.red)
                    }
                }
                .padding()
            }
            .navigationTitle("SimplePTZ")
            .toolbar {
                Button("Camera Settings", systemImage: "gear") {
                    draft = camera
                    settingsError = nil
                    showSettings = true
                }
                .disabled(moving)
            }
        }
        .sheet(isPresented: $showSettings) { settings }
        .onAppear {
            do { camera = try CameraSettings.load() }
            catch { settingsError = error.localizedDescription }
        }
        .task(id: previewEnabled && scenePhase == .active && !showSettings ? camera : nil) {
            await watchPreview()
        }
    }

    private var settings: some View {
        NavigationStack {
            Form {
                TextField("Camera host", text: $draft.host)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("HTTP port", text: $draft.port).keyboardType(.numberPad)
                TextField("Stream path", text: $draft.path)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Username", text: $draft.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Password (can be empty)", text: $draft.password)
                if let settingsError { Text(settingsError).foregroundStyle(.red) }
            }
            .navigationTitle("Camera Settings")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        settingsError = nil
                        showSettings = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do {
                            try draft.save()
                            camera = draft
                            controlError = nil
                            settingsError = nil
                            showSettings = false
                        } catch { settingsError = error.localizedDescription }
                    }
                }
            }
        }
    }

    private func control(_ movement: CameraConnection.Movement, _ label: String, _ icon: String) -> some View {
        Button {
            moving = true
            controlError = nil
            let target = camera
            Task {
                defer { moving = false }
                if movement != .stop {
                    do {
                        try await CameraConnection.move(movement, camera: target)
                        try await Task.sleep(for: .milliseconds(200))
                    } catch { controlError = error.localizedDescription }
                }
                do { try await CameraConnection.move(.stop, camera: target) }
                catch {
                    let message = "Could not stop camera movement: \(error.localizedDescription)"
                    controlError = controlError.map { "\($0) \(message)" } ?? message
                }
            }
        } label: {
            Image(systemName: icon).frame(width: 44, height: 32)
        }
        .accessibilityLabel(label)
        .disabled(moving)
    }

    private func watchPreview() async {
        guard !Task.isCancelled else { return }
        let renderer = preview.videoLayer.sampleBufferRenderer
        renderer.flush(removingDisplayedImage: true, completionHandler: nil)
        streaming = false
        streamError = nil
        guard previewEnabled, scenePhase == .active, !showSettings else { return }
        do {
            try await CameraConnection.watch(camera) { sample in
                guard !Task.isCancelled else { return }
                if renderer.status == .failed {
                    streamError = renderer.error?.localizedDescription ?? "The video decoder could not display the stream."
                    streaming = false
                    return
                }
                renderer.enqueue(sample)
                streaming = true
            }
        } catch {
            guard !Task.isCancelled else { return }
            streaming = false
            streamError = error.localizedDescription
        }
    }
}

private struct PreviewSurface: UIViewRepresentable {
    let surface: CameraSurface

    func makeUIView(context: Context) -> CameraSurface {
        surface.videoLayer.videoGravity = .resizeAspect
        return surface
    }

    func updateUIView(_ view: CameraSurface, context: Context) {}
}
