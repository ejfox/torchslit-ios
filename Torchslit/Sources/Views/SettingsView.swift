import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var torch: TorchController
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            List {
                // Light Mode
                Section("Light Mode") {
                    Picker("Mode", selection: $torch.lightMode) {
                        ForEach(LightMode.allCases, id: \.self) { mode in
                            Label(mode.rawValue, systemImage: mode.icon).tag(mode)
                        }
                    }
                    .pickerStyle(.inline)

                    Text(torch.lightMode.hint)
                        .font(.caption)
                        .foregroundColor(.secondary)

                    if torch.lightMode == .strobe {
                        IntervalSettingsView()
                    }
                }

                // Torch Settings
                Section("Torch") {
                    HStack {
                        Text("Intensity")
                        Spacer()
                        Text("\(Int(torch.torchIntensity * 100))%")
                            .foregroundColor(.secondary)
                    }

                    Slider(value: $torch.torchIntensity, in: 0.1...1.0)
                        .tint(.yellow)

                    Picker("Flash Duration", selection: $torch.burstDuration) {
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

                    Text("The torch dims or disables automatically if the device overheats.")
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

    private var thermalIcon: String {
        switch torch.thermalState {
        case .serious, .critical: return "thermometer.high"
        default: return "thermometer.medium"
        }
    }

    private var thermalColor: Color {
        switch torch.thermalState {
        case .nominal: return .green
        case .fair: return .yellow
        case .serious: return .orange
        case .critical: return .red
        @unknown default: return .gray
        }
    }

    private var thermalLabel: String {
        switch torch.thermalState {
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
        .environmentObject(TorchController())
}
