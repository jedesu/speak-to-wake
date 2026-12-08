import SwiftUI
import WakeCore

/// Settings, opened from the gear icon on every tab. Soft Dawn cards, one per group.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss

    @AppStorage(AppSettings.Key.promptsPerWake) private var promptsPerWake = AppSettings.freePromptsPerWake
    @AppStorage(AppSettings.Key.speakingOn) private var speakingOn = true
    @AppStorage(AppSettings.Key.gentleWakeUp) private var gentleWakeUp = false
    @AppStorage(AppSettings.Key.emergencyMinutes) private var emergencyMinutes = 3
    @AppStorage(AppSettings.Key.hasOnboarded) private var hasOnboarded = true
    @AppStorage(AppSettings.Key.language) private var languageCode = "zh-CN"
    @AppStorage(AppSettings.Key.alarmSound) private var alarmSound = AlarmSoundOption.standard.rawValue
    @Environment(\.modelContext) private var modelContext
    @State private var showingPaywall = false
    @State private var confirmingStartOver = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    group("Account") {
                        AccountCard()
                    }

                    group("Mingo Pro") {
                        Button { showingPaywall = true } label: {
                            navRow(Store.shared.isPro ? "Pro is on · Manage" : "Get Mingo Pro", icon: "crown")
                        }
                        .buttonStyle(.plain)
                        .sheet(isPresented: $showingPaywall) {
                            PaywallView { showingPaywall = false }
                        }
                    }

                    group("Language") {
                        NavigationLink {
                            ScrollView { LanguageList().padding(18) }
                                .background(Theme.ground)
                                .navigationTitle("Language")
                        } label: {
                            let language = LanguageOption.option(for: languageCode)
                            navRow("\(language.flag)  \(language.name)", icon: "globe")
                        }
                        .buttonStyle(.plain)
                    }

                    group("Wake-up challenge",
                          footer: "A wrong answer swaps in a different word. After two missed speaking prompts in a row, you get a tap quiz instead.") {
                        if Store.shared.isPro || AppSettings.isPro {  // AppSettings: demo Pro in simulator builds
                            HStack {
                                rowText("Answers to turn off", "How many you need to get right")
                                Spacer()
                                CountPicker(value: $promptsPerWake, range: AppSettings.promptsRange)
                            }
                            if promptsPerWake < AppSettings.freePromptsPerWake {
                                Label("Fewer than \(AppSettings.freePromptsPerWake) isn't recommended: you might turn the alarm off before you're really awake.",
                                      systemImage: "exclamationmark.triangle.fill")
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.accent)
                            }
                            divider
                            NavigationLink { QuizFormatsView() } label: {
                                navRow("Quiz formats", icon: "square.grid.2x2")
                            }
                            .buttonStyle(.plain)
                        } else {
                            Button { showingPaywall = true } label: {
                                HStack {
                                    rowText("Answers to turn off", "Change the number with Mingo Pro")
                                    Spacer()
                                    Text("\(AppSettings.freePromptsPerWake)")
                                        .font(.title2.weight(.heavy))
                                    Image(systemName: "lock.fill").foregroundStyle(Theme.muted)
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            divider
                            Toggle(isOn: $speakingOn) {
                                rowText("Speaking prompts", speakingOn ? "Say words out loud, plus tap quizzes"
                                                                       : "Tap quizzes only, for shared rooms")
                            }
                            .tint(Theme.accent)
                            divider
                            Button { showingPaywall = true } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "square.grid.2x2")
                                        .foregroundStyle(Theme.link)
                                        .frame(width: 32, height: 32)
                                        .background(Theme.chip, in: .rect(cornerRadius: 10))
                                    Text("Quiz formats").font(.headline)
                                    Spacer()
                                    Label("Pro", systemImage: "crown.fill")
                                        .font(.caption.weight(.heavy))
                                        .foregroundStyle(Theme.accent)
                                }
                                .frame(minHeight: 44)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    group("Sound",
                          footer: "The first ring uses your iPhone's alarm volume. During the challenge, Mingo plays the same sound at your phone's volume until you pass.") {
                        NavigationLink {
                            ScrollView { AlarmSoundPicker().padding(18) }
                                .background(Theme.ground)
                                .navigationTitle("Alarm sound")
                        } label: {
                            navRow(AlarmSoundOption(rawValue: alarmSound)?.name ?? "Alarm sound", icon: "speaker.wave.3")
                        }
                        .buttonStyle(.plain)
                        divider
                        Toggle(isOn: $gentleWakeUp) {
                            rowText("Gentle wake-up", "Starts quiet and gets louder over 30 seconds")
                        }
                        .tint(Theme.accent)
                        divider
                        VStack(alignment: .leading, spacing: 10) {
                            rowText("Emergency exit after", "A press-and-hold exit appears if you're stuck")
                            Picker("Emergency exit after", selection: $emergencyMinutes) {
                                Text("1 min").tag(1)
                                Text("3 min").tag(3)
                                Text("5 min").tag(5)
                            }
                            .pickerStyle(.segmented)
                        }
                        divider
                        VolumeCheckView()
                    }

                    group("Your data") {
                        Button {
                            hasOnboarded = false
                            dismiss()
                        } label: {
                            navRow("Show the welcome screens again", icon: "sparkles")
                        }
                        .buttonStyle(.plain)
                        divider
                        Button { confirmingStartOver = true } label: {
                            navRow("Start over", icon: "arrow.counterclockwise")
                        }
                        .buttonStyle(.plain)
                        .confirmationDialog("Start over?", isPresented: $confirmingStartOver, titleVisibility: .visible) {
                            Button("Erase everything and start over", role: .destructive) {
                                dismiss()
                                DemoData.startOver(modelContext)
                            }
                        } message: {
                            Text("Erases your words, answers, alarms and settings, signs you out and shows the welcome screens, like a new install.")
                        }
                    }

                    group("About") {
                        NavigationLink { LicenseView() } label: { navRow("Picture credits", icon: "photo") }
                            .buttonStyle(.plain)
                    }

                }
                .padding(.horizontal, 18)
                .padding(.bottom, 32)
            }
            .background(Theme.ground)
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    // MARK: Building blocks

    private func group<Content: View>(_ title: String, footer: String? = nil,
                                      @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.bold())
                .foregroundStyle(Theme.muted)
                .padding(.horizontal, 6)
                .padding(.top, 12)
            VStack(alignment: .leading, spacing: 12) {
                content()
            }
            .card(padding: 18)
            if let footer {
                Text(footer)
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 6)
            }
        }
    }

    private func rowText(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline)
            Text(detail).font(.subheadline).foregroundStyle(Theme.muted)
        }
    }

    private func navRow(_ title: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(Theme.link)
                .frame(width: 32, height: 32)
                .background(Theme.chip, in: .rect(cornerRadius: 10))
            Text(title).font(.headline)
            Spacer()
            Image(systemName: "chevron.right").font(.subheadline.bold()).foregroundStyle(Theme.muted)
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
    }

    private var divider: some View {
        Rectangle().fill(Theme.toggleOff).frame(height: 1)
    }
}

/// "−  3  +" in round chip buttons.
private struct CountPicker: View {
    @Binding var value: Int
    let range: ClosedRange<Int>

    var body: some View {
        HStack(spacing: 10) {
            step("minus", enabled: value > range.lowerBound) { value -= 1 }
                .accessibilityLabel("Fewer")
            Text("\(value)")
                .font(.title2.weight(.heavy))
                .monospacedDigit()
                .frame(minWidth: 24)
            step("plus", enabled: value < range.upperBound) { value += 1 }
                .accessibilityLabel("More")
        }
    }

    private func step(_ icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.headline)
                .foregroundStyle(enabled ? Theme.text : Theme.off)
                .frame(width: 44, height: 44)
                .background(Theme.chip, in: .circle)
        }
        .disabled(!enabled)
    }
}

/// Pro: choose which kinds of questions the alarm asks. At least one stays on.
private struct QuizFormatsView: View {
    @AppStorage(AppSettings.Key.speakingOn) private var speaking = true
    @AppStorage(AppSettings.Key.multipleChoiceOn) private var multipleChoice = true
    @AppStorage(AppSettings.Key.matchingOn) private var matching = true

    private var onCount: Int { [speaking, multipleChoice, matching].count { $0 } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 12) {
                    row($speaking, "Speaking", "Say it, hear and repeat, read a sentence aloud", icon: "mic.fill")
                    Rectangle().fill(Theme.toggleOff).frame(height: 1)
                    row($multipleChoice, "Multiple choice",
                        "Pick the meaning or the word, hear and tap, true or false, fill the blank", icon: "list.bullet")
                    Rectangle().fill(Theme.toggleOff).frame(height: 1)
                    row($matching, "Matching", "Match a picture to its word, or match four words to their meanings",
                        icon: "square.grid.2x2")
                }
                .card(padding: 18)
                Text("Keep at least one on. Words too short to say out loud (like 水) always get a multiple choice question.")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 6)
            }
            .padding(18)
        }
        .background(Theme.ground)
        .navigationTitle("Quiz formats")
    }

    private func row(_ isOn: Binding<Bool>, _ title: String, _ detail: String, icon: String) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .foregroundStyle(Theme.link)
                    .frame(width: 32, height: 32)
                    .background(Theme.chip, in: .rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(detail).font(.subheadline).foregroundStyle(Theme.muted)
                }
            }
        }
        .tint(Theme.accent)
        .disabled(isOn.wrappedValue && onCount == 1)  // the last one on can't be turned off
    }
}

/// Credits for the word pictures (the MIT license asks for its notice to be included).
private struct LicenseView: View {
    private var license: String {
        Bundle.main.url(forResource: "FLUENT-EMOJI-LICENSE", withExtension: "txt")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Word pictures are Microsoft Fluent Emoji (flat style), used under the MIT License.")
                    .font(.headline)
                Text(license)
                    .font(.footnote.monospaced())
                    .foregroundStyle(Theme.muted)
            }
            .card(padding: 20)
            .padding(18)
        }
        .background(Theme.ground)
        .navigationTitle("Picture credits")
    }
}

private struct SettingsButton: ViewModifier {
    @State private var showSettings = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { showSettings = true }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
    }
}

extension View {
    /// Adds the gear icon that opens Settings.
    func settingsButton() -> some View {
        modifier(SettingsButton())
    }
}
