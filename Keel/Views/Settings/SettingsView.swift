import SwiftUI
import SwiftData

// MARK: - Settings root (category list, drilldowns)

struct SettingsView: View {
    var body: some View {
        NavigationStack {
            ZStack {
                K.Colors.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: K.Spacing.sm) {
                        ProgramCategoryRow()
                        ScheduleCategoryRow()
                        EquipmentCategoryRow()
                        HealthCategoryRow()
                        AboutCategoryRow()

                        Spacer(minLength: 100)
                    }
                    .padding(K.Spacing.lg)
                    .padding(.top, K.Spacing.lg)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.large)
            .toolbarBackground(K.Colors.background, for: .navigationBar)
        }
    }
}

// MARK: - Category rows (top-level navigation)

private struct ProgramCategoryRow: View {
    @Query(filter: #Predicate<Program> { $0.isActive == true }) private var activePrograms: [Program]

    var body: some View {
        NavigationLink {
            ProgramSettingsPage()
        } label: {
            categoryRow(
                icon: "calendar.badge.clock",
                title: "Active Program",
                subtitle: activePrograms.first?.name ?? "No active program"
            )
        }
        .buttonStyle(.plain)
    }
}

private struct ScheduleCategoryRow: View {
    @Environment(RestDaySettings.self) private var restDaySettings

    private var subtitle: String {
        let rests = TrainingDay.allCases.filter { restDaySettings.isRestDay($0) }
        if rests.isEmpty { return "No rest days set" }
        return rests.map(\.shortName).joined(separator: ", ")
    }

    var body: some View {
        NavigationLink {
            ScheduleSettingsPage()
        } label: {
            categoryRow(icon: "moon.zzz", title: "Schedule", subtitle: "Rest days · \(subtitle)")
        }
        .buttonStyle(.plain)
    }
}

private struct EquipmentCategoryRow: View {
    @Environment(PlateSettings.self) private var plateSettings

    var body: some View {
        NavigationLink {
            EquipmentSettingsPage()
        } label: {
            categoryRow(
                icon: "scalemass",
                title: "Equipment",
                subtitle: "Plate calculator · \(plateSettings.weightUnit.label.uppercased())"
            )
        }
        .buttonStyle(.plain)
    }
}

private struct HealthCategoryRow: View {
    @Environment(HealthKitService.self) private var healthKitService

    var body: some View {
        NavigationLink {
            HealthSettingsPage()
        } label: {
            categoryRow(
                icon: "heart.fill",
                title: "Health",
                subtitle: healthKitService.isAuthorized ? "Connected" : "Not connected"
            )
        }
        .buttonStyle(.plain)
    }
}

private struct AboutCategoryRow: View {
    var body: some View {
        NavigationLink {
            AboutSettingsPage()
        } label: {
            categoryRow(icon: "info.circle", title: "About", subtitle: "Version, credits")
        }
        .buttonStyle(.plain)
    }
}

@ViewBuilder
private func categoryRow(icon: String, title: String, subtitle: String) -> some View {
    HStack(spacing: K.Spacing.md) {
        Image(systemName: icon)
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(K.Colors.accent)
            .frame(width: 28)

        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.keelHeadline)
                .foregroundStyle(K.Colors.primary)
            Text(subtitle)
                .font(.keelCaption)
                .foregroundStyle(K.Colors.secondary)
                .lineLimit(1)
        }

        Spacer()

        Image(systemName: "chevron.right")
            .font(.caption)
            .foregroundStyle(K.Colors.tertiary)
    }
    .padding(K.Spacing.lg)
    .background(K.Colors.surface)
    .clipShape(RoundedRectangle(cornerRadius: K.Radius.sharp))
}

// MARK: - Active Program subpage

private struct ProgramSettingsPage: View {
    @Environment(\.modelContext) private var modelContext
    @Query(filter: #Predicate<Program> { $0.isActive == true }) private var activePrograms: [Program]
    @State private var showNewCycleConfirm = false
    @State private var showResetConfirm = false

    private var program: Program? { activePrograms.first }

    var body: some View {
        ZStack {
            K.Colors.background.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: K.Spacing.xl) {
                    if let program {
                        programSection(program)
                    } else {
                        Text("No active program. Start one from the Program tab.")
                            .font(.keelBody)
                            .foregroundStyle(K.Colors.secondary)
                            .padding(K.Spacing.lg)
                    }

                    Spacer(minLength: 100)
                }
                .padding(K.Spacing.lg)
                .padding(.top, K.Spacing.lg)
            }
        }
        .navigationTitle("Active Program")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func programSection(_ program: Program) -> some View {
        VStack(alignment: .leading, spacing: K.Spacing.md) {
            VStack(spacing: 1) {
                settingsRow(label: "Name", value: program.name)

                HStack {
                    Text("Week")
                        .font(.keelBody)
                        .foregroundStyle(K.Colors.secondary)
                    Spacer()
                    Picker("Week", selection: Binding(
                        get: { program.currentWeek },
                        set: { newWeek in
                            ProgramService(modelContext: modelContext).setWeek(program, to: newWeek)
                        }
                    )) {
                        ForEach(1...program.totalWeeks, id: \.self) { week in
                            Text("Week \(week)").tag(week)
                        }
                    }
                    .tint(K.Colors.accent)
                }
                .padding(.horizontal, K.Spacing.lg)
                .padding(.vertical, K.Spacing.sm)
                .background(K.Colors.surface)

                HStack {
                    Text("Cycle")
                        .font(.keelBody)
                        .foregroundStyle(K.Colors.secondary)
                    Spacer()
                    Picker("Cycle", selection: Binding(
                        get: { program.currentCycleNumber },
                        set: { newCycle in
                            program.currentCycleNumber = max(1, newCycle)
                            try? modelContext.save()
                        }
                    )) {
                        ForEach(1...max(program.currentCycleNumber, 20), id: \.self) { cycle in
                            Text("Cycle \(cycle)").tag(cycle)
                        }
                    }
                    .tint(K.Colors.accent)
                }
                .padding(.horizontal, K.Spacing.lg)
                .padding(.vertical, K.Spacing.sm)
                .background(K.Colors.surface)

                settingsRow(label: "Unit", value: program.unit.label)
                settingsRow(label: "Training Days", value: program.trainingDays.map(\.shortName).joined(separator: ", "))
            }

            if program.currentWeek >= program.totalWeeks {
                Button {
                    showNewCycleConfirm = true
                } label: {
                    HStack {
                        Image(systemName: "arrow.clockwise")
                        Text("Start New Cycle")
                    }
                    .font(.keelHeadline)
                    .foregroundStyle(K.Colors.background)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, K.Spacing.lg)
                    .background(K.Colors.accent)
                    .clipShape(RoundedRectangle(cornerRadius: K.Radius.sharp))
                }
            }

            Button {
                showResetConfirm = true
            } label: {
                Text("Deactivate Program")
                    .font(.keelCaption)
                    .foregroundStyle(K.Colors.error)
            }
            .padding(.top, K.Spacing.sm)
        }
        .alert("Start New Cycle?", isPresented: $showNewCycleConfirm) {
            Button("Start") {
                let service = ProgramService(modelContext: modelContext)
                let orms = service.currentOneRepMaxes()
                service.startNewCycle(program, newOneRepMaxes: orms)
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This will reset all workouts and recalculate loads using your latest 1RMs. Cycle \(program.currentCycleNumber + 1) will begin.")
        }
        .alert("Deactivate Program?", isPresented: $showResetConfirm) {
            Button("Deactivate", role: .destructive) {
                program.isActive = false
                try? modelContext.save()
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Your workout data will be preserved but the program will no longer be active.")
        }
    }
}

// MARK: - Schedule subpage

private struct ScheduleSettingsPage: View {
    @Environment(RestDaySettings.self) private var restDaySettings

    var body: some View {
        ZStack {
            K.Colors.background.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: K.Spacing.md) {
                    Text("Toggle the days you don't train. Rest days hide today's workout on the Today tab.")
                        .font(.keelCaption)
                        .foregroundStyle(K.Colors.secondary)
                        .padding(.horizontal, K.Spacing.lg)

                    VStack(spacing: 1) {
                        ForEach(TrainingDay.allCases, id: \.rawValue) { day in
                            HStack {
                                Text(day.fullName)
                                    .font(.keelBody)
                                    .foregroundStyle(K.Colors.primary)
                                Spacer()
                                Toggle("", isOn: Binding(
                                    get: { restDaySettings.isRestDay(day) },
                                    set: { _ in restDaySettings.toggleRestDay(day) }
                                ))
                                .tint(K.Colors.accent)
                            }
                            .padding(.horizontal, K.Spacing.lg)
                            .padding(.vertical, K.Spacing.sm)
                            .background(K.Colors.surface)
                        }
                    }

                    Spacer(minLength: 100)
                }
                .padding(.vertical, K.Spacing.lg)
            }
        }
        .navigationTitle("Schedule")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Equipment subpage

private struct EquipmentSettingsPage: View {
    @Environment(PlateSettings.self) private var plateSettings
    @FocusState private var isInputFocused: Bool

    var body: some View {
        @Bindable var plateSettings = plateSettings

        ZStack {
            K.Colors.background.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: K.Spacing.lg) {
                    Text("PLATE CALCULATOR")
                        .sectionHeader()

                    VStack(spacing: 1) {
                        HStack {
                            Text("Unit")
                                .font(.keelBody)
                                .foregroundStyle(K.Colors.secondary)
                            Spacer()
                            Picker("", selection: $plateSettings.weightUnit) {
                                Text("LBS").tag(WeightUnit.lbs)
                                Text("KG").tag(WeightUnit.kg)
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 120)
                        }
                        .padding(.horizontal, K.Spacing.lg)
                        .padding(.vertical, K.Spacing.md)
                        .background(K.Colors.surface)

                        HStack {
                            Text("Bar Weight")
                                .font(.keelBody)
                                .foregroundStyle(K.Colors.secondary)
                            Spacer()
                            HStack(spacing: K.Spacing.xs) {
                                TextField(
                                    plateSettings.weightUnit == .kg ? "20" : "45",
                                    value: $plateSettings.barWeight,
                                    format: .number
                                )
                                .font(.keelMono)
                                .foregroundStyle(K.Colors.primary)
                                .multilineTextAlignment(.trailing)
                                .keyboardType(.decimalPad)
                                .focused($isInputFocused)
                                .frame(width: 60)
                                Text(plateSettings.weightUnit.label)
                                    .font(.keelCaption)
                                    .foregroundStyle(K.Colors.secondary)
                            }
                        }
                        .padding(.horizontal, K.Spacing.lg)
                        .padding(.vertical, K.Spacing.md)
                        .background(K.Colors.surface)

                        ForEach(plateSettings.currentPlateOptions, id: \.self) { plate in
                            HStack {
                                Text("\(plate.plateSettingsLabel) \(plateSettings.weightUnit.label)")
                                    .font(.keelBody)
                                    .foregroundStyle(K.Colors.primary)
                                Spacer()
                                Toggle("", isOn: Binding(
                                    get: { plateSettings.isPlateEnabled(plate) },
                                    set: { _ in plateSettings.togglePlate(plate) }
                                ))
                                .tint(K.Colors.accent)
                            }
                            .padding(.horizontal, K.Spacing.lg)
                            .padding(.vertical, K.Spacing.sm)
                            .background(K.Colors.surface)
                        }
                    }

                    Spacer(minLength: 100)
                }
                .padding(K.Spacing.lg)
            }
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { isInputFocused = false }
                        .foregroundStyle(K.Colors.accent)
                }
            }
        }
        .navigationTitle("Equipment")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Health subpage

private struct HealthSettingsPage: View {
    @Environment(HealthKitService.self) private var healthKitService

    var body: some View {
        ZStack {
            K.Colors.background.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: K.Spacing.md) {
                    if healthKitService.isAuthorized {
                        VStack(spacing: 1) {
                            settingsRow(label: "HealthKit", value: "Connected")
                            if let weight = healthKitService.latestBodyWeight {
                                settingsRow(label: "Body Weight", value: "\(Int(weight)) lbs")
                            }
                        }
                    } else {
                        Text("Connect HealthKit to sync workouts, body weight, and activity rings.")
                            .font(.keelCaption)
                            .foregroundStyle(K.Colors.secondary)

                        Button {
                            Task { await healthKitService.requestAuthorization() }
                        } label: {
                            HStack {
                                Image(systemName: "heart.fill")
                                Text("Connect HealthKit")
                            }
                            .font(.keelBody)
                            .foregroundStyle(K.Colors.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, K.Spacing.md)
                            .overlay(
                                RoundedRectangle(cornerRadius: K.Radius.sharp)
                                    .stroke(K.Colors.accent.opacity(0.3), lineWidth: 1)
                            )
                        }
                    }

                    Spacer(minLength: 100)
                }
                .padding(K.Spacing.lg)
            }
        }
        .navigationTitle("Health")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - About subpage

private struct AboutSettingsPage: View {
    var body: some View {
        ZStack {
            K.Colors.background.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: K.Spacing.md) {
                    VStack(spacing: 1) {
                        settingsRow(label: "App", value: "Keel")
                        settingsRow(label: "Version", value: "1.0.0")
                        settingsRow(label: "Build", value: bundleVersion)
                    }

                    Spacer(minLength: 100)
                }
                .padding(K.Spacing.lg)
            }
        }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var bundleVersion: String {
        (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "—"
    }
}

// MARK: - Shared row

@ViewBuilder
private func settingsRow(label: String, value: String) -> some View {
    HStack {
        Text(label)
            .font(.keelBody)
            .foregroundStyle(K.Colors.secondary)
        Spacer()
        Text(value)
            .font(.keelMono)
            .foregroundStyle(K.Colors.primary)
    }
    .padding(.horizontal, K.Spacing.lg)
    .padding(.vertical, K.Spacing.md)
    .background(K.Colors.surface)
}

private extension Double {
    var plateSettingsLabel: String {
        if self == self.rounded() && self >= 1 {
            return String(Int(self))
        }
        return String(format: "%.1f", self)
    }
}
