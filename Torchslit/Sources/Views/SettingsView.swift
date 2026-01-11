import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var cameraManager: CameraManager
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            List {
                // Blend Mode
                Section("Accumulation") {
                    Picker("Blend Mode", selection: $cameraManager.blendMode) {
                        ForEach(BlendMode.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(blendModeDescription)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                // Capture Mode
                Section("Capture Mode") {
                    Picker("Mode", selection: $cameraManager.captureMode) {
                        ForEach(CaptureMode.allCases, id: \.self) { mode in
                            Label(mode.rawValue, systemImage: mode.icon).tag(mode)
                        }
                    }
                    .pickerStyle(.inline)

                    if cameraManager.captureMode == .intervalBurst {
                        IntervalSettingsView()
                    }
                }

                // Torch Settings
                Section("Torch") {
                    HStack {
                        Text("Default Intensity")
                        Spacer()
                        Text("\(Int(cameraManager.torchIntensity * 100))%")
                            .foregroundColor(.secondary)
                    }

                    Slider(value: $cameraManager.torchIntensity, in: 0.1...1.0)
                        .tint(.yellow)

                    Picker("Default Duration", selection: $cameraManager.burstDuration) {
                        ForEach(BurstDuration.allCases, id: \.self) { duration in
                            Text(duration.label).tag(duration)
                        }
                    }
                }

                // Safety
                Section("Safety") {
                    HStack {
                        Image(systemName: thermalIcon)
                            .foregroundColor(thermalColor)
                        Text("Thermal State")
                        Spacer()
                        Text(thermalLabel)
                            .foregroundColor(.secondary)
                    }

                    Text("Torch will automatically dim or disable if device overheats.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                // About
                Section("About") {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text("1.0.0")
                            .foregroundColor(.secondary)
                    }

                    Link("Documentation", destination: URL(string: "https://torchslit.app/docs")!)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var blendModeDescription: String {
        switch cameraManager.blendMode {
        case .max:
            return "Brightest pixel wins. Best for light trails and star trails."
        case .additive:
            return "Pixels add together. Classic long exposure look."
        case .average:
            return "Smooth averaging. Best for water and traffic smoothing."
        }
    }

    private var thermalIcon: String {
        switch cameraManager.thermalState {
        case .nominal: return "thermometer.medium"
        case .fair: return "thermometer.medium"
        case .serious: return "thermometer.high"
        case .critical: return "thermometer.high"
        @unknown default: return "thermometer.medium"
        }
    }

    private var thermalColor: Color {
        switch cameraManager.thermalState {
        case .nominal: return .green
        case .fair: return .yellow
        case .serious: return .orange
        case .critical: return .red
        @unknown default: return .gray
        }
    }

    private var thermalLabel: String {
        switch cameraManager.thermalState {
        case .nominal: return "Normal"
        case .fair: return "Warm"
        case .serious: return "Hot"
        case .critical: return "Critical"
        @unknown default: return "Unknown"
        }
    }
}

struct IntervalSettingsView: View {
    @State private var interval: Double = 3.0
    @State private var burstCount: Int = 0 // 0 = unlimited

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Interval")
                Spacer()
                Text("\(interval, specifier: "%.1f")s")
                    .foregroundColor(.secondary)
            }

            Slider(value: $interval, in: 1...10, step: 0.5)

            HStack {
                Text("Burst Count")
                Spacer()
                Text(burstCount == 0 ? "Unlimited" : "\(burstCount)")
                    .foregroundColor(.secondary)
            }

            Stepper("", value: $burstCount, in: 0...20)
                .labelsHidden()
        }
    }
}

#Preview {
    SettingsView()
        .environmentObject(CameraManager())
}
