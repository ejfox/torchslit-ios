import SwiftUI

struct ContentView: View {
    @EnvironmentObject var torch: TorchController
    @State private var showSettings = false

    var body: some View {
        ZStack {
            // The app is the light, not the camera — a dark stage keeps stray
            // screen glow out of your camera's exposure.
            Color.black.ignoresSafeArea()

            VStack {
                TopBarView(showSettings: $showSettings)

                Spacer()

                if torch.isRunning {
                    SessionIndicatorView()
                } else {
                    Text(torch.lightMode.hint)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                }

                Spacer()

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
    @EnvironmentObject var torch: TorchController
    @Binding var showSettings: Bool

    var body: some View {
        HStack {
            Label(torch.lightMode.rawValue, systemImage: torch.lightMode.icon)
                .font(.caption)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.ultraThinMaterial)
                .clipShape(Capsule())

            Spacer()

            if torch.thermalState != .nominal {
                Image(systemName: "thermometer.high")
                    .foregroundColor(.orange)
            }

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

// MARK: - Session Indicator

struct SessionIndicatorView: View {
    @EnvironmentObject var torch: TorchController
    @State private var isPulsing = false

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(.yellow)
                    .frame(width: 12, height: 12)
                    .scaleEffect(isPulsing ? 1.2 : 1.0)
                    .animation(.easeInOut(duration: 0.5).repeatForever(), value: isPulsing)

                Text(torch.formattedDuration)
                    .font(.system(.title, design: .monospaced))
                    .fontWeight(.medium)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial)
            .clipShape(Capsule())

            Text("\(torch.burstCount) bursts")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .onAppear { isPulsing = true }
    }
}

// MARK: - Controls

struct ControlsView: View {
    @EnvironmentObject var torch: TorchController

    var body: some View {
        VStack(spacing: 24) {
            TorchControlsView()

            HStack(spacing: 60) {
                BurstButton()
                SessionButton()
                ModeButton()
            }
        }
        .padding(.horizontal)
    }
}

// MARK: - Session Button (primary)

struct SessionButton: View {
    @EnvironmentObject var torch: TorchController

    var body: some View {
        Button(action: {
            if torch.isRunning { torch.stopSession() } else { torch.startSession() }
        }) {
            ZStack {
                Circle()
                    .stroke(.white, lineWidth: 4)
                    .frame(width: 80, height: 80)

                if torch.isRunning {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(.red)
                        .frame(width: 32, height: 32)
                } else {
                    Circle()
                        .fill(.yellow)
                        .frame(width: 68, height: 68)
                }
            }
        }
        .sensoryFeedback(.impact, trigger: torch.isRunning)
    }
}

// MARK: - Burst / Hold Button

struct BurstButton: View {
    @EnvironmentObject var torch: TorchController

    var body: some View {
        ZStack {
            Circle()
                .fill(torch.isTorchActive ? .yellow : .gray.opacity(0.3))
                .frame(width: 56, height: 56)

            Image(systemName: "bolt.fill")
                .font(.title2)
                .foregroundColor(torch.isTorchActive ? .black : .white)
        }
        .opacity(torch.torchAvailable ? 1.0 : 0.4)
        // Hold mode: torch on while pressed. Other modes: tap to fire one burst.
        .gesture(
            torch.lightMode == .hold
                ? DragGesture(minimumDistance: 0)
                    .onChanged { _ in if !torch.isTorchActive { torch.setTorchOn(true) } }
                    .onEnded { _ in torch.setTorchOn(false) }
                : nil
        )
        .onTapGesture {
            guard torch.lightMode != .hold else { return }
            torch.triggerBurst()
        }
        .sensoryFeedback(.impact(weight: .heavy), trigger: torch.isTorchActive)
    }
}

// MARK: - Mode Button

struct ModeButton: View {
    @EnvironmentObject var torch: TorchController

    var body: some View {
        Menu {
            ForEach(LightMode.allCases, id: \.self) { mode in
                Button(action: { torch.lightMode = mode }) {
                    Label(mode.rawValue, systemImage: mode.icon)
                }
            }
        } label: {
            ZStack {
                Circle()
                    .fill(.gray.opacity(0.3))
                    .frame(width: 56, height: 56)

                Image(systemName: torch.lightMode.icon)
                    .font(.title2)
                    .foregroundColor(.white)
            }
        }
    }
}

// MARK: - Torch Controls

struct TorchControlsView: View {
    @EnvironmentObject var torch: TorchController

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Image(systemName: "sun.min")
                    .foregroundColor(.secondary)

                Slider(value: $torch.torchIntensity, in: 0.1...1.0)
                    .tint(.yellow)

                Image(systemName: "sun.max")
                    .foregroundColor(.secondary)

                Text("\(Int(torch.torchIntensity * 100))%")
                    .font(.caption)
                    .frame(width: 40)
            }

            if torch.lightMode == .strobe {
                StrobeRateControl()
            } else {
                HStack(spacing: 8) {
                    ForEach(BurstDuration.allCases, id: \.self) { duration in
                        Button(action: { torch.burstDuration = duration }) {
                            Text(duration.label)
                                .font(.caption)
                                .fontWeight(torch.burstDuration == duration ? .bold : .regular)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    torch.burstDuration == duration
                                        ? Color.yellow
                                        : Color.gray.opacity(0.3)
                                )
                                .foregroundColor(
                                    torch.burstDuration == duration ? .black : .white
                                )
                                .clipShape(Capsule())
                        }
                    }
                }
            }
        }
        .padding()
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - Strobe Rate

struct StrobeRateControl: View {
    @EnvironmentObject var torch: TorchController

    private let presets: [Double] = [2, 5, 10, 15, 20]

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Image(systemName: "bolt.badge.clock")
                    .foregroundColor(.secondary)

                Slider(value: $torch.strobeHz, in: 1...25, step: 1)
                    .tint(.yellow)
                    .onChange(of: torch.strobeHz) { _, _ in torch.applyStrobeRate() }

                Text("\(Int(torch.strobeHz)) Hz")
                    .font(.caption.monospacedDigit())
                    .frame(width: 48, alignment: .trailing)
            }

            HStack(spacing: 8) {
                ForEach(presets, id: \.self) { hz in
                    Button {
                        torch.strobeHz = hz
                        torch.applyStrobeRate()
                    } label: {
                        Text("\(Int(hz))")
                            .font(.caption)
                            .fontWeight(Int(torch.strobeHz) == Int(hz) ? .bold : .regular)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Int(torch.strobeHz) == Int(hz) ? Color.yellow : Color.gray.opacity(0.3))
                            .foregroundColor(Int(torch.strobeHz) == Int(hz) ? .black : .white)
                            .clipShape(Capsule())
                    }
                }
            }
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(TorchController())
}
