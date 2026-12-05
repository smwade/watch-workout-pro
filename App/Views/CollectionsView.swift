import SwiftUI

struct CollectionsView: View {
  var embedded = false
    @Environment(LibraryStore.self) private var store
    @Environment(CollectionSync.self) private var sync
    @State private var creating = false
    @State private var importing = false
    @State private var name = ""
    @State private var query = ""
    @State private var error: String?
    private var collections: [WorkoutCollection] {
        store.collections.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
    }
    var body: some View {
        List {
            if store.collections.isEmpty {
                ContentUnavailableView {
                    Label("Workouts worth keeping together", systemImage: "folder")
                } description: {
                    Text("Create a collection for your favorite sessions. Invite people to build it together.")
                } actions: {
                    Button("Create collection") { name = ""; creating = true }.buttonStyle(WorkoutActionButtonStyle(prominent: true))
                        .accessibilityIdentifier("createCollectionEmpty")
                }.listRowBackground(Color.clear)
            } else {
                ForEach(collections) { collection in
                    NavigationLink {
                        CollectionDetailView(collectionID: collection.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Label(collection.name, systemImage: collection.cloud?.isShared == true ? "person.2" : "folder")
                                .font(.headline)
                            Text("\(collection.workouts.count) workouts · \(collection.subtitle)")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }.padding(.vertical, 6)
                    }.accessibilityIdentifier("collection-\(collection.id)")
                }
                if collections.isEmpty { ContentUnavailableView.search(text: query) }
            }
            Section {
                Button("Import a file", systemImage: "square.and.arrow.down") { importing = true }
                    .accessibilityIdentifier("importCollectionFile")
                Button {
                    Task { do { try await sync.refresh(store) } catch { self.error = CollectionSync.errorMessage(for: error) } }
                } label: { Label("Refresh iCloud collections", systemImage: "arrow.clockwise") }
                    .disabled(sync.busy)
            } footer: {
                Text("Invited members can add and remove shared workouts. Your saved workouts and schedule stay personal.")
            }
        }
        .scrollContentBackground(.hidden).background(AppTheme.background)
        .navigationTitle(embedded ? "Library" : "Collections")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Find a collection")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Create collection", systemImage: "folder.badge.plus") { name = ""; creating = true }
                    .accessibilityIdentifier("createCollection")
            }
        }
        .sheet(isPresented: $importing) { ImportView(showsInstructions: false) }
        .alert("Create collection", isPresented: $creating) {
            TextField("Collection name", text: $name).accessibilityIdentifier("collectionName")
            Button("Create") { do { _ = try store.createCollection(name: name) } catch { self.error = CollectionSync.errorMessage(for: error) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Start with a name. You can invite people whenever you’re ready.") }
        .alert("Collections", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
        .task {
            if store.collections.contains(where: { $0.cloud != nil }) {
                do { try await sync.refresh(store) } catch { self.error = CollectionSync.errorMessage(for: error) }
            }
        }
    }
}

struct CollectionDetailView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(CollectionSync.self) private var sync
    @Environment(\.dismiss) private var dismiss
    let collectionID: UUID
    @State private var adding = false
    @State private var renaming = false
    @State private var deleting = false
    @State private var name = ""
    @State private var share: CollectionShare?
    @State private var error: String?
    @State private var removingWorkout: WorkoutSpec?
    var body: some View {
        Group {
            if let collection = store.collection(collectionID) {
                List {
                    Section {
                        Label(collection.subtitle, systemImage: collection.cloud?.isShared == true ? "person.2" : "folder")
                            .foregroundStyle(.secondary)
                        if !collection.workouts.isEmpty {
                            ShareLink(item: WorkoutCatalog.collection(collection), preview: SharePreview(collection.name)) {
                                Label("Share a collection file", systemImage: "square.and.arrow.up")
                            }
                        }
                        if collection.isOwner || collection.cloud?.isShared == true {
                            Button { invite() } label: {
                                Label(collection.cloud?.isShared == true ? "Manage sharing" : "Invite people", systemImage: "person.badge.plus")
                            }.disabled(sync.busy).accessibilityIdentifier("inviteCollection")
                        }
                    }
                    Section("Workouts") {
                        if collection.workouts.isEmpty {
                            Text("Add sessions from your workouts to start this collection.").foregroundStyle(.secondary)
                        }
                        ForEach(collection.workouts) { workout in
                            NavigationLink {
                                WorkoutDetailView(workoutID: workout.id, example: workout, received: true, collectionWorkout: true)
                            } label: { SavedWorkoutCard(workout: workout, showsChevron: false) }
                                .listRowBackground(AppTheme.surface)
                                .swipeActions {
                                    if collection.canContribute {
                                        Button("Remove", role: .destructive) { removingWorkout = workout }
                                    }
                                }
                        }
                        if collection.canContribute {
                            Button { adding = true } label: { Label("Add workouts", systemImage: "plus") }
                                .disabled(sync.busy).accessibilityIdentifier("addCollectionWorkouts")
                        }
                    }
                    Section {
                        if collection.isOwner {
                            Button("Rename collection") { name = collection.name; renaming = true }.disabled(sync.busy)
                        }
                        Button(collection.isOwner ? "Delete collection" : "Leave collection", role: .destructive) { deleting = true }
                            .disabled(sync.busy)
                    } footer: {
                        Text("Removing a workout here won’t remove anyone’s personal copy or scheduled session.")
                    }
                }
                .navigationTitle(collection.name)
                .scrollContentBackground(.hidden).background(AppTheme.background)
                .refreshable { await refresh() }
                .sheet(isPresented: $adding) { CollectionWorkoutPicker(collectionID: collectionID) }
                .sheet(item: $share, onDismiss: { Task { await refresh() } }) { item in
                    CollectionSharingSheet(item: item, onChange: { Task { await refresh() } }, onError: { error = $0 })
                }
                .alert("Rename collection", isPresented: $renaming) {
                    TextField("Collection name", text: $name)
                    Button("Save") { run { try await sync.rename(collectionID, name: name, store: store) } }
                    Button("Cancel", role: .cancel) {}
                }
                .confirmationDialog(collection.isOwner ? "Delete this collection?" : "Leave this collection?", isPresented: $deleting, titleVisibility: .visible) {
                    Button(collection.isOwner ? "Delete collection" : "Leave collection", role: .destructive) {
                        run { try await sync.remove(collectionID, store: store); dismiss() }
                    }
                } message: {
                    Text(collection.isOwner ? "This removes the collection for all members. Personal copies and scheduled workouts are kept." : "You’ll lose access to this collection. Personal copies and scheduled workouts are kept.")
                }
                .confirmationDialog("Remove this shared workout?", isPresented: Binding(get: { removingWorkout != nil }, set: { if !$0 { removingWorkout = nil } }), titleVisibility: .visible) {
                    if let workout = removingWorkout {
                        Button("Remove workout", role: .destructive) { run { try await sync.removeWorkout(workout, from: collectionID, store: store) }; removingWorkout = nil }
                    }
                } message: { Text("It will be removed from the collection for everyone.") }
            } else { ContentUnavailableView("Collection unavailable", systemImage: "folder") }
        }
        .navigationBarTitleDisplayMode(.inline)
        .overlay { if sync.busy { ProgressView().padding(20).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16)) } }
        .alert("Collection", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }
    private func invite() { run { share = try await sync.sharing(collectionID, store: store) } }
    private func refresh() async {
        guard store.collection(collectionID)?.cloud != nil else { return }
        do { try await sync.refresh(store) } catch { self.error = CollectionSync.errorMessage(for: error) }
    }
    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        Task { do { try await action() } catch { self.error = CollectionSync.errorMessage(for: error) } }
    }
}

struct CollectionWorkoutPicker: View {
    @Environment(LibraryStore.self) private var store
    @Environment(CollectionSync.self) private var sync
    @Environment(\.dismiss) private var dismiss
    let collectionID: UUID
    @State private var selected: Set<UUID> = []
    @State private var query = ""
    @State private var error: String?
    var body: some View {
        NavigationStack {
            List {
                if store.state.workouts.isEmpty {
                    ContentUnavailableView("Save a workout first", systemImage: "square.stack", description: Text("Create a workout or save an example, then add it here."))
                }
                ForEach(store.state.workouts.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }) { workout in
                    Button {
                        if selected.contains(workout.id) { selected.remove(workout.id) } else { selected.insert(workout.id) }
                    } label: {
                        HStack {
                            SavedWorkoutCard(workout: workout, showsChevron: false)
                            Spacer()
                            Image(systemName: selected.contains(workout.id) ? "checkmark.circle.fill" : "circle").foregroundStyle(AppTheme.accent)
                        }
                    }.buttonStyle(.plain).accessibilityAddTraits(selected.contains(workout.id) ? .isSelected : [])
                }
            }
            .navigationTitle("Add workouts").navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Find a workout")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        Task {
                            do {
                                try await sync.add(store.state.workouts.filter { selected.contains($0.id) }, to: collectionID, store: store)
                                dismiss()
                            } catch { self.error = CollectionSync.errorMessage(for: error) }
                        }
                    }.disabled(selected.isEmpty || sync.busy).accessibilityIdentifier("confirmAddCollectionWorkouts")
                }
            }
            .alert("Couldn’t add workouts", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: { Text(error ?? "") }
        }.tint(AppTheme.accent)
    }
}

struct AddToCollectionSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(CollectionSync.self) private var sync
    @Environment(\.dismiss) private var dismiss
    let workout: WorkoutSpec
    @State private var creating = false
    @State private var name = ""
    @State private var error: String?
    var body: some View {
        NavigationStack {
            List {
                ForEach(store.collections.filter(\.canContribute)) { collection in
                    Button { add(to: collection.id) } label: { Label(collection.name, systemImage: "folder") }
                        .disabled(sync.busy)
                }
                Button { creating = true } label: { Label("Create collection", systemImage: "folder.badge.plus") }
                    .disabled(sync.busy)
            }
            .navigationTitle("Add to collection").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .alert("Create collection", isPresented: $creating) {
                TextField("Collection name", text: $name)
                Button("Create") {
                    do { let collection = try store.createCollection(name: name); add(to: collection.id) }
                    catch { self.error = CollectionSync.errorMessage(for: error) }
                }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Couldn’t add workout", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: { Text(error ?? "") }
        }.tint(AppTheme.accent)
    }
    private func add(to id: UUID) {
        Task {
            do { try await sync.add([workout], to: id, store: store); dismiss() }
            catch { self.error = CollectionSync.errorMessage(for: error) }
        }
    }
}
