import AVFoundation
import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage("camera.selectedProfile") private var selectedID = ""
    @State private var cameras: [CameraSettings] = []
    @State private var loaded = false
    @State private var draft = CameraSettings()
    @State private var preview = CameraSurface()
    @State private var showSettings = false
    @State private var showEditor = false
    @State private var previewEnabled = false
    @State private var streaming = false
    @State private var streamError: String?
    @State private var settingsError: String?
    @State private var editorError: String?
    @State private var controlError: String?
    @State private var moving = false

    private var camera: CameraSettings? {
        cameras.first { $0.id.uuidString == selectedID } ?? cameras.first
    }

    private var previewCamera: CameraSettings? {
        guard previewEnabled, scenePhase == .active, !showSettings,
              let camera, camera.cameraProtocol.supportsPreview else { return nil }
        return camera
    }

    var body: some View {
        let target = previewCamera
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if let camera {
                        cameraButtons(selected: camera.id)
                        if camera.cameraProtocol.supportsPreview {
                            previewControls
                        } else {
                            Label("Preview not available for SMTAV", systemImage: "video.slash")
                                .foregroundStyle(.secondary)
                        }
                    } else if loaded {
                        ContentUnavailableView("No Cameras", systemImage: "video.slash")
                    }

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
                        if !loaded { Button("Retry", action: loadCameras) }
                    }
                }
                .padding()
            }
            .navigationTitle("SimplePTZ")
            .toolbar {
                Button("Camera Settings", systemImage: "gear") {
                    settingsError = nil
                    showEditor = false
                    showSettings = true
                }
                .disabled(moving || !loaded)
            }
        }
        .sheet(isPresented: $showSettings) { settings }
        .onAppear { if !loaded { loadCameras() } }
        .onChange(of: selectedID) { controlError = nil }
        .task(id: target) {
            await watchPreview(target)
        }
    }

    private func cameraButtons(selected: UUID) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8),
                            count: dynamicTypeSize.isAccessibilitySize ? 2 : 4)
        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(cameras) { profile in
                let isSelected = profile.id == selected
                Button {
                    selectedID = profile.id.uuidString
                } label: {
                    Text(profile.name)
                        .font(.subheadline.weight(isSelected ? .semibold : .regular))
                        .multilineTextAlignment(.center)
                        .lineLimit(2, reservesSpace: true)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(isSelected ? Color.accentColor.opacity(0.16) : Color.secondary.opacity(0.10),
                                    in: .rect(cornerRadius: 8))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(isSelected ? Color.accentColor : Color.clear)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(profile.name)
                .accessibilityValue(profile.cameraProtocol.rawValue)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .disabled(moving)
    }

    private var previewControls: some View {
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
        }
    }

    private var settings: some View {
        NavigationStack {
            List {
                ForEach(cameras) { profile in
                    Button {
                        edit(profile)
                    } label: {
                        LabeledContent(profile.name, value: profile.cameraProtocol.rawValue)
                    }
                    .swipeActions(allowsFullSwipe: false) {
                        Button("Delete", systemImage: "trash", role: .destructive) { delete(profile) }
                    }
                }
                if let settingsError { Text(settingsError).foregroundStyle(.red) }
            }
            .navigationTitle("Cameras")
            .navigationDestination(isPresented: $showEditor) { cameraEditor }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        settingsError = nil
                        showSettings = false
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Add Camera", systemImage: "plus") {
                        edit(CameraSettings(name: "Camera \(cameras.count + 1)", host: ""))
                    }
                }
            }
        }
    }

    private var cameraEditor: some View {
        Form {
            TextField("Name", text: $draft.name)
            Picker("Protocol", selection: $draft.cameraProtocol) {
                ForEach(CameraProtocol.allCases, id: \.self) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            TextField("Camera host", text: $draft.host)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            TextField("HTTP port", text: $draft.port).keyboardType(.numberPad)
            if draft.cameraProtocol.supportsPreview {
                TextField("Stream path", text: $draft.path)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            TextField("Username", text: $draft.username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("Password (can be empty)", text: $draft.password)
            if let editorError { Text(editorError).foregroundStyle(.red) }
        }
        .navigationTitle(cameras.contains { $0.id == draft.id } ? "Edit Camera" : "Add Camera")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    do {
                        let isNew = !cameras.contains { $0.id == draft.id }
                        cameras = try draft.save(in: cameras)
                        if isNew { selectedID = draft.id.uuidString }
                        if selectedID == draft.id.uuidString { controlError = nil }
                        showEditor = false
                    } catch { editorError = error.localizedDescription }
                }
            }
        }
    }

    private func loadCameras() {
        do {
            cameras = try CameraSettings.loadAll()
            selectedID = camera?.id.uuidString ?? ""
            settingsError = nil
            loaded = true
        } catch { settingsError = error.localizedDescription }
    }

    private func edit(_ profile: CameraSettings) {
        draft = profile
        settingsError = nil
        editorError = nil
        showEditor = true
    }

    private func delete(_ profile: CameraSettings) {
        do {
            cameras = try profile.delete(from: cameras)
            selectedID = camera?.id.uuidString ?? ""
            settingsError = nil
        } catch { settingsError = error.localizedDescription }
    }

    private func control(_ movement: CameraConnection.Movement, _ label: String, _ icon: String) -> some View {
        Button {
            guard let target = camera else { return }
            moving = true
            controlError = nil
            Task {
                defer { moving = false }
                if movement != .stop {
                    do {
                        try await CameraConnection.move(movement, camera: target)
                        try await Task.sleep(for: .milliseconds(200))
                    } catch { controlError = error.localizedDescription }
                }
                do { try await CameraConnection.move(movement, stopping: true, camera: target) }
                catch {
                    let message = "Could not stop camera movement: \(error.localizedDescription)"
                    controlError = controlError.map { "\($0) \(message)" } ?? message
                }
            }
        } label: {
            Image(systemName: icon).frame(width: 44, height: 32)
        }
        .accessibilityLabel(label)
        .disabled(moving || camera == nil)
    }

    private func watchPreview(_ target: CameraSettings?) async {
        guard !Task.isCancelled, target == previewCamera else { return }
        let renderer = preview.videoLayer.sampleBufferRenderer
        renderer.flush(removingDisplayedImage: true, completionHandler: nil)
        streaming = false
        streamError = nil
        guard let target else { return }
        do {
            try await CameraConnection.watch(target) { sample in
                guard !Task.isCancelled, target == previewCamera else { return }
                if renderer.status == .failed {
                    streamError = renderer.error?.localizedDescription ?? "The video decoder could not display the stream."
                    streaming = false
                    return
                }
                renderer.enqueue(sample)
                streaming = true
            }
        } catch {
            guard !Task.isCancelled, target == previewCamera else { return }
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
