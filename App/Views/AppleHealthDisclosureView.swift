import SwiftUI

/// Explains the Apple APIs used by scheduling without implying access to health records.
struct AppleHealthDisclosureView: View {
    var body: some View {
        Text("Watch Workout Pro uses Apple HealthKit for workout types and WorkoutKit to schedule workouts on your Apple Watch.")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("appleHealthDisclosure")
    }
}
