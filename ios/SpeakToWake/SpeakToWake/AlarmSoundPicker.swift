import SwiftData
import SwiftUI

/// Cards for each alarm sound. Tapping one picks it and plays a short preview.
/// Used in Settings > Sound and in onboarding.
struct AlarmSoundPicker: View {
    @AppStorage(AppSettings.Key.alarmSound) private var selected = AlarmSoundOption.standard.rawValue
    @Query private var alarms: [AlarmConfig]

    var body: some View {
        VStack(spacing: 10) {
            ForEach(AlarmSoundOption.allCases) { option in
                Button { choose(option) } label: { row(option) }
                    .buttonStyle(.plain)
            }
        }
        .onDisappear { AlarmSound.shared.stopPreview() }
    }

    private func choose(_ option: AlarmSoundOption) {
        AlarmSound.shared.preview(option)
        guard option.rawValue != selected else { return }
        selected = option.rawValue
        // AlarmKit keeps the sound an alarm was scheduled with, so schedule them again.
        let alarms = alarms
        Task { await AlarmController.shared.rescheduleAll(alarms) }
    }

    private func row(_ option: AlarmSoundOption) -> some View {
        let isSelected = option.rawValue == selected
        return HStack(spacing: 14) {
            Image(systemName: option.icon)
                .font(.headline)
                .foregroundStyle(Theme.accent)
                .frame(width: 40, height: 40)
                .background(Theme.chip, in: .rect(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 2) {
                Text(option.name).font(.headline)
                Text(option.detail).font(.subheadline).foregroundStyle(Theme.muted)
            }
            Spacer()
            Image(systemName: isSelected ? "checkmark.circle.fill" : "play.circle")
                .font(.title2)
                .foregroundStyle(isSelected ? Theme.accent : Theme.off)
        }
        .padding(14)
        .background(Theme.card, in: .rect(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20).strokeBorder(isSelected ? Theme.accent : .clear, lineWidth: 2)
        }
        .contentShape(.rect)
        .accessibilityLabel("\(option.name), \(option.detail)")
        .accessibilityHint("Plays a preview")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
