import SwiftUI

struct RestTimerOverlay: View {
    let totalSeconds: Int
    @Binding var isPresented: Bool
    /// The absolute wall-clock time when the timer should hit zero.
    @State private var endDate: Date
    /// Extra seconds the user has added (via +30s) while paused, not yet applied to endDate.
    @State private var pausedRemaining: Int
    @State private var remainingSeconds: Int
    @State private var timer: Timer?
    @State private var isRunning = true

    init(totalSeconds: Int, isPresented: Binding<Bool>) {
        self.totalSeconds = totalSeconds
        self._isPresented = isPresented
        let end = Date().addingTimeInterval(Double(totalSeconds))
        self._endDate = State(initialValue: end)
        self._pausedRemaining = State(initialValue: totalSeconds)
        self._remainingSeconds = State(initialValue: totalSeconds)
    }

    private var progress: Double {
        guard totalSeconds > 0 else { return 0 }
        return Double(totalSeconds - remainingSeconds) / Double(totalSeconds)
    }

    private var timeString: String {
        let mins = remainingSeconds / 60
        let secs = remainingSeconds % 60
        return String(format: "%d:%02d", mins, secs)
    }

    var body: some View {
        VStack(spacing: K.Spacing.xl) {
            Spacer()

            // Timer ring
            ZStack {
                Circle()
                    .stroke(K.Colors.surfaceBorder, lineWidth: 4)
                    .frame(width: 200, height: 200)

                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(K.Colors.accent, style: StrokeStyle(lineWidth: 4, lineCap: .butt))
                    .frame(width: 200, height: 200)
                    .rotationEffect(.degrees(-90))
                    .animation(K.Animation.fast, value: progress)

                VStack(spacing: K.Spacing.xs) {
                    Text("REST")
                        .sectionHeader()

                    Text(timeString)
                        .font(.keelMonoLarge)
                        .foregroundStyle(K.Colors.primary)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
            }

            // Controls
            HStack(spacing: K.Spacing.xxl) {
                // Add 30s
                Button {
                    if isRunning {
                        endDate = endDate.addingTimeInterval(30)
                    } else {
                        pausedRemaining += 30
                    }
                    withAnimation { remainingSeconds += 30 }
                } label: {
                    Text("+30s")
                        .font(.keelCaption)
                        .foregroundStyle(K.Colors.secondary)
                        .padding(.horizontal, K.Spacing.lg)
                        .padding(.vertical, K.Spacing.sm)
                        .overlay(
                            RoundedRectangle(cornerRadius: K.Radius.sharp)
                                .stroke(K.Colors.surfaceBorder, lineWidth: 1)
                        )
                }

                // Play/Pause
                Button {
                    isRunning.toggle()
                    if isRunning {
                        // Resume: set a new end date from the paused remaining time
                        endDate = Date().addingTimeInterval(Double(pausedRemaining))
                        startTimer()
                    } else {
                        // Pause: capture remaining seconds
                        pausedRemaining = remainingSeconds
                        timer?.invalidate()
                    }
                } label: {
                    Image(systemName: isRunning ? "pause.fill" : "play.fill")
                        .font(.title2)
                        .foregroundStyle(K.Colors.primary)
                        .frame(width: 56, height: 56)
                        .background(K.Colors.surfaceLight)
                        .clipShape(RoundedRectangle(cornerRadius: K.Radius.sharp))
                }

                // Skip
                Button {
                    dismiss()
                } label: {
                    Text("Skip")
                        .font(.keelCaption)
                        .foregroundStyle(K.Colors.secondary)
                        .padding(.horizontal, K.Spacing.lg)
                        .padding(.vertical, K.Spacing.sm)
                        .overlay(
                            RoundedRectangle(cornerRadius: K.Radius.sharp)
                                .stroke(K.Colors.surfaceBorder, lineWidth: 1)
                        )
                }
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ultraThinMaterial.opacity(0.97))
        .background(K.Colors.background.opacity(0.85))
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            startTimer()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            timer?.invalidate()
        }
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            Task { @MainActor in
                let remaining = Int(ceil(endDate.timeIntervalSinceNow))
                if remaining > 0 {
                    withAnimation {
                        remainingSeconds = remaining
                    }
                } else {
                    withAnimation { remainingSeconds = 0 }
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    dismiss()
                }
            }
        }
    }

    private func dismiss() {
        timer?.invalidate()
        isPresented = false
    }
}
