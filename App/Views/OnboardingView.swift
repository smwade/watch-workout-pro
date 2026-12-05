import SwiftUI

/// The Watch image reuses the App Store campaign’s Apple hardware and Workout screen.
struct OnboardingView: View {
    var onFinish: () -> Void
    @State private var page = 0
    private let titles = ["Made on iPhone.\nReady in Workout.", "Your idea.\nYour workout.", "Save it. Share it.\nGo work out."]
    private let details = [
        "Build your session here. Open Apple’s Workout app on your Apple Watch to follow each interval.",
        "Build it yourself, describe it with Apple Intelligence, or import a photo or file. Review the steps and save.",
        "Keep favorites, follow a program, or share a workout with a friend. Send it to Workout when you’re ready."
    ]
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Watch Workout Pro").font(.subheadline.weight(.semibold))
                Spacer()
                Button("Skip") { onFinish() }.accessibilityIdentifier("skipIntro")
            }.padding(.horizontal, 24).padding(.vertical, 16)
            TabView(selection: $page) {
                ForEach(0..<3) { index in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 22) {
                            illustration(index).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                                .frame(maxWidth: .infinity).padding(.vertical, 12)
                            Text(titles[index]).font(.largeTitle.bold()).tracking(-0.8)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("introTitle\(index)")
                            Text(details[index]).font(.body).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            if index == 2 {
                                Label("Anyone with your link can view the workout, including its notes.", systemImage: "link")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }.padding(.horizontal, 28).padding(.bottom, 16)
                            .frame(maxWidth: 540).frame(maxWidth: .infinity)
                    }.tag(index)
                }
            }.tabViewStyle(.page(indexDisplayMode: .never))
            VStack(spacing: 16) {
                HStack(spacing: 8) {
                    ForEach(0..<3) { index in
                        Button { page = index } label: {
                            Capsule().fill(index == page ? AppTheme.accent : AppTheme.outline)
                                .frame(width: index == page ? 24 : 8, height: 8)
                                .frame(minWidth: 32, minHeight: 32)
                        }.accessibilityLabel("Intro page \(index + 1) of 3")
                            .accessibilityAddTraits(index == page ? .isSelected : [])
                    }
                }
                Button {
                    if page == 2 { onFinish() } else { page += 1 }
                } label: {
                    Text(page == 2 ? "Get started" : "Next")
                        .fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 9)
                }.buttonStyle(WorkoutActionButtonStyle(prominent: true)).foregroundStyle(AppTheme.onAccent)
                    .accessibilityIdentifier(page == 2 ? "finishIntro" : "nextIntro")
            }.padding(.horizontal, 28).padding(.bottom, 20).frame(maxWidth: 540)
        }.frame(maxWidth: .infinity).background(AppTheme.background).tint(AppTheme.accent)
    }

    @ViewBuilder private func illustration(_ index: Int) -> some View {
        switch index {
        case 0: watchIllustration
        case 1: creationIllustration
        case 2: sharingIllustration
        default: sharingIllustration
        }
    }
    // Same composite as the promo campaign: Apple Series 11 product bezel and
    // WorkoutKit WWDC23 presentation screen (10016, 90 seconds).
    private var watchIllustration: some View {
        Image("OnboardingWatch")
            .resizable()
            .scaledToFit()
            .frame(height: 322)
            .accessibilityLabel("Apple Watch showing interval metrics in Apple’s Workout app.")
    }

    private var creationIllustration: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Create with Apple Intelligence", systemImage: "sparkles")
                .font(.subheadline.weight(.semibold)).foregroundStyle(AppTheme.accent)
            Text("“A run with warmup\nand six 3-minute intervals.”")
                .font(.headline).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.raised, in: RoundedRectangle(cornerRadius: 18))
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(AppTheme.accent)
                Text("Your steps, ready to edit").font(.caption.weight(.medium))
                Spacer()
            }
            HStack(alignment: .top, spacing: 8) {
                creationStep("Warmup", detail: "5 min", icon: "sun.horizon")
                creationStep("Intervals", detail: "6 rounds", icon: "repeat")
                creationStep("Cooldown", detail: "5 min", icon: "wind")
            }.padding(.vertical, 4)
            HStack(spacing: 20) {
                Label("Describe", systemImage: "text.bubble")
                Label("Photo / file", systemImage: "doc.viewfinder")
            }.font(.caption).foregroundStyle(.secondary)
        }.padding(22).background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 26))
    }
    private func creationStep(_ title: String, detail: String, icon: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.title2).foregroundStyle(AppTheme.accent)
                .frame(width: 44, height: 44).background(AppTheme.accent.opacity(0.1), in: Circle())
            Text(title).font(.caption.weight(.semibold))
            Text(detail).font(.caption2).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
    private var sharingIllustration: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Image(systemName: "folder.fill").font(.system(size: 40)).foregroundStyle(AppTheme.accent)
                Spacer()
                Image(systemName: "person.2.fill").font(.title2).foregroundStyle(AppTheme.accent)
            }
            Text("Weekend crew").font(.title2.bold())
            previewRow("Easy run", detail: "30 min", icon: "figure.run", color: Sport.running.color)
            previewRow("Pool intervals", detail: "1,500 yd", icon: "figure.pool.swim", color: Sport.swimming.color)
            Divider()
            HStack(spacing: 22) {
                Label("Share a link", systemImage: "square.and.arrow.up")
                Label("Invite people", systemImage: "person.badge.plus")
            }.font(.caption.weight(.medium)).foregroundStyle(AppTheme.accent)
        }.padding(24).background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 26))
    }
    private func previewRow(_ title: String, detail: String, icon: String, color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.title3).foregroundStyle(color).frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }.accessibilityElement(children: .combine)
    }
}
