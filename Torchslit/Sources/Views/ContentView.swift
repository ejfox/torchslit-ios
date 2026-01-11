import SwiftUI

struct ContentView: View {
    @EnvironmentObject var cameraManager: CameraManager
    @State private var showSettings = false

    var body: some View {
        ZStack {
            // Camera preview
            CameraPreviewView()
                .ignoresSafeArea()

            // Main controls overlay
            VStack {
                // Top bar: status + settings
                TopBarView(showSettings: $showSettings)

                Spacer()

                // Recording indicator
                if cameraManager.isCapturing {
                    RecordingIndicatorView()
                }

                Spacer()

                // Bottom controls
                ControlsView()
                    .padding(.bottom, 40)
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
    }
}

// MARK: - Top Bar

struct TopBarView: View {
    @EnvironmentObject var cameraManager: CameraManager
    @Binding var showSettings: Bool

    var body: some View {
        HStack {
            // Blend mode indicator
            Text(cameraManager.blendMode.rawValue)
                .font(.caption)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.ultraThinMaterial)
                .clipShape(Capsule())

            Spacer()

            // Thermal warning
            if cameraManager.thermalState != .nominal {
                Image(systemName: "thermometer.high")
                    .foregroundColor(.orange)
            }

            // Settings button
            Button(action: { showSettings = true }) {
                Image(systemName: "gearshape")
                    .font(.title2)
                    .foregroundColor(.white)
            }
            .padding(.trailing, 8)
        }
        .padding(.horizontal)
        .padding(.top, 8)
    }
}

// MARK: - Recording Indicator

struct RecordingIndicatorView: View {
    @EnvironmentObject var cameraManager: CameraManager
    @State private var isPulsing = false

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(.red)
                    .frame(width: 12, height: 12)
                    .scaleEffect(isPulsing ? 1.2 : 1.0)
                    .animation(.easeInOut(duration: 0.5).repeatForever(), value: isPulsing)

                Text(cameraManager.formattedDuration)
                    .font(.system(.title, design: .monospaced))
                    .fontWeight(.medium)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial)
            .clipShape(Capsule())

            Text("\(cameraManager.frameCount) frames")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .onAppear { isPulsing = true }
    }
}

// MARK: - Controls

struct ControlsView: View {
    @EnvironmentObject var cameraManager: CameraManager

    var body: some View {
        VStack(spacing: 24) {
            // Torch controls
            TorchControlsView()

            // Main capture button
            HStack(spacing: 60) {
                // Burst button
                BurstButton()

                // Start/Stop button
                CaptureButton()

                // Mode selector
                ModeButton()
            }
        }
        .padding(.horizontal)
    }
}

// MARK: - Capture Button

struct CaptureButton: View {
    @EnvironmentObject var cameraManager: CameraManager

    var body: some View {
        Button(action: {
            if cameraManager.isCapturing {
                cameraManager.stopCapture()
            } else {
                cameraManager.startCapture()
            }
        }) {
            ZStack {
                Circle()
                    .stroke(.white, lineWidth: 4)
                    .frame(width: 80, height: 80)

                if cameraManager.isCapturing {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(.red)
                        .frame(width: 32, height: 32)
                } else {
                    Circle()
                        .fill(.white)
                        .frame(width: 68, height: 68)
                }
            }
        }
        .sensoryFeedback(.impact, trigger: cameraManager.isCapturing)
    }
}

// MARK: - Burst Button

struct BurstButton: View {
    @EnvironmentObject var cameraManager: CameraManager
    @State private var isPressed = false

    var body: some View {
        Button(action: {
            cameraManager.triggerBurst()
        }) {
            ZStack {
                Circle()
                    .fill(cameraManager.isTorchActive ? .yellow : .gray.opacity(0.3))
                    .frame(width: 56, height: 56)

                Image(systemName: "bolt.fill")
                    .font(.title2)
                    .foregroundColor(cameraManager.isTorchActive ? .black : .white)
            }
        }
        .disabled(!cameraManager.isCapturing || !cameraManager.torchAvailable)
        .opacity(cameraManager.isCapturing ? 1.0 : 0.5)
        .sensoryFeedback(.impact(weight: .heavy), trigger: cameraManager.isTorchActive)
    }
}

// MARK: - Mode Button

struct ModeButton: View {
    @EnvironmentObject var cameraManager: CameraManager

    var body: some View {
        Menu {
            ForEach(CaptureMode.allCases, id: \.self) { mode in
                Button(action: { cameraManager.captureMode = mode }) {
                    Label(mode.rawValue, systemImage: mode.icon)
                }
            }
        } label: {
            ZStack {
                Circle()
                    .fill(.gray.opacity(0.3))
                    .frame(width: 56, height: 56)

                Image(systemName: cameraManager.captureMode.icon)
                    .font(.title2)
                    .foregroundColor(.white)
            }
        }
    }
}

// MARK: - Torch Controls

struct TorchControlsView: View {
    @EnvironmentObject var cameraManager: CameraManager

    var body: some View {
        VStack(spacing: 12) {
            // Intensity slider
            HStack {
                Image(systemName: "sun.min")
                    .foregroundColor(.secondary)

                Slider(value: $cameraManager.torchIntensity, in: 0.1...1.0)
                    .tint(.yellow)

                Image(systemName: "sun.max")
                    .foregroundColor(.secondary)

                Text("\(Int(cameraManager.torchIntensity * 100))%")
                    .font(.caption)
                    .frame(width: 40)
            }

            // Duration selector
            HStack(spacing: 8) {
                ForEach(BurstDuration.allCases, id: \.self) { duration in
                    Button(action: { cameraManager.burstDuration = duration }) {
                        Text(duration.label)
                            .font(.caption)
                            .fontWeight(cameraManager.burstDuration == duration ? .bold : .regular)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                cameraManager.burstDuration == duration
                                    ? Color.yellow
                                    : Color.gray.opacity(0.3)
                            )
                            .foregroundColor(
                                cameraManager.burstDuration == duration ? .black : .white
                            )
                            .clipShape(Capsule())
                    }
                }
            }
        }
        .padding()
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

#Preview {
    ContentView()
        .environmentObject(CameraManager())
}
