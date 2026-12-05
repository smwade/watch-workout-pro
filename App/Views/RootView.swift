import SwiftUI
import UniformTypeIdentifiers
import StoreKit

struct RootView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(ConnectorSync.self) private var connector
    @Environment(AppleWorkoutService.self) private var apple
    @Environment(CollectionSync.self) private var collections
    private enum Tab: Hashable { case workouts, explore, schedule, settings }
    @State private var selectedTab: Tab = .workouts
    @State private var didChooseInitialTab = false
    @State private var reviewInteraction = false
    @State private var reviewSessionStarted = Date()
    @AppStorage("introCompleted", store: ProcessInfo.processInfo.arguments.contains("--uitesting") ? UserDefaults(suiteName: "WatchWorkoutPro-UITests") : .standard) private var introCompleted = false
    @State private var showingIntro = false
    @State private var showingConnector = false
    @State private var importText: String?
    @State private var publicPackID: UUID?
    @State private var sharedWorkoutURL: URL?
    @State private var error: String?
    var body: some View {
        TabView(selection: $selectedTab) {
            LibraryView(onExplore: { selectedTab = .explore },
                        allowsReviewRequest: reviewInteraction && selectedTab == .workouts && !showingIntro && !showingConnector && importText == nil && sharedWorkoutURL == nil && publicPackID == nil && error == nil && collections.error == nil,
                        reviewSessionStarted: reviewSessionStarted)
                .tabItem { Label("Library", systemImage: "square.stack") }.tag(Tab.workouts)
            ExploreView().tabItem { Label("Explore", systemImage: "safari") }.tag(Tab.explore)
            ScheduleView().tabItem { Label("Schedule", systemImage: "calendar") }.tag(Tab.schedule)
            WorkoutSettingsView(showsDoneButton: false)
                .tabItem { Label("Settings", systemImage: "gearshape") }.tag(Tab.settings)
        }
        .tint(AppTheme.accent)
        .onAppear {
            ReviewPromptPolicy.recordFirstUse(defaults: WorkoutPreviewPreferences.defaults)
            guard !didChooseInitialTab else { return }
            selectedTab = store.state.workouts.isEmpty && store.collections.isEmpty && (store.state.programs ?? []).isEmpty ? .explore : .workouts
            didChooseInitialTab = true
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("--reset-intro") { introCompleted = false }
            showingIntro = !introCompleted && (!arguments.contains("--uitesting") || arguments.contains("--show-intro"))
        }
        .onChange(of: selectedTab) { previous, next in
            if previous != next && next == .workouts { reviewInteraction = true }
        }
        .onChange(of: store.lifetimeUsage.workoutsCreated) { previous, next in
            if next > previous { reviewInteraction = true }
        }
        .fullScreenCover(isPresented: $showingIntro) {
            OnboardingView { introCompleted = true; showingIntro = false }
        }
        .alert("Collections", isPresented: Binding(get: { collections.error != nil }, set: { if !$0 { collections.error = nil } })) {
            Button("OK") { collections.error = nil }
        } message: { Text(collections.error ?? "") }
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
            if let url = activity.webpageURL { openSharedWorkout(url) }
        }
        .onOpenURL { url in
            showingIntro = false
            if WorkoutSharing.acceptsScheme(url.scheme), url.host == "catalog", let id = UUID(uuidString: url.lastPathComponent) { publicPackID = id; return }
            if url.scheme == "https" || (WorkoutSharing.acceptsScheme(url.scheme) && url.host == "share") {
                openSharedWorkout(url); return
            }
            if WorkoutSharing.acceptsScheme(url.scheme), url.host == "sync" {
                selectedTab = .schedule
                Task { await connector.sync(store, apple: apple) }; return
            }
            let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= WorkoutFile.maximumBytes else { throw AppError.message("Import files must be under 4 MB.") }
                let text = try String(contentsOf: url, encoding: .utf8)
                if let setup = try? JSONDecoder().decode(ConnectorSetup.self, from: Data(text.utf8)), !connector.connected {
                    connector.setupDraft = setup; selectedTab = .settings; showingConnector = true
                } else { importText = text }
            } catch { self.error = error.localizedDescription }
        }
        .sheet(isPresented: Binding(get: { sharedWorkoutURL != nil }, set: { if !$0 { sharedWorkoutURL = nil } })) {
            if let sharedWorkoutURL { SharedWorkoutView(url: sharedWorkoutURL).id(sharedWorkoutURL) }
        }
        .sheet(isPresented: Binding(get: { publicPackID != nil }, set: { if !$0 { publicPackID = nil } })) {
            if let id = publicPackID { PublicPackView(id: id) }
        }
        .sheet(isPresented: $showingConnector) { ConnectorView() }
        .sheet(isPresented: Binding(get: { importText != nil }, set: { if !$0 { importText = nil } })) {
            ImportView(initialText: importText ?? "", showsInstructions: false, onSaved: { selectedTab = .workouts })
        }
        .alert("Couldn’t open workout", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") { error = nil } } message: { Text(error ?? "") }
    }
    private func openSharedWorkout(_ url: URL) {
        showingIntro = false
        if url.scheme == "https", url.host == WorkoutSharing.host,
           url.pathComponents.count == 3, url.pathComponents[1] == "c", let id = UUID(uuidString: url.lastPathComponent) {
            publicPackID = id
            return
        }
        do {
            _ = try WorkoutSharing.token(from: url)
            selectedTab = .workouts
            sharedWorkoutURL = url
        } catch { self.error = error.localizedDescription }
    }
}

struct LibraryView: View {
    @Environment(LibraryStore.self) private var store
    var onExplore: () -> Void = {}
    var allowsReviewRequest = false
    var reviewSessionStarted = Date()
    @Environment(\.requestReview) private var requestReview
    @Environment(\.scenePhase) private var scenePhase
    @State private var reviewAttempted = false
    private var reviewEligible: Bool {
        guard allowsReviewRequest, !reviewAttempted, !creating, query.isEmpty, error == nil,
              store.loadError == nil, scenePhase == .active,
              !ProcessInfo.processInfo.arguments.contains("--uitesting") else { return false }
        return ReviewPromptPolicy.eligible(
            history: ReviewPromptPolicy.history(defaults: WorkoutPreviewPreferences.defaults, now: .now),
            workoutsCreated: store.lifetimeUsage.workoutsCreated, schedule: store.state.schedule,
            version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "", now: .now)
    }
    @State private var category: LibraryCategory = .workouts
    @State private var query = ""
    @State private var filter: Sport?
    @State private var creating = false
    @State private var error: String?
    var workouts: [WorkoutSpec] {
        store.state.workouts.filter { workout in
            (filter == nil || workout.sport == filter) && (query.isEmpty || workout.name.localizedCaseInsensitiveContains(query) || workout.sport.title.localizedCaseInsensitiveContains(query))
        }.sorted { $0.favorite != $1.favorite ? $0.favorite : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                LibraryCategoryPicker(selection: $category)
                    .padding(.horizontal, 20).padding(.vertical, 10)
                if category == .collections {
                    CollectionsView(embedded: true)
                } else if category == .programs {
                    ProgramsView(embedded: true)
                } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let message = store.loadError { Text(message).foregroundStyle(.red) }
                    if store.state.workouts.isEmpty {
                        ContentUnavailableView {
                            Label("Your workouts, ready to go", systemImage: "square.stack")
                        } description: {
                            Text("Create a session you love, or save an example to make it yours.")
                        } actions: {
                            Button("Create workout") { creating = true }.buttonStyle(WorkoutActionButtonStyle(prominent: true)).foregroundStyle(AppTheme.onAccent).accessibilityIdentifier("createWorkout")
                            Button("Explore examples", action: onExplore).buttonStyle(WorkoutActionButtonStyle())
                        }.padding(.top, 44)
                    } else {
                        ActivityFilters(selection: $filter)
                        if workouts.isEmpty { ContentUnavailableView.search(text: query) }
                        ForEach(workouts) { workout in
                            NavigationLink { WorkoutDetailView(workoutID: workout.id) } label: { SavedWorkoutCard(workout: workout) }.buttonStyle(.plain)
                                .contextMenu {
                                    Button("Duplicate", systemImage: "plus.square.on.square") { perform { try store.save(workout.duplicate()) } }
                                    Button("Delete", systemImage: "trash", role: .destructive) { perform { try store.delete(workout) } }
                                }
                        }
                    }
                }.padding(20).frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
            }
            .background(AppTheme.background)
            .navigationTitle("Library")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Find a workout")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { creating = true } label: {
                        Label("Create workout", systemImage: "plus")
                    }.accessibilityLabel("Create workout")
                        .accessibilityIdentifier(store.state.workouts.isEmpty ? "createWorkoutToolbar" : "createWorkout")
                }
            }
            .sheet(isPresented: $creating) { CreateWorkoutView() }
                }
            }
            .task(id: reviewEligible) {
                guard reviewEligible else { return }
                let delay = max(2, 30 - Date().timeIntervalSince(reviewSessionStarted))
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                guard reviewEligible, !Self.hasPresentedScreen else { return }
                reviewAttempted = true
                ReviewPromptPolicy.recordRequest(defaults: WorkoutPreviewPreferences.defaults,
                    version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                requestReview()
            }
            .background(AppTheme.background).navigationTitle("Library")
            .alert("Couldn’t save", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") { error = nil } } message: { Text(error ?? "") }
        }
    }
    private static var hasPresentedScreen: Bool {
        func presented(_ controller: UIViewController) -> Bool {
            controller.presentedViewController != nil || controller.children.contains(where: presented)
        }
        return UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).filter(\.isKeyWindow).compactMap(\.rootViewController).contains(where: presented)
    }
    private func perform(_ action: () throws -> Void) { do { try action() } catch { self.error = error.localizedDescription } }
}

enum LibraryCategory: String, CaseIterable {
    case workouts = "Workouts", collections = "Collections", programs = "Programs"
}
struct LibraryCategoryPicker: View {
    @Binding var selection: LibraryCategory
    var body: some View {
        Picker("Library content", selection: $selection) {
            ForEach(LibraryCategory.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented).accessibilityIdentifier("libraryCategory")
    }
}

struct CatalogPackCard: View {
    let pack: CatalogPack
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(pack.kind == .program ? "Program" : "Collection",
                      systemImage: pack.kind == .program ? "calendar.badge.clock" : "square.stack.3d.up")
                    .font(.subheadline.weight(.medium)).foregroundStyle(AppTheme.accent)
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            Text(pack.name).font(.title2.weight(.semibold)).foregroundStyle(.primary)
            if !pack.summary.isEmpty { Text(pack.summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(3) }
            HStack {
                Text(pack.kind == .program
                     ? "\(Set(pack.slots.map(\.week)).count) \(Set(pack.slots.map(\.week)).count == 1 ? "week" : "weeks") · \(pack.slots.count) sessions"
                     : "\(pack.slots.count) workouts")
                Spacer()
                if pack.kind == .program && pack.slots.allSatisfy({ $0.weekday == nil }) {
                    Text("Flexible days")
                }
            }.font(.caption.weight(.medium)).foregroundStyle(.secondary)
            if !pack.author.isEmpty { Text("By \(pack.author)").font(.caption).foregroundStyle(.secondary) }
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 20))
    }
}

struct ExploreView: View {
    private enum Content: String, CaseIterable { case workouts = "Workouts", collections = "Collections", programs = "Programs" }
    @State private var content: Content = .workouts
    @State private var query = ""
    @State private var filter: Sport?
    private var catalog: WorkoutCatalog { PublishedCatalog.shared.catalog }
    private var examples: [WorkoutSpec] {
        catalog.workouts.filter { workout in
            WorkoutCapabilities.availableSports.contains(workout.sport) && (filter == nil || workout.sport == filter) && (query.isEmpty || workout.name.localizedCaseInsensitiveContains(query) || workout.sport.title.localizedCaseInsensitiveContains(query))
        }
    }
    private func packs(_ kind: CatalogPack.Kind) -> [CatalogPack] {
        catalog.packs.filter { pack in
            pack.kind == kind &&
            (query.isEmpty || pack.name.localizedCaseInsensitiveContains(query) || pack.author.localizedCaseInsensitiveContains(query) || pack.summary.localizedCaseInsensitiveContains(query)) &&
            (filter == nil || pack.slots.contains { slot in catalog.workouts.contains { $0.id == slot.workoutID && $0.sport == filter } })
        }
    }
    private func heading(_ text: String) -> some View {
        Text(text).font(.title2.weight(.bold)).padding(.top, 8)
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    Picker("Explore content", selection: $content) {
                        ForEach(Content.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented).accessibilityIdentifier("exploreCategory")
                    ActivityFilters(selection: $filter)
                    if content == .programs {
                        if !packs(.program).isEmpty {
                            heading("Programs")
                            ForEach(packs(.program)) { pack in
                                NavigationLink { PackDetail(packet: catalog.packet(for: pack), publicLink: true) }
                                label: { CatalogPackCard(pack: pack) }.buttonStyle(.plain)
                            }
                        } else if content == .programs { ContentUnavailableView.search(text: query) }
                    }
                    if content == .collections {
                        if !packs(.collection).isEmpty {
                            heading("Collections")
                            ForEach(packs(.collection)) { pack in
                                NavigationLink { PackDetail(packet: catalog.packet(for: pack), publicLink: true) }
                                label: { CatalogPackCard(pack: pack) }.buttonStyle(.plain)
                            }
                        } else if content == .collections { ContentUnavailableView.search(text: query) }
                    }
                    if content == .workouts {
                        heading("Workouts")
                        ForEach(examples) { workout in
                            NavigationLink { WorkoutDetailView(workoutID: workout.id, example: workout) }
                            label: { ExampleWorkoutCard(workout: workout) }.buttonStyle(.plain)
                        }
                        if examples.isEmpty { ContentUnavailableView.search(text: query) }
                    }
                }.padding(20).frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
            }
            .background(AppTheme.background)
            .navigationTitle("Explore")
            .task { await PublishedCatalog.shared.refresh() }
            .searchable(text: $query, prompt: "Workouts, collections, programs")
        }
    }
}

private struct ActivityFilters: View {
    @Binding var selection: Sport?
    private let common: [Sport] = [.running, .cycling, .walking, .swimming, .strength, .hiit]
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterButton(nil)
                ForEach(common.filter { WorkoutCapabilities.availableSports.contains($0) }) { filterButton($0) }
                Menu {
                    ForEach(WorkoutCapabilities.availableSports.filter { !common.contains($0) }) { activity in
                        Button(activity.title, systemImage: activity.icon) { selection = activity }
                            .accessibilityIdentifier("activityFilter-\(activity.rawValue)")
                    }
                } label: {
                    Text(selection.map { !common.contains($0) ? $0.shortTitle : "More" } ?? "More")
                        .font(.subheadline.weight(.medium)).padding(.horizontal, 14).padding(.vertical, 11)
                        .foregroundStyle(selection.map { !common.contains($0) } == true ? AppTheme.onAccent : Color.primary)
                        .background(selection.map { !common.contains($0) } == true ? AppTheme.accent : AppTheme.raised, in: RoundedRectangle(cornerRadius: 12))
                }.accessibilityIdentifier("activityFilter-more")
                    .accessibilityAddTraits(selection.map { !common.contains($0) } == true ? .isSelected : [])
            }
        }.accessibilityIdentifier("activityFilters")
    }
    private func filterButton(_ sport: Sport?) -> some View {
        Button { selection = sport } label: {
            HStack(spacing: 6) {
                Text(sport == .cycling ? "Cycle" : sport?.shortTitle ?? "All")
            }.font(.subheadline.weight(.medium)).padding(.horizontal, 14).padding(.vertical, 11)
                .foregroundStyle(selection == sport ? AppTheme.onAccent : Color.primary)
                .background(selection == sport ? AppTheme.accent : AppTheme.raised, in: RoundedRectangle(cornerRadius: 12))
        }.buttonStyle(.plain).accessibilityAddTraits(selection == sport ? .isSelected : [])
            .accessibilityIdentifier("activityFilter-\(sport?.rawValue ?? "all")")
    }
}
struct WorkoutDetailView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(AppleWorkoutService.self) private var service
    let workoutID: UUID
    var example: WorkoutSpec? = nil
    var received = false
    var collectionWorkout = false
    @State private var sharing = false
    @State private var addingToCollection = false
    @State private var editing: WorkoutSpec?
    @State private var scheduling = false
    @State private var result: String?
    @State private var savedExampleID: UUID?
    @State private var editedCopyID: UUID?
    @Environment(\.dynamicTypeSize) private var typeSize
    private var isExample: Bool { example != nil && editedCopyID == nil }
    var workout: WorkoutSpec? {
        if let editedCopyID { return store.state.workouts.first { $0.id == editedCopyID } }
        return example ?? store.state.workouts.first { $0.id == workoutID }
    }
    var body: some View {
        Group {
            if let workout {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        VStack(alignment: .leading, spacing: 18) {
                            HStack {
                                Label(workout.kind == .swimBikeRun ? "Multisport" : workout.sport.title, systemImage: workout.sport.icon).font(.subheadline.weight(.semibold)).foregroundStyle(workout.sport.color)
                                Spacer()
                                if isExample { Text(collectionWorkout ? "Collection workout" : (received ? "Shared workout" : "Example workout")).font(.caption.weight(.medium)).foregroundStyle(.secondary) }
                            }
                            Text(workout.name).font(.largeTitle.weight(.bold)).fixedSize(horizontal: false, vertical: true)
                            HStack(alignment: .firstTextBaseline, spacing: 5) {
                                Text(workout.mainMetric).font(.system(size: 40, weight: .semibold))
                                Text(workout.metricUnit).font(.title3).foregroundStyle(.secondary)
                                Spacer()
                                if workout.sport == .swimming { Text("\(workout.poolLength.formatted()) \(workout.unit.symbol) pool").font(.subheadline).foregroundStyle(.secondary) }
                            }.accessibilityElement(children: .combine)
                            if workout.kind != .custom || !workout.blocks.isEmpty || workout.warmup != nil || workout.cooldown != nil {
                                WorkoutProfile(workout: workout)
                            }
                            if isExample {
                                Button {
                                    do { var copy = workout; if !received || collectionWorkout { copy.id = UUID() }; try store.save(copy); savedExampleID = copy.id } catch { result = error.localizedDescription }
                                } label: { Label(savedExampleID == nil ? "Save to my workouts" : "Saved to your workouts", systemImage: savedExampleID == nil ? "plus" : "checkmark").frame(maxWidth: .infinity).padding(.vertical, 9) }
                                    .buttonStyle(WorkoutActionButtonStyle(prominent: true)).tint(AppTheme.accent).foregroundStyle(AppTheme.onAccent).accessibilityIdentifier("saveExample").disabled(savedExampleID != nil)
                            }
                            let actionLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
                            actionLayout {
                                Button { Task { await useToday(workout) } } label: {
                                    Label("Send to Watch", systemImage: "applewatch")
                                        .font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 48)
                                        .padding(.horizontal, 12).foregroundStyle(AppTheme.onAccent)
                                        .background(AppTheme.accent, in: RoundedRectangle(cornerRadius: 14))
                                }.disabled(service.busy)
                                Button { scheduling = true } label: {
                                    Label("Schedule", systemImage: "calendar.badge.plus")
                                        .font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 48)
                                        .padding(.horizontal, 12).foregroundStyle(.primary)
                                        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 14))
                                }.accessibilityLabel("Choose a date")
                            }.buttonStyle(.plain)

                        }
                        if workout.sport.isStrength {
                            Label("Exercise names can include rep or weight cues. Open steps advance manually on your watch; this doesn’t count reps or log lifted weight.", systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary)
                        }
                        if !workout.notes.isEmpty {
                            DisclosureGroup("About this workout") { Text(workout.notes).font(.subheadline).foregroundStyle(.secondary).lineSpacing(4).padding(.top, 8) }.font(.subheadline.weight(.medium)).tint(AppTheme.accent)
                        }
                        VStack(alignment: .leading, spacing: 20) {
                            if workout.kind != .custom {
                                Text(workout.kind.title).font(.headline)
                                Text(workout.kindSummary).font(.body)
                            }
                            if let warmup = workout.warmup { setSection("Warmup", steps: [warmup], unit: workout.unit, color: workout.sport.color) }
                            ForEach(Array(workout.blocks.enumerated()), id: \.element.id) { index, block in
                                setSection(block.repeats > 1 ? "Set \(index + 1) · \(block.repeats) repeats" : "Set \(index + 1)", steps: block.steps, unit: workout.unit, color: workout.sport.color)
                            }
                            if let cooldown = workout.cooldown { setSection("Cooldown", steps: [cooldown], unit: workout.unit, color: workout.sport.color) }
                        }
                        VStack(alignment: .leading, spacing: 10) {
                            Text(isExample ? "Share this session" : "Manage workout")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                            VStack(spacing: 0) {
                                if !isExample {
                                    Button {
                                        do { var copy = workout; copy.favorite.toggle(); try store.save(copy) } catch { result = error.localizedDescription }
                                    } label: {
                                        WorkoutActionRow(title: workout.favorite ? "Remove from favorites" : "Add to favorites", icon: workout.favorite ? "star.fill" : "star", color: workout.favorite ? .orange : workout.sport.color)
                                    }.accessibilityIdentifier("favoriteWorkout")
                                    Divider().padding(.leading, 52)
                                    Button {
                                        do { try store.save(workout.duplicate()); result = "Copy saved to your workouts." } catch { result = error.localizedDescription }
                                    } label: { WorkoutActionRow(title: "Duplicate workout", icon: "square.on.square", color: workout.sport.color) }
                                        .accessibilityIdentifier("duplicateWorkout")
                                    Divider().padding(.leading, 52)
                                }
                                Button { addingToCollection = true } label: {
                                    WorkoutActionRow(title: "Add to collection", icon: "folder.badge.plus", color: workout.sport.color)
                                }.accessibilityIdentifier("addToCollection")
                                Divider().padding(.leading, 52)
                                Button { sharing = true } label: {
                                    WorkoutActionRow(title: "Share workout", icon: "square.and.arrow.up", color: workout.sport.color)
                                }.accessibilityIdentifier("shareWorkout")
                            }.buttonStyle(.plain)
                                .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 18))
                        }

                    }.padding(24).frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
                }.background(AppTheme.background)
                .toolbar { Button(isExample ? "Customize" : "Edit") {
                    if isExample {
                        if let savedExampleID, let saved = store.state.workouts.first(where: { $0.id == savedExampleID }) { editing = saved }
                        else { var copy = workout; if !received || collectionWorkout { copy.id = UUID() }; editing = copy }
                    } else { editing = workout }
                } }
                .sheet(isPresented: $scheduling) { ScheduleSheet(workout: workout) }
                .sheet(isPresented: $sharing) { WorkoutSharingView(workout: workout) }
                .sheet(isPresented: $addingToCollection) { AddToCollectionSheet(workout: workout) }
            } else { ContentUnavailableView("Workout removed", systemImage: "square.stack") }
        }
        .navigationTitle("Workout").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { WorkoutEditor(workout: $0, onSave: { saved in
            if example != nil { savedExampleID = saved.id; editedCopyID = saved.id }
        }) }
        .alert("Workout", isPresented: Binding(get: { result != nil }, set: { if !$0 { result = nil } })) { Button("OK") { result = nil } } message: { Text(result ?? "") }
    }
    private func setSection(_ title: String, steps: [WorkoutStepSpec], unit: DistanceUnit, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            VStack(spacing: 0) {
                ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                    if index > 0 { Divider().padding(.leading, 16) }
                    StepRow(step: step, unit: unit).padding(16)
                }
            }.background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 18))
                .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 2).fill(color.opacity(0.5)).frame(width: 3).padding(.vertical, 16) }
        }
    }
    private func useToday(_ workout: WorkoutSpec) async {
        do {
            let entries = try store.schedule(workout, on: Date())
            await service.sync(store, requestPermission: true)
            result = service.message ?? store.state.schedule.first(where: { $0.id == entries.first?.id })?.status ?? "Saved for today."
        } catch { result = error.localizedDescription }
    }
}
private struct WorkoutActionRow: View {
    let title: String
    let icon: String
    let color: Color
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.body).foregroundStyle(color).frame(width: 22)
            Text(title).font(.body).foregroundStyle(.primary).frame(maxWidth: .infinity, alignment: .leading)
        }.padding(.horizontal, 16).padding(.vertical, 17).frame(minHeight: 54).contentShape(Rectangle())
    }
}

struct StepRow: View {
    let step: WorkoutStepSpec
    let unit: DistanceUnit
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        layout {
            VStack(alignment: .leading, spacing: 4) {
                Text(step.name).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
                if let target = step.targetSummary { Text(target).font(.caption).foregroundStyle(.secondary) }
                if step.goal == .open { Text("Advance manually on your watch").font(.caption).foregroundStyle(.secondary) }
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 4) }
            Text(step.label(unit: unit)).font(.body.weight(.semibold)).foregroundStyle(step.role == .recovery ? .secondary : .primary).multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing).layoutPriority(1)
        }.padding(.vertical, 4)
    }
}
struct WorkoutJSONDocument: Transferable {
    let text: String
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { Data($0.text.utf8) }.suggestedFileName("workout.json")
    }
}

struct WorkoutSettingsView: View {
    @Environment(\.openURL) private var openURL
    @AppStorage(WorkoutPreviewStyle.preferenceKey, store: WorkoutPreviewPreferences.defaults)
    private var previewStyle = WorkoutPreviewStyle.effortBlocks.rawValue
    var showsDoneButton = true
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var showingIntro = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Preferences") {
                    NavigationLink { AppIconSettingsView() } label: {
                        Label("App icon", systemImage: "app")
                    }.accessibilityIdentifier("openAppIcon")
                    NavigationLink { ColorThemeSettingsView() } label: {
                        HStack {
                            Label("Color theme", systemImage: "paintpalette")
                            Spacer()
                            Text(AppearancePreferences.shared.theme.title).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }.accessibilityIdentifier("openColorTheme")
                    NavigationLink { WorkoutPreviewSettingsView() } label: {
                        HStack {
                            Label("Workout previews", systemImage: "chart.bar.xaxis")
                            Spacer()
                            Text((WorkoutPreviewStyle(rawValue: previewStyle) ?? .effortBlocks).title)
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }.accessibilityIdentifier("openWorkoutPreviews")
                    NavigationLink { WorkoutDefaultsView() } label: {
                        Label("Workout defaults", systemImage: "slider.horizontal.3")
                    }.accessibilityIdentifier("openWorkoutDefaults")
                }
                Section("Help") {
                    Button("Leave a review", systemImage: "star.bubble") {
                        openURL(ReviewPromptPolicy.reviewURL) { accepted in
                            if accepted { ReviewPromptPolicy.recordReviewPageOpened(defaults: WorkoutPreviewPreferences.defaults) }
                        }
                    }.accessibilityIdentifier("leaveReview")
                    Button("Getting started") { showingIntro = true }.accessibilityIdentifier("replayIntro")
                    Link("Support", destination: URL(string: "https://pulshealth.com/watchworkoutpro/support/")!)
                    Link("Privacy policy", destination: URL(string: "https://pulshealth.com/watchworkoutpro/privacy/")!)
                    Link("Terms of use", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .tint(AppTheme.accent)
            .fullScreenCover(isPresented: $showingIntro) { OnboardingView { showingIntro = false } }
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if showsDoneButton { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            }
            .alert("Couldn’t save settings", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: { Text(error ?? "") }
        }
    }

}
