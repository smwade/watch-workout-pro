import SwiftUI
import Observation
import UIKit

enum AppColorTheme: String, CaseIterable, Identifiable {
    case standard, ocean, forest, rose
    var id: Self { self }
    var title: String {
        switch self { case .standard: "Default"; case .ocean: "Ocean"; case .forest: "Forest"; case .rose: "Rose" }
    }
    var accent: Color {
        switch self {
        case .standard: AppTheme.adaptive(0x0068E8, 0xB9A2FF)
        case .ocean: AppTheme.adaptive(0x006F92, 0x79D2EA)
        case .forest: AppTheme.adaptive(0x256D45, 0x8CD5A6)
        case .rose: AppTheme.adaptive(0xA33762, 0xF2A5C1)
        }
    }
    var background: Color {
        switch self {
        case .standard: AppTheme.adaptive(0xF3F5F8, 0x14161B)
        case .ocean: AppTheme.adaptive(0xF0F6F8, 0x111A20)
        case .forest: AppTheme.adaptive(0xF2F6F2, 0x141C17)
        case .rose: AppTheme.adaptive(0xF9F2F5, 0x21171D)
        }
    }
    var surface: Color {
        switch self {
        case .standard: AppTheme.adaptive(0xFFFFFF, 0x22252C)
        case .ocean: AppTheme.adaptive(0xFFFFFF, 0x20303A)
        case .forest: AppTheme.adaptive(0xFFFFFF, 0x253229)
        case .rose: AppTheme.adaptive(0xFFFFFF, 0x352730)
        }
    }
    var raised: Color {
        switch self {
        case .standard: AppTheme.adaptive(0xE9EDF3, 0x30343E)
        case .ocean: AppTheme.adaptive(0xE2EEF3, 0x2D414E)
        case .forest: AppTheme.adaptive(0xE5EEE6, 0x34463A)
        case .rose: AppTheme.adaptive(0xF2E5EB, 0x493440)
        }
    }
    var outline: Color {
        switch self {
        case .standard: AppTheme.adaptive(0xE4E8EF, 0x343842)
        case .ocean: AppTheme.adaptive(0xD9E7ED, 0x354A56)
        case .forest: AppTheme.adaptive(0xDCE8DE, 0x3B4D40)
        case .rose: AppTheme.adaptive(0xEDDEE5, 0x513B47)
        }
    }
}

@MainActor @Observable final class AppearancePreferences {
    static let shared = AppearancePreferences(defaults: WorkoutPreviewPreferences.defaults)
    static let key = "appColorTheme"
    private let defaults: UserDefaults
    var theme: AppColorTheme {
        didSet { defaults.set(theme.rawValue, forKey: Self.key) }
    }
    init(defaults: UserDefaults) {
        self.defaults = defaults
        theme = AppColorTheme(rawValue: defaults.string(forKey: Self.key) ?? "") ?? .standard
    }
}

struct ColorThemeSettingsView: View {
    private var preferences: AppearancePreferences { .shared }
    var body: some View {
        List {
            Section {
                ForEach(AppColorTheme.allCases) { theme in
                    Button { preferences.theme = theme } label: {
                        HStack(spacing: 14) {
                            RoundedRectangle(cornerRadius: 12).fill(theme.background)
                                .overlay { Image(systemName: "paintpalette.fill").foregroundStyle(theme.accent) }
                                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(theme.outline) }
                                .frame(width: 48, height: 48).accessibilityHidden(true)
                            Text(theme.title).foregroundStyle(.primary)
                            Spacer()
                            if preferences.theme == theme { Image(systemName: "checkmark").foregroundStyle(AppTheme.accent) }
                        }.padding(.vertical, 4).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("colorTheme-\(theme.rawValue)")
                    .accessibilityValue(preferences.theme == theme ? "Selected" : "")
                    .listRowBackground(AppTheme.surface)
                }
            } footer: {
                Text("Colors apply throughout the app and follow your device’s light or dark appearance. Activity colors keep their meaning. Your Home Screen icon is chosen separately.")
            }
        }
        .scrollContentBackground(.hidden).background(AppTheme.background)
        .navigationTitle("Color theme").navigationBarTitleDisplayMode(.inline)
    }
}

enum AppIconChoice: String, CaseIterable, Identifiable {
    case standard, ocean, forest, rose, aurora, sunset, brushwork, spectrum
    var id: Self { self }
    var title: String { self == .standard ? "Lavender · Default" : rawValue.capitalized }
    var iconName: String? { self == .standard ? nil : "AppIcon-\(rawValue.capitalized)" }
    var previewName: String { "IconPreview-\(rawValue)" }
}

@MainActor protocol AppIconApplication {
    var supportsAlternateIcons: Bool { get }
    var alternateIconName: String? { get }
    func changeIcon(to name: String?) async throws
}

@MainActor struct SystemIconApplication: AppIconApplication {
    var supportsAlternateIcons: Bool { UIApplication.shared.supportsAlternateIcons }
    var alternateIconName: String? { UIApplication.shared.alternateIconName }
    func changeIcon(to name: String?) async throws { try await UIApplication.shared.setAlternateIconName(name) }
}

/// iOS persists icon selection. Read its actual state, including after failed requests.
@MainActor @Observable final class AppIconPreferences {
    private let application: any AppIconApplication
    private(set) var selectedName: String?
    private(set) var changing = false
    var error: String?
    var supported: Bool { application.supportsAlternateIcons }
    init(application: any AppIconApplication = SystemIconApplication()) {
        self.application = application
        selectedName = application.alternateIconName
    }
    func refresh() { selectedName = application.alternateIconName }
    func select(_ choice: AppIconChoice) async {
        guard !changing, selectedName != choice.iconName else { return }
        guard supported else { error = "This device doesn’t support changing the app icon."; return }
        changing = true
        defer { changing = false }
        do {
            try await application.changeIcon(to: choice.iconName)
            // The successful API completion confirms the choice. iOS may update
            // alternateIconName only after its confirmation alert is dismissed.
            selectedName = choice.iconName
        } catch {
            refresh()
            self.error = "Your icon couldn’t be changed. \(error.localizedDescription) Please try again."
        }
    }
}

struct AppIconSettingsView: View {
    @State private var preferences = AppIconPreferences()
    var body: some View {
        List {
            Section {
                ForEach(AppIconChoice.allCases) { choice in
                    Button {
                        Task { await preferences.select(choice) }
                    } label: {
                        HStack(spacing: 16) {
                            Image(choice.previewName).resizable().scaledToFit().frame(width: 60, height: 60)
                                .clipShape(RoundedRectangle(cornerRadius: 14)).accessibilityHidden(true)
                            Text(choice.title).foregroundStyle(.primary)
                            Spacer()
                            if preferences.selectedName == choice.iconName {
                                Image(systemName: "checkmark").foregroundStyle(AppTheme.accent)
                            }
                        }.padding(.vertical, 6).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).disabled(preferences.changing || !preferences.supported)
                    .accessibilityIdentifier("appIcon-\(choice.rawValue)")
                    .accessibilityValue(preferences.selectedName == choice.iconName ? "Selected" : "")
                    .listRowBackground(AppTheme.surface)
                }
            }
            if preferences.changing { ProgressView().accessibilityLabel("Changing icon") }
        }
        .scrollContentBackground(.hidden).background(AppTheme.background)
        .navigationTitle("App icon").navigationBarTitleDisplayMode(.inline)
        .onAppear { preferences.refresh() }
        .alert("Couldn’t change app icon", isPresented: Binding(get: { preferences.error != nil }, set: { if !$0 { preferences.error = nil } })) {
            Button("OK") { preferences.error = nil }
        } message: { Text(preferences.error ?? "") }
    }
}
