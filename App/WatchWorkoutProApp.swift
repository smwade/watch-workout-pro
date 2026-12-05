import SwiftUI
import BackgroundTasks

@main struct WatchWorkoutProApp: App {
    @UIApplicationDelegateAdaptor(CollectionAppDelegate.self) private var appDelegate
    @State private var collections = CollectionSync.shared
    @State private var store = LibraryStore.shared
    @State private var service = AppleWorkoutService.shared
    @State private var connector = ConnectorSync.shared
    @Environment(\.scenePhase) private var scenePhase
    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store).environment(service).environment(connector).environment(collections)
                .tint(AppTheme.accent)
                .task(id: scenePhase) {
                    if scenePhase == .active {
                        repeat {
                            await service.sync(store)
                            await connector.sync(store, apple: service)
                            do { try await Task.sleep(for: .seconds(20)) } catch { break }
                        } while !Task.isCancelled
                    } else if scenePhase == .background { scheduleRefresh() }
                }
                .task(id: scenePhase) {
                    guard scenePhase == .active, !ProcessInfo.processInfo.arguments.contains("--uitesting"),
                          store.collections.contains(where: { $0.cloud != nil }) else { return }
                    do { try await collections.refresh(store) } catch {
                        if !Task.isCancelled { collections.error = CollectionSync.errorMessage(for: error) }
                    }
                }
        }
        .backgroundTask(.appRefresh("com.ordinaryrocket.watchworkoutpro.sync")) {
            await AppleWorkoutService.shared.sync(LibraryStore.shared)
            await ConnectorSync.shared.sync(LibraryStore.shared, apple: AppleWorkoutService.shared)
            await scheduleRefresh()
        }
    }
    @MainActor private func scheduleRefresh() {
        guard WorkoutRefreshPolicy.needsRefresh(store.state, connectorConnected: connector.connected) else { return }
        let request = BGAppRefreshTaskRequest(identifier: "com.ordinaryrocket.watchworkoutpro.sync")
        request.earliestBeginDate = Date().addingTimeInterval(15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}

/// Background scheduling is useful even when no external assistant is connected.
enum WorkoutRefreshPolicy {
    static func needsRefresh(_ state: LibraryState, connectorConnected: Bool, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        connectorConnected || !state.removals.isEmpty || state.schedule.contains {
            !$0.complete && $0.date >= calendar.startOfDay(for: now)
        }
    }
}
