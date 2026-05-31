import SwiftUI
import UIKit

// MARK: - Global tap-to-dismiss-keyboard

/// UITapGestureRecognizer installed on every UIWindow so a tap anywhere outside
/// an editable control resigns first responder. `cancelsTouchesInView = false`
/// lets all underlying buttons/links/text fields keep working; the delegate
/// skips touches that landed on a `UIControl` so tapping a TextField focuses it
/// instead of dismissing the keyboard.
@MainActor
private final class KeyboardDismissDelegate: NSObject, UIGestureRecognizerDelegate {
    static let shared = KeyboardDismissDelegate()

    @objc func dismiss() {
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil, from: nil, for: nil
        )
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var view = touch.view
        while let v = view {
            if v is UIControl { return false }
            view = v.superview
        }
        return true
    }
}

@MainActor
private func installGlobalKeyboardDismissOnTap() {
    let delegate = KeyboardDismissDelegate.shared
    for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
        for window in scene.windows {
            let already = window.gestureRecognizers?.contains {
                ($0 as? UITapGestureRecognizer)?.delegate === delegate
            } ?? false
            guard !already else { continue }
            let tap = UITapGestureRecognizer(target: delegate, action: #selector(KeyboardDismissDelegate.dismiss))
            tap.cancelsTouchesInView = false
            tap.delegate = delegate
            window.addGestureRecognizer(tap)
        }
    }
}

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext
    @State private var selectedTab: Tab = .today
    @State private var plateSettings = PlateSettings()
    @State private var restDaySettings = RestDaySettings()
    @State private var healthKitService: HealthKitService
    @State private var workoutSessionService: WorkoutSessionService

    enum Tab: String {
        case today, program, progress, settings
    }

    init() {
        let hks = HealthKitService()
        _healthKitService = State(initialValue: hks)
        _workoutSessionService = State(initialValue: WorkoutSessionService(healthStore: hks.healthStore))
    }

    private var isDevBuild: Bool {
        Bundle.main.bundleIdentifier?.hasSuffix(".dev") == true
    }

    var body: some View {
        VStack(spacing: 0) {
            if isDevBuild {
                Text("DEV")
                    .font(.system(size: 10, weight: .black, design: .monospaced))
                    .tracking(2)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 2)
                    .background(Color(red: 0.72, green: 0.16, blue: 0.55))
            }
            if workoutSessionService.isSessionActive {
                LiveWorkoutBanner(
                    workoutService: workoutSessionService,
                    healthKitService: healthKitService
                )
            }

            TabView(selection: $selectedTab) {
            TodayView(workoutSession: workoutSessionService)
                .tabItem {
                    Label("Today", systemImage: "figure.strengthtraining.traditional")
                }
                .tag(Tab.today)

            ProgramOverviewView()
                .tabItem {
                    Label("Program", systemImage: "calendar")
                }
                .tag(Tab.program)

            ProgressView()
                .tabItem {
                    Label("Progress", systemImage: "chart.xyaxis.line")
                }
                .tag(Tab.progress)

            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape")
                }
                .tag(Tab.settings)
        }
        .environment(plateSettings)
        .environment(restDaySettings)
        .environment(healthKitService)
        .tint(K.Colors.accent)
        .task {
            await healthKitService.requestAuthorization()
            workoutSessionService.setupFocusFilterObservation()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                workoutSessionService.checkFocusState()
                let service = ProgramService(modelContext: modelContext)
                service.migrateExerciseNames()
                service.migrateLockedOneRepMaxes()
                service.migrateExistingWorkoutHistory()
                service.migrateExerciseFlags()
                service.migrateCompletedWorkouts()
                service.checkWeekTransition()
                ExerciseCatalogService(modelContext: modelContext).seedIfNeeded()
            }
        }
        .onChange(of: workoutSessionService.isSessionActive) { _, isActive in
            UIApplication.shared.isIdleTimerDisabled = isActive
        }
        .onAppear {
            installGlobalKeyboardDismissOnTap()
            let appearance = UITabBarAppearance()
            appearance.configureWithOpaqueBackground()
            appearance.backgroundColor = UIColor(K.Colors.surface)
            appearance.stackedLayoutAppearance.normal.iconColor = UIColor(K.Colors.tertiary)
            appearance.stackedLayoutAppearance.normal.titleTextAttributes = [.foregroundColor: UIColor(K.Colors.tertiary)]
            appearance.stackedLayoutAppearance.selected.iconColor = UIColor(K.Colors.accent)
            appearance.stackedLayoutAppearance.selected.titleTextAttributes = [.foregroundColor: UIColor(K.Colors.accent)]
            UITabBar.appearance().standardAppearance = appearance
            UITabBar.appearance().scrollEdgeAppearance = appearance
        }
        }
    }
}
