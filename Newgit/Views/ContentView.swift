//  ContentView.swift
//  Newgit
//
//  Created by Ariel Araya-Madrigal on 12/6/25.
//

import SwiftUI
import SwiftData

struct ContentView: View {
    private enum SidebarSelection: Hashable {
        case home
        case repo(UUID)
    }

    private struct RepoGroup: Codable, Identifiable, Equatable {
        let id: UUID
        var name: String
        var repoIDs: [UUID]
        var isExpanded: Bool

        init(id: UUID = UUID(), name: String, repoIDs: [UUID] = [], isExpanded: Bool = true) {
            self.id = id
            self.name = name
            self.repoIDs = repoIDs
            self.isExpanded = isExpanded
        }
    }

    private static let repoDragPrefix = "newgit-repo:"

    @Query private var savedRepos: [SavedRepo]
    @AppStorage(LaunchPreferences.lastOpenedRepoPathKey) private var lastOpenedRepoPath: String = ""
    @AppStorage("savedRepoOrder") private var savedRepoOrder: String = ""
    @AppStorage("savedRepoGroups") private var savedRepoGroupsData: Data = Data()
    @AppStorage("isSavedReposExpanded") private var isSavedReposExpanded: Bool = true
    private var savedRepoOrderIDs: [UUID] {
        savedRepoOrder
            .split(separator: ",")
            .compactMap { UUID(uuidString: String($0)) }
    }
    private var repoGroups: [RepoGroup] {
        guard !savedRepoGroupsData.isEmpty,
              let decoded = try? JSONDecoder().decode([RepoGroup].self, from: savedRepoGroupsData) else {
            return []
        }
        return decoded
    }
    private var groupedRepoIDs: Set<UUID> {
        Set(repoGroups.flatMap(\.repoIDs))
    }
    private var sortedRepos: [SavedRepo] {
        let orderLookup = Dictionary(
            savedRepoOrderIDs.enumerated().map { ($1, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        return savedRepos.sorted { r1, r2 in
            let i1 = orderLookup[r1.id]
            let i2 = orderLookup[r2.id]
            if let i1, let i2 {
                return i1 < i2
            }
            if i1 != nil || i2 != nil {
                return i1 != nil
            }
            let e1 = FileManager.default.fileExists(atPath: r1.path)
            let e2 = FileManager.default.fileExists(atPath: r2.path)
            if e1 == e2 {
                return r1.name.localizedCompare(r2.name) == .orderedAscending
            }
            return e1 && !e2
        }
    }
    private var ungroupedRepos: [SavedRepo] {
        let grouped = groupedRepoIDs
        return sortedRepos.filter { !grouped.contains($0.id) }
    }
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openWindow) private var openWindow
    @EnvironmentObject private var commandCenter: AppCommandCenter
    @State var showAddRepo = false
    @State var showAddNewRepo = false
    @State var showCloneRepo = false
    // Track either the Home screen or a selected repository UUID in the sidebar
    @State private var sidebarSelection: SidebarSelection?
    // Group management state
    @State private var showNewGroupAlert: Bool = false
    @State private var newGroupName: String = ""
    @State private var pendingRepoIDForNewGroup: UUID? = nil
    @State private var groupToRename: RepoGroup? = nil
    @State private var showRenameGroupAlert: Bool = false
    @State private var renameGroupName: String = ""
    @State private var isSavedReposDropTargeted: Bool = false
    @State private var targetedGroupHeaderID: UUID? = nil
    // Deletion state
    @State private var repoToDelete: SavedRepo? = nil
    @State private var showDeleteDialog: Bool = false
    @State private var deleteResultMessage: String = ""
    @State private var showDeleteResultAlert: Bool = false
    @State private var debugSelectedName: String = ""

    private enum PendingNavigation {
        case issues(String)
        case release(String)
    }

    @State private var pendingNavigation: PendingNavigation? = nil

    init() {
        _sidebarSelection = State(initialValue: LaunchPreferences.shouldOpenHomeOnLaunch() ? .home : nil)
    }

    private var selectedRepoID: UUID? {
        if case .repo(let id) = sidebarSelection {
            return id
        }
        return nil
    }

    private var selectedRepositoryPath: String? {
        if let id = selectedRepoID, let repo = savedRepos.first(where: { $0.id == id }) {
            return repo.path
        }
        return commandCenter.selectedRepositoryPath
    }

    private var hasSelectedRepository: Bool {
        selectedRepositoryPath?.isEmpty == false
    }

    var body: some View {
        // Build the split view into a local variable to reduce expression complexity for the compiler
        let nav = NavigationSplitView {
            sidebar
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        Menu {
                            Button("Clone Repository") { showCloneRepo = true }
                            Button("Add Existing Repository") { showAddRepo = true }
                            Button("Add New Repository") { showAddNewRepo = true }
                            Divider()
                            Button("Add New Group") {
                                pendingRepoIDForNewGroup = nil
                                newGroupName = ""
                                showNewGroupAlert = true
                            }
                        } label: { Image(systemName: "plus") }
                    }
                }
        } detail: {
            detailView
        }

        // Apply modifiers in small steps using AnyView to avoid type-checking complexity
        var anyView = AnyView(nav)

        anyView = AnyView(anyView.onChange(of: sidebarSelection) { old, new in
            if case .repo(let id) = new, let r = savedRepos.first(where: { $0.id == id }) {
                debugSelectedName = r.name
                lastOpenedRepoPath = r.path
                handlePendingNavigation(for: r.path)
            }
            syncSelectedRepository()
        })

        anyView = AnyView(anyView.sheet(isPresented: $showAddRepo) { AddRepoView() })
        anyView = AnyView(anyView.sheet(isPresented: $showCloneRepo) { CloneRepoView() })
        anyView = AnyView(anyView.sheet(isPresented: $showAddNewRepo) { AddNewRepoView() })

        anyView = AnyView(anyView.confirmationDialog("Delete Repository", isPresented: $showDeleteDialog) {
            Button("Delete saved entry") {
                guard let repo = repoToDelete else { return }
                deleteSavedRepo(repo: repo, removeFiles: false)
            }
            Button("Delete saved entry and remove files", role: .destructive) {
                guard let repo = repoToDelete else { return }
                deleteSavedRepo(repo: repo, removeFiles: true)
            }
            Button("Cancel", role: .cancel) {
                repoToDelete = nil
            }
        } message: {
            if let path = repoToDelete?.path {
                Text("Are you sure you want to delete \(repoToDelete?.name ?? "this repository")?\nPath: \(path)")
            }
        })

        anyView = AnyView(anyView.alert(deleteResultMessage, isPresented: $showDeleteResultAlert) { Button("OK", role: .cancel) {} })

        anyView = AnyView(anyView.alert("New Group", isPresented: $showNewGroupAlert) {
            TextField("Group Name", text: $newGroupName)
            Button("Create") {
                createGroup(named: newGroupName, movingRepoID: pendingRepoIDForNewGroup)
                newGroupName = ""
                pendingRepoIDForNewGroup = nil
            }
            Button("Cancel", role: .cancel) {
                newGroupName = ""
                pendingRepoIDForNewGroup = nil
            }
        } message: {
            Text("Enter a name for the repository group.")
        })

        anyView = AnyView(anyView.alert("Rename Group", isPresented: $showRenameGroupAlert) {
            TextField("Group Name", text: $renameGroupName)
            Button("Rename") {
                if let group = groupToRename {
                    renameGroup(id: group.id, to: renameGroupName)
                }
                groupToRename = nil
                renameGroupName = ""
            }
            Button("Cancel", role: .cancel) {
                groupToRename = nil
                renameGroupName = ""
            }
        } message: {
            Text("Enter a new name for this group.")
        })

        anyView = AnyView(anyView.onAppear {
            print("onAppear: savedRepos count = \(savedRepos.count)")
            for r in savedRepos { print("repo: \(r.name) id: \(r.id)") }
            if sidebarSelection == nil {
                selectInitialRepository(from: savedRepos)
            }
            syncSelectedRepository()
            #if os(macOS)
            NotificationCenter.default.addObserver(forName: .newgitCloneRepo, object: nil, queue: .main) { _ in
                showCloneRepo = true
            }
            NotificationCenter.default.addObserver(forName: .newgitAddNewRepo, object: nil, queue: .main) { _ in
                showAddNewRepo = true
            }
            NotificationCenter.default.addObserver(forName: .newgitAddExistingRepo, object: nil, queue: .main) { _ in
                showAddRepo = true
            }
            #endif
        })

        anyView = AnyView(anyView.onDisappear {
            #if os(macOS)
            NotificationCenter.default.removeObserver(self, name: .newgitCloneRepo, object: nil)
            NotificationCenter.default.removeObserver(self, name: .newgitAddNewRepo, object: nil)
            NotificationCenter.default.removeObserver(self, name: .newgitAddExistingRepo, object: nil)
            #endif
        })

        anyView = AnyView(anyView.onChange(of: savedRepos) { oldRepos, newRepos in
            print("savedRepos changed: new count = \(newRepos.count)")
            for r in newRepos { print("repo: \(r.name) id: \(r.id)") }
            // If selection is nil, select preferred repo. If selected repo was removed, return to Home.
            if sidebarSelection == nil {
                selectInitialRepository(from: newRepos)
            }
            if let sel = selectedRepoID, !newRepos.contains(where: { $0.id == sel }) {
                print("current selection id \(sel) not present in new repos -> returning to Home")
                sidebarSelection = .home
            }
            syncSelectedRepository()
        })

        anyView = AnyView(anyView.onReceive(NotificationCenter.default.publisher(for: .newgitShowHome)) { _ in
            sidebarSelection = .home
            syncSelectedRepository()
        })
        anyView = AnyView(anyView.onReceive(NotificationCenter.default.publisher(for: .newgitOpenRepository)) { notification in
            guard let path = notification.object as? String else { return }
            openRepository(at: path)
        })
        anyView = AnyView(anyView.onReceive(NotificationCenter.default.publisher(for: .newgitOpenIssues)) { notification in
            guard let path = notification.object as? String else { return }
            openRepository(at: path)
            pendingNavigation = .issues(path)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                NotificationCenter.default.post(name: .newgitOpenIssuesInSelectedRepo, object: path)
            }
        })
        anyView = AnyView(anyView.onReceive(NotificationCenter.default.publisher(for: .newgitOpenRelease)) { notification in
            guard let path = notification.object as? String else { return }
            openRepository(at: path)
            pendingNavigation = .release(path)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                NotificationCenter.default.post(name: .newgitOpenReleaseInSelectedRepo, object: path)
            }
        })
        anyView = AnyView(anyView.onReceive(NotificationCenter.default.publisher(for: .newgitCreateIssue)) { notification in
            guard let path = notification.object as? String else { return }
            openRepository(at: path)
            pendingNavigation = .issues(path)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                NotificationCenter.default.post(name: .newgitOpenIssuesInSelectedRepo, object: path)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    NotificationCenter.default.post(name: .newgitCreateIssueInSelectedRepo, object: path)
                }
            }
        })

        // Provide a top-level Touch Bar on macOS so items appear in the responder chain
#if os(macOS)
        anyView = AnyView(anyView.touchBar(content: {
            contentTouchBar
        }))
#endif

        return anyView
    }

    // MARK: - Small subviews to help type-checking
    @ViewBuilder
    private var sidebar: some View {
        // Sidebar with liquid glass look
        VStack(spacing: 0) {
            HStack {
                Text("Repositories")
                    .font(.largeTitle)
                    .padding([.leading, .bottom, .trailing])
                    .bold()
                Spacer()
            }
            List(selection: $sidebarSelection) {
                Text("Home")
                    .font(.title2)
                    .tag(SidebarSelection.home)
                    .accessibilityIdentifier("sidebar-home-button")

                Section(isExpanded: $isSavedReposExpanded) {
                    if ungroupedRepos.isEmpty {
                        Text(repoGroups.isEmpty ? "No repositories" : "Drop repositories here")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .dropDestination(for: String.self) { items, _ in
                                dropRepos(items, intoGroup: nil, at: nil)
                            }
                    } else {
                        ForEach(ungroupedRepos, id: \.id) { repo in
                            repoRow(for: repo, in: nil)
                        }
                        .dropDestination(for: String.self) { items, offset in
                            dropRepos(items, intoGroup: nil, at: offset)
                        }
                    }
                } header: {
                    HStack {
                        Text("Saved Repositories")
                        Spacer()
                        // feature flag since I couldn't figure out for the life of me how to add space to a button... i am ashamed
                        /*
                        Button {
                            pendingRepoIDForNewGroup = nil
                            newGroupName = ""
                            showNewGroupAlert = true
                        } label: {
                            Image(systemName: "folder.badge.plus")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("New Group")
                        .accessibilityIdentifier("sidebar-new-group-button")
                         */
                    }
                    .padding()
                    .background(
                        isSavedReposDropTargeted ? Color.accentColor.opacity(0.15) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 6)
                    )
                    .dropDestination(for: String.self) { items, _ in
                        dropRepos(items, intoGroup: nil, at: nil)
                    } isTargeted: { targeted in
                        isSavedReposDropTargeted = targeted
                    }
                }

                ForEach(Array(repoGroups.enumerated()), id: \.element.id) { index, group in
                    Section(isExpanded: groupExpandedBinding(for: group.id)) {
                        let groupRepos = repos(in: group)
                        if groupRepos.isEmpty {
                            Text("Drop repositories here")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .dropDestination(for: String.self) { items, _ in
                                    dropRepos(items, intoGroup: group.id, at: nil)
                                }
                        } else {
                            ForEach(groupRepos, id: \.id) { repo in
                                repoRow(for: repo, in: group.id)
                            }
                            .dropDestination(for: String.self) { items, offset in
                                dropRepos(items, intoGroup: group.id, at: offset)
                            }
                        }
                    } header: {
                        HStack {
                            Text(group.name)
                            Spacer()
                        }
                        .padding(.vertical, 2)
                        .background(
                            targetedGroupHeaderID == group.id ? Color.accentColor.opacity(0.15) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6)
                        )
                        .contentShape(Rectangle())
                        .dropDestination(for: String.self) { items, _ in
                            dropRepos(items, intoGroup: group.id, at: nil)
                        } isTargeted: { targeted in
                            if targeted {
                                targetedGroupHeaderID = group.id
                            } else if targetedGroupHeaderID == group.id {
                                targetedGroupHeaderID = nil
                            }
                        }
                        .contextMenu {
                            Button("Rename Group...") {
                                groupToRename = group
                                renameGroupName = group.name
                                showRenameGroupAlert = true
                            }
                            Button("Move Up") {
                                moveGroup(id: group.id, direction: -1)
                            }
                            .disabled(index == 0)
                            Button("Move Down") {
                                moveGroup(id: group.id, direction: 1)
                            }
                            .disabled(index == repoGroups.count - 1)
                            Divider()
                            Button("Delete Group", role: .destructive) {
                                deleteGroup(id: group.id)
                            }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .accessibilityIdentifier("repositories-sidebar")
            .touchBar(content: {
                contentTouchBar
            })
        }
        .cornerRadius(12)
        .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 320)
    }

    private func repoRow(for repo: SavedRepo, in groupID: UUID?) -> some View {
        HStack {
            Text(repo.name)
                .font(.title2)
            Spacer()
            if !FileManager.default.fileExists(atPath: repo.path) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundColor(.red)
                    .help("Repository folder not found on disk. Click to resolve.")
            }
        }
        .tag(SidebarSelection.repo(repo.id))
        .contentShape(Rectangle())
        .accessibilityIdentifier("sidebar-repo-\(repo.name)")
        .help("Double-click to open \(repo.name) in a new Project window")
        .simultaneousGesture(TapGesture(count: 2).onEnded {
            openProjectWindow(for: repo)
        })
        .draggable(Self.repoDragPrefix + repo.id.uuidString)
        .contextMenu {
            Button {
                openProjectWindow(for: repo)
            } label: {
                Label("Open in New Window", systemImage: "macwindow.badge.plus")
            }
            Divider()
            Menu("Move to Group") {
                if groupID != nil {
                    Button("Saved Repositories") {
                        moveRepo(repo.id, toGroup: nil)
                    }
                    if !repoGroups.isEmpty {
                        Divider()
                    }
                }
                ForEach(repoGroups) { targetGroup in
                    Button {
                        moveRepo(repo.id, toGroup: targetGroup.id)
                    } label: {
                        if groupID == targetGroup.id {
                            Label(targetGroup.name, systemImage: "checkmark")
                        } else {
                            Text(targetGroup.name)
                        }
                    }
                }
                if !repoGroups.isEmpty || groupID != nil {
                    Divider()
                }
                Button("New Group...") {
                    pendingRepoIDForNewGroup = repo.id
                    newGroupName = ""
                    showNewGroupAlert = true
                }
            }
            Divider()
            Button("Delete Repository", role: .destructive) {
                repoToDelete = repo
                showDeleteDialog = true
            }
        }
    }

    private func openProjectWindow(for repo: SavedRepo) {
        sidebarSelection = .repo(repo.id)
        openWindow(id: ProjectView.windowID, value: repo.id)
    }

    @ViewBuilder
    private var detailView: some View {
        if sidebarSelection == .home {
            HomeView(
                onOpenRepo: { repo in
                    openRepository(at: repo.path)
                },
                onShowCloneRepo: { showCloneRepo = true },
                onShowAddRepo: { showAddRepo = true },
                onShowAddNewRepo: { showAddNewRepo = true }
            )
            .accessibilityIdentifier("home-view-screen")
        } else if let id = selectedRepoID, let repo = savedRepos.first(where: { $0.id == id }) {
            if !FileManager.default.fileExists(atPath: repo.path) {
                MissingRepoView(repo: repo, onRelocated: { newPath in
                    repo.path = newPath
                    repo.lastUpdated = Date()
                    try? modelContext.save()
                    SavedRepoBackupStore.shared.sync(repos: savedRepos)
                }, onCloneAgain: {
                    showCloneRepo = true
                }, onDelete: {
                    repoToDelete = repo
                    showDeleteDialog = true
                })
                .id(repo.id)
            } else {
                RepoView(repoTitle: repo.name, projectDirectory: repo.path)
                    .id(repo.id)
            }
        } else {
            VStack(alignment: .leading) {
                Text("Select a repository")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("select-repository-placeholder")
                if !debugSelectedName.isEmpty {
                    Text("Last resolved: \(debugSelectedName)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }

    // MARK: - Group & Reordering helpers
    private func saveRepoGroups(_ groups: [RepoGroup]) {
        if let data = try? JSONEncoder().encode(groups) {
            savedRepoGroupsData = data
        }
    }

    private func repos(in group: RepoGroup) -> [SavedRepo] {
        let lookup = Dictionary(uniqueKeysWithValues: savedRepos.map { ($0.id, $0) })
        return group.repoIDs.compactMap { lookup[$0] }
    }

    private func groupExpandedBinding(for groupID: UUID) -> Binding<Bool> {
        Binding(
            get: {
                repoGroups.first(where: { $0.id == groupID })?.isExpanded ?? true
            },
            set: { newValue in
                var groups = repoGroups
                guard let index = groups.firstIndex(where: { $0.id == groupID }) else { return }
                groups[index].isExpanded = newValue
                saveRepoGroups(groups)
            }
        )
    }

    private func createGroup(named rawName: String, movingRepoID: UUID? = nil) {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        var groups = repoGroups
        let newGroup = RepoGroup(name: trimmed, repoIDs: [])
        groups.append(newGroup)
        saveRepoGroups(groups)

        if let repoID = movingRepoID {
            moveRepo(repoID, toGroup: newGroup.id)
        }
    }

    private func renameGroup(id: UUID, to rawName: String) {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        var groups = repoGroups
        guard let index = groups.firstIndex(where: { $0.id == id }) else { return }
        groups[index].name = trimmed
        saveRepoGroups(groups)
    }

    private func deleteGroup(id: UUID) {
        var groups = repoGroups
        groups.removeAll { $0.id == id }
        saveRepoGroups(groups)
    }

    private func moveGroup(id: UUID, direction: Int) {
        var groups = repoGroups
        guard let index = groups.firstIndex(where: { $0.id == id }) else { return }
        let destination = index + direction
        guard groups.indices.contains(destination) else { return }
        groups.swapAt(index, destination)
        saveRepoGroups(groups)
    }

    private func moveRepo(_ repoID: UUID, toGroup targetGroupID: UUID?) {
        _ = dropRepos([Self.repoDragPrefix + repoID.uuidString], intoGroup: targetGroupID, at: nil)
    }

    @discardableResult
    private func dropRepos(_ items: [String], intoGroup targetGroupID: UUID?, at offset: Int?) -> Bool {
        let validIDs = Set(savedRepos.map(\.id))
        var seen = Set<UUID>()
        let droppedIDs = items.compactMap { raw -> UUID? in
            guard raw.hasPrefix(Self.repoDragPrefix),
                  let id = UUID(uuidString: String(raw.dropFirst(Self.repoDragPrefix.count))),
                  validIDs.contains(id),
                  seen.insert(id).inserted else {
                return nil
            }
            return id
        }
        guard !droppedIDs.isEmpty else { return false }

        let droppedSet = Set(droppedIDs)
        var groups = repoGroups

        let targetIDs: [UUID]
        if let targetGroupID, let targetGroup = groups.first(where: { $0.id == targetGroupID }) {
            targetIDs = repos(in: targetGroup).map(\.id)
        } else {
            targetIDs = ungroupedRepos.map(\.id)
        }

        let clampedOffset = min(max(offset ?? targetIDs.count, 0), targetIDs.count)
        let removedBefore = targetIDs.prefix(clampedOffset).filter { droppedSet.contains($0) }.count
        let adjustedIndex = clampedOffset - removedBefore

        // Remove dropped repositories from every group before reinserting
        for index in groups.indices {
            groups[index].repoIDs.removeAll { droppedSet.contains($0) }
        }

        if let targetGroupID, let targetIndex = groups.firstIndex(where: { $0.id == targetGroupID }) {
            var updatedGroupIDs = targetIDs.filter { !droppedSet.contains($0) }
            updatedGroupIDs.insert(contentsOf: droppedIDs, at: min(adjustedIndex, updatedGroupIDs.count))
            groups[targetIndex].repoIDs = updatedGroupIDs
            groups[targetIndex].isExpanded = true
            saveRepoGroups(groups)

            let remainingUngroupedOrder = savedRepoOrderIDs.filter { !droppedSet.contains($0) }
            savedRepoOrder = remainingUngroupedOrder.map(\.uuidString).joined(separator: ",")
        } else {
            saveRepoGroups(groups)

            var updatedUngroupedIDs = targetIDs.filter { !droppedSet.contains($0) }
            updatedUngroupedIDs.insert(contentsOf: droppedIDs, at: min(adjustedIndex, updatedUngroupedIDs.count))
            savedRepoOrder = updatedUngroupedIDs.map(\.uuidString).joined(separator: ",")
        }

        return true
    }

    private func pruneRepoFromGroups(_ repoID: UUID) {
        var groups = repoGroups
        var didChange = false
        for index in groups.indices {
            let previousCount = groups[index].repoIDs.count
            groups[index].repoIDs.removeAll { $0 == repoID }
            if groups[index].repoIDs.count != previousCount {
                didChange = true
            }
        }
        if didChange {
            saveRepoGroups(groups)
        }
    }

    // MARK: - Deletion helpers
    private func deleteSavedRepo(repo: SavedRepo, removeFiles: Bool) {
        // Optionally remove files on disk first
        if removeFiles {
            do {
                try FileManager.default.removeItem(atPath: repo.path)
            } catch {
                // If file deletion fails, show message but still attempt model deletion
                deleteResultMessage = "Failed to remove repository files: \(error.localizedDescription)"
                showDeleteResultAlert = true
            }
        }

        // Delete the saved repo from SwiftData model
        // If the deleted repo is currently selected, return to Home so the detail updates
        if selectedRepoID == repo.id {
            sidebarSelection = .home
        }
        if lastOpenedRepoPath == repo.path {
            lastOpenedRepoPath = ""
        }

        print("ContentView: deleting repo id=\(repo.id) name=\(repo.name)")
        pruneRepoFromGroups(repo.id)
        modelContext.delete(repo)
        do {
            try modelContext.save()
            SavedRepoBackupStore.shared.sync(repos: savedRepos.filter { $0.id != repo.id })
            deleteResultMessage = "Deleted \(repo.name)"
            print("ContentView: modelContext.save() succeeded")
        } catch {
            deleteResultMessage = "Failed to delete saved repo: \(error.localizedDescription)"
            print("ContentView: modelContext.save() failed: \(error)")
        }
        showDeleteResultAlert = true
        repoToDelete = nil
    }

    private func openRepository(at path: String) {
        guard let repo = savedRepos.first(where: { $0.path == path }) else { return }
        sidebarSelection = .repo(repo.id)
        debugSelectedName = repo.name
        lastOpenedRepoPath = repo.path
        syncSelectedRepository()
    }

    private func selectInitialRepository(from repos: [SavedRepo]) {
        if let preferred = LaunchPreferences.preferredRepository(from: repos, lastOpenedPath: lastOpenedRepoPath) {
            sidebarSelection = .repo(preferred.id)
            debugSelectedName = preferred.name
            lastOpenedRepoPath = preferred.path
        } else {
            sidebarSelection = .home
        }
    }

    private func handlePendingNavigation(for path: String) {
        guard let pendingNavigation else { return }
        switch pendingNavigation {
        case .issues(let pendingPath) where pendingPath == path:
            NotificationCenter.default.post(name: .newgitOpenIssuesInSelectedRepo, object: path)
            self.pendingNavigation = nil
        case .release(let pendingPath) where pendingPath == path:
            NotificationCenter.default.post(name: .newgitOpenReleaseInSelectedRepo, object: path)
            self.pendingNavigation = nil
        default:
            break
        }
    }

    private func syncSelectedRepository() {
        guard let id = selectedRepoID,
              let repo = savedRepos.first(where: { $0.id == id }) else {
            commandCenter.selectedRepositoryPath = nil
            return
        }

        commandCenter.selectedRepositoryPath = repo.path
    }

    @ViewBuilder
    private var contentTouchBar: some View {
        HStack(spacing: 10) {
            touchBarButton("Clone") { showCloneRepo = true }
            touchBarButton("Add Existing") { showAddRepo = true }
            touchBarButton("Add New") { showAddNewRepo = true }
            touchBarButton("Push", disabled: !hasSelectedRepository) {
                guard let selectedRepositoryPath else { return }
                NotificationCenter.default.post(name: .newgitShowPushInSelectedRepo, object: selectedRepositoryPath)
            }
            touchBarButton("Pull", disabled: !hasSelectedRepository) {
                guard let selectedRepositoryPath else { return }
                NotificationCenter.default.post(name: .newgitPullInSelectedRepo, object: selectedRepositoryPath)
            }
            touchBarButton("Stash", disabled: !hasSelectedRepository) {
                guard let selectedRepositoryPath else { return }
                NotificationCenter.default.post(name: .newgitShowStashInSelectedRepo, object: selectedRepositoryPath)
            }
            touchBarButton("Issues", disabled: !hasSelectedRepository) {
                guard let selectedRepositoryPath else { return }
                NotificationCenter.default.post(name: .newgitOpenIssues, object: selectedRepositoryPath)
            }
            touchBarButton("PRs", disabled: !hasSelectedRepository) {
                guard let selectedRepositoryPath else { return }
                NotificationCenter.default.post(name: .newgitShowPullRequestsInSelectedRepo, object: selectedRepositoryPath)
            }
            touchBarButton("New Issue", disabled: !hasSelectedRepository) {
                guard let selectedRepositoryPath else { return }
                NotificationCenter.default.post(name: .newgitCreateIssue, object: selectedRepositoryPath)
            }
            touchBarButton("New PR", disabled: !hasSelectedRepository) {
                guard let selectedRepositoryPath else { return }
                NotificationCenter.default.post(name: .newgitShowCreatePullRequestInSelectedRepo, object: selectedRepositoryPath)
            }
            touchBarButton("Release", disabled: !hasSelectedRepository) {
                guard let selectedRepositoryPath else { return }
                NotificationCenter.default.post(name: .newgitOpenRelease, object: selectedRepositoryPath)
            }
            touchBarButton("Ignored", disabled: !hasSelectedRepository) {
                guard let selectedRepositoryPath else { return }
                NotificationCenter.default.post(name: .newgitOpenIgnoredFilesInSelectedRepo, object: selectedRepositoryPath)
            }
            touchBarButton("README", disabled: !hasSelectedRepository) {
                guard let selectedRepositoryPath else { return }
                NotificationCenter.default.post(name: .newgitOpenReadmeEditorInSelectedRepo, object: selectedRepositoryPath)
            }
            touchBarButton("Refresh", disabled: !hasSelectedRepository) {
                guard let selectedRepositoryPath else { return }
                NotificationCenter.default.post(name: .newgitRefreshSelectedRepo, object: selectedRepositoryPath)
            }
        }
        .buttonStyle(.plain)
        .tint(.primary)
    }

    private func touchBarButton(_ title: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color.clear)
                .foregroundStyle(disabled ? .secondary : .primary)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

#Preview {
    ContentView()
        .modelContainer(for: [SavedRepo.self])
}
