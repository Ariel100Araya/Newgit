//
//  HomeView.swift
//  Newgit
//
//  Created by Ariel Araya-Madrigal on 12/18/26.
//

import SwiftUI
import SwiftData
#if os(macOS)
import AppKit
#endif

/// Shared UserDefaults keys and helpers for controlling whether Newgit opens Home or the last repository.
enum LaunchPreferences {
    static let openHomeOnLaunchKey = "openHomeOnLaunch"
    static let lastOpenedRepoPathKey = "lastOpenedRepoPath"
    static let cachedGitHubUsernameKey = "cachedGitHubUsername"

    static func shouldOpenHomeOnLaunch(defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: openHomeOnLaunchKey) == nil {
            return true
        }
        return defaults.bool(forKey: openHomeOnLaunchKey)
    }

    /// Resolves the repository to restore when opening the workspace directly.
    /// Prefers the explicitly saved last-opened path, then the most recently updated existing repository.
    static func preferredRepository(from repos: [SavedRepo], lastOpenedPath: String) -> SavedRepo? {
        if !lastOpenedPath.isEmpty, let matched = repos.first(where: { $0.path == lastOpenedPath }) {
            return matched
        }

        let existingRepos = repos.filter { FileManager.default.fileExists(atPath: $0.path) }
        if let mostRecentExisting = existingRepos.max(by: { $0.lastUpdated < $1.lastUpdated }) {
            return mostRecentExisting
        }

        return repos.max(by: { $0.lastUpdated < $1.lastUpdated }) ?? repos.first
    }
}

private struct RepoCardStatus: Equatable {
    let branch: String?
    let hasUpstream: Bool
    let aheadCount: Int
    let behindCount: Int
    let changedFileCount: Int

    var isCleanAndSynced: Bool {
        hasUpstream && aheadCount == 0 && behindCount == 0 && changedFileCount == 0
    }
}

struct HomeView: View {
    @Query private var savedRepos: [SavedRepo]
    @AppStorage(LaunchPreferences.openHomeOnLaunchKey) private var openHomeOnLaunch: Bool = true
    @AppStorage(LaunchPreferences.lastOpenedRepoPathKey) private var lastOpenedRepoPath: String = ""
    @AppStorage(LaunchPreferences.cachedGitHubUsernameKey) private var githubUsername: String = ""

    var onOpenRepo: ((SavedRepo) -> Void)? = nil
    var onShowCloneRepo: (() -> Void)? = nil
    var onShowAddRepo: (() -> Void)? = nil
    var onShowAddNewRepo: (() -> Void)? = nil

    @State private var searchText: String = ""
    @State private var repoStatuses: [UUID: RepoCardStatus] = [:]
    @State private var showCloneRepoSheet: Bool = false
    @State private var showAddExistingRepoSheet: Bool = false
    @State private var showAddNewRepoSheet: Bool = false

    private var lastRepo: SavedRepo? {
        LaunchPreferences.preferredRepository(from: savedRepos, lastOpenedPath: lastOpenedRepoPath)
    }

    private var sortedRepos: [SavedRepo] {
        savedRepos.sorted { first, second in
            let firstExists = FileManager.default.fileExists(atPath: first.path)
            let secondExists = FileManager.default.fileExists(atPath: second.path)
            if firstExists != secondExists {
                return firstExists && !secondExists
            }
            if first.path == lastOpenedRepoPath && second.path != lastOpenedRepoPath {
                return true
            }
            if second.path == lastOpenedRepoPath && first.path != lastOpenedRepoPath {
                return false
            }
            return first.name.localizedCompare(second.name) == .orderedAscending
        }
    }

    private var filteredRepos: [SavedRepo] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return sortedRepos }
        return sortedRepos.filter { repo in
            repo.name.localizedCaseInsensitiveContains(trimmed) ||
            repo.path.localizedCaseInsensitiveContains(trimmed)
        }
    }

    private let gridColumns = [
        GridItem(.adaptive(minimum: 260, maximum: 420), spacing: 14)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                headerSection
                    .padding(.horizontal, 28)

                if let lastRepo {
                    continueSection(for: lastRepo)
                        .padding(.horizontal, 28)
                }

                repositoriesSection
                    .padding(.horizontal, 28)

                launchPreferenceSection
                    .padding([.leading, .bottom, .trailing],28)
            }
            .frame(maxWidth: 1080, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .accessibilityIdentifier("home-view-root")
        .task(id: savedRepos.map { "\($0.id.uuidString):\($0.path)" }) {
            await loadRepositoryStatuses()
        }
        .task {
            if let username = await Self.fetchGitHubUsername() {
                githubUsername = username
            }
        }
        .sheet(isPresented: $showCloneRepoSheet) {
            CloneRepoView()
        }
        .sheet(isPresented: $showAddExistingRepoSheet) {
            AddRepoView()
        }
        .sheet(isPresented: $showAddNewRepoSheet) {
            AddNewRepoView()
        }
    }

    // MARK: - Sections

    private var headerSection: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 0) {
                headerTitle
                Spacer(minLength: 16)
                quickActionsRow
            }

            VStack(alignment: .leading, spacing: 14) {
                headerTitle
                quickActionsRow
            }
        }
    }

    private var headerTitle: some View {
        let trimmedUsername = githubUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        return TimelineView(.periodic(from: .now, by: 60)) { context in
            let greeting = Self.greeting(for: context.date)
            VStack(alignment: .leading) {
                Text(trimmedUsername.isEmpty ? greeting : "\(greeting), \(trimmedUsername)")
                    .font(.largeTitle)
                    .bold()
            }
        }
    }

    private static func greeting(for date: Date) -> String {
        let hour = Calendar.current.component(.hour, from: date)
        switch hour {
        case 5..<12:
            return "Good Morning"
        case 12..<17:
            return "Good Afternoon"
        default:
            return "Good Evening"
        }
    }

    @ViewBuilder
    private var quickActionsRow: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    glassActionButton(title: "Clone", systemImage: "arrow.down.circle", identifier: "home-clone-button") {
                        triggerCloneRepo()
                    }
                    glassActionButton(title: "Add Existing", systemImage: "folder.badge.plus", identifier: "home-add-existing-button") {
                        triggerAddExistingRepo()
                    }
                    glassActionButton(title: "New Repo", systemImage: "plus.circle", identifier: "home-add-new-button") {
                        triggerAddNewRepo()
                    }
                }
            }
        } else {
            HStack(spacing: 10) {
                fallbackActionButton(title: "Clone", systemImage: "arrow.down.circle", identifier: "home-clone-button") {
                    triggerCloneRepo()
                }
                fallbackActionButton(title: "Add Existing", systemImage: "folder.badge.plus", identifier: "home-add-existing-button") {
                    triggerAddExistingRepo()
                }
                fallbackActionButton(title: "New Repo", systemImage: "plus.circle", identifier: "home-add-new-button") {
                    triggerAddNewRepo()
                }
            }
        }
    }

    private func continueSection(for repo: SavedRepo) -> some View {
        let exists = FileManager.default.fileExists(atPath: repo.path)
        let status = repoStatuses[repo.id]
        let branch = status?.branch

        return VStack(alignment: .leading, spacing: 10) {
            Text("Continue where you left off")
                .font(.headline)
                .foregroundStyle(.secondary)

            HStack(spacing: 16) {
                Image(systemName: exists ? "chevron.left.forwardslash.chevron.right.square.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 36))
                    .foregroundStyle(exists ? Color.accentColor : Color.red)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(repo.name)
                            .font(.title2)
                            .bold()
                            .lineLimit(1)

                        if let branch, !branch.isEmpty {
                            branchBadge(branch)
                        }

                        if exists, let status {
                            syncStatusBadge(status)
                        }
                    }

                    Text(abbreviatedPath(repo.path))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if !exists {
                        Text("Repository folder not found on disk")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                Spacer(minLength: 12)
                if #available(macOS 26.0, *) {
                    glassActionButton(title: "Open", systemImage: "arrow.right", identifier: "home-open-last-repo-button") {
                        openRepo(repo)
                    }
                } else {
                    // Fallback on earlier versions
                    Button {
                        openRepo(repo)
                    } label: {
                        Label("Open", systemImage: "arrow.right")
                            .padding(.horizontal, 6)
                    }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("home-open-last-repo-button")
                }
            }
            .padding(18)
            .background(cardBackground(cornerRadius: 14))
            .overlay(cardBorder(cornerRadius: 14))
            .contentShape(RoundedRectangle(cornerRadius: 14))
            .onTapGesture {
                openRepo(repo)
            }
        }
    }

    private var repositoriesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text("Repositories")
                    .font(.headline)
                    .foregroundStyle(.secondary)

                Spacer()

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                    TextField("Filter repositories…", text: $searchText)
                        .textFieldStyle(.plain)
                        .frame(width: 200)
                        .accessibilityIdentifier("home-repo-search-field")
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(cardBackground(cornerRadius: 8))
                .overlay(cardBorder(cornerRadius: 8))
            }

            if filteredRepos.isEmpty {
                VStack(spacing: 8) {
                    Text(searchText.isEmpty ? "No repositories yet" : "No repositories match \"\(searchText)\"")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    if !searchText.isEmpty {
                        Button("Clear Filter") {
                            searchText = ""
                        }
                        .buttonStyle(.link)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)
                .background(cardBackground(cornerRadius: 12))
                .overlay(cardBorder(cornerRadius: 12))
            } else {
                LazyVGrid(columns: gridColumns, spacing: 14) {
                    ForEach(filteredRepos, id: \.id) { repo in
                        repoCard(repo)
                    }
                }
            }
        }
    }

    private func repoCard(_ repo: SavedRepo) -> some View {
        let exists = FileManager.default.fileExists(atPath: repo.path)
        let isLast = repo.path == lastOpenedRepoPath
        let status = repoStatuses[repo.id]
        let branch = status?.branch

        return Button {
            openRepo(repo)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: exists ? "folder.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(exists ? Color.accentColor : Color.red)
                        .font(.title3)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(repo.name)
                            .font(.headline)
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        Text(abbreviatedPath(repo.path))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    Spacer(minLength: 4)

                    if isLast {
                        Text("Last")
                            .font(.caption2)
                            .fontWeight(.medium)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.15), in: Capsule())
                            .foregroundStyle(Color.accentColor)
                    }
                }

                HStack(spacing: 8) {
                    if !exists {
                        Text("Missing folder")
                            .font(.caption2)
                            .foregroundStyle(.red)
                    } else if let branch, !branch.isEmpty {
                        branchBadge(branch)
                    } else {
                        Text("Local repository")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }

                    Spacer()

                    if exists {
                        if let status {
                            syncStatusBadge(status)
                        } else {
                            Text("Checking…")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground(cornerRadius: 12))
            .overlay(cardBorder(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home-repo-card-\(repo.name)")
        .contextMenu {
            Button("Open") {
                openRepo(repo)
            }
            #if os(macOS)
            if exists {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: repo.path)])
                }
            }
            #endif
        }
    }

    private var launchPreferenceSection: some View {
        HStack(alignment: .center, spacing: 16) {
            Image(systemName: openHomeOnLaunch ? "house.fill" : "arrow.uturn.backward.circle.fill")
                .font(.title2)
                .foregroundStyle(.secondary)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text("Startup behavior")
                    .font(.headline)
                Text(
                    openHomeOnLaunch
                    ? "Newgit opens Home when launched. Turn off to jump straight to your last repository. You can also change this in Settings (⌘,)."
                    : "Newgit opens your last repository when launched. Turn on to show Home first. You can also change this in Settings (⌘,)."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 16)

            Toggle("Open Newgit Home on launch", isOn: $openHomeOnLaunch)
                .toggleStyle(.switch)
                .labelsHidden()
                .accessibilityLabel("Open Newgit Home on launch")
                .accessibilityIdentifier("home-launch-toggle")
        }
        .padding(16)
        .background(cardBackground(cornerRadius: 12))
        .overlay(cardBorder(cornerRadius: 12))
    }

    // MARK: - Small View Helpers

    private func branchBadge(_ branch: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "arrow.triangle.branch")
                .font(.caption2)
            Text(branch)
                .font(.caption2)
                .lineLimit(1)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Color.secondary.opacity(0.12), in: Capsule())
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func syncStatusBadge(_ status: RepoCardStatus) -> some View {
        let presentation = syncStatusPresentation(for: status)
        HStack(spacing: 4) {
            Image(systemName: presentation.icon)
                .font(.caption2)
            Text(presentation.label)
                .font(.caption2)
                .lineLimit(1)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(presentation.color.opacity(0.14), in: Capsule())
        .foregroundStyle(presentation.color)
        .help(presentation.help)
    }

    private func syncStatusPresentation(for status: RepoCardStatus) -> (icon: String, label: String, color: Color, help: String) {
        let uncommittedNote = status.changedFileCount > 0
            ? " • \(status.changedFileCount) uncommitted change\(status.changedFileCount == 1 ? "" : "s")"
            : ""

        if status.aheadCount > 0 && status.behindCount > 0 {
            return (
                "arrow.up.arrow.down",
                "↓\(status.behindCount) ↑\(status.aheadCount)",
                .orange,
                "\(status.behindCount) update\(status.behindCount == 1 ? "" : "s") from remote, \(status.aheadCount) commit\(status.aheadCount == 1 ? "" : "s") to push\(uncommittedNote)"
            )
        }

        if status.behindCount > 0 {
            return (
                "arrow.down.circle.fill",
                "\(status.behindCount) to pull",
                .blue,
                "\(status.behindCount) update\(status.behindCount == 1 ? "" : "s") available from remote\(uncommittedNote)"
            )
        }

        if status.aheadCount > 0 {
            return (
                "arrow.up.circle.fill",
                "\(status.aheadCount) to push",
                .orange,
                "\(status.aheadCount) local commit\(status.aheadCount == 1 ? "" : "s") ready to push\(uncommittedNote)"
            )
        }

        if status.changedFileCount > 0 {
            return (
                "pencil.circle.fill",
                "\(status.changedFileCount) changed",
                .orange,
                "\(status.changedFileCount) uncommitted local change\(status.changedFileCount == 1 ? "" : "s")"
            )
        }

        if !status.hasUpstream {
            return (
                "laptopcomputer",
                "Local only",
                .secondary,
                "No upstream tracking branch configured"
            )
        }

        return (
            "checkmark.circle.fill",
            "Up to date",
            .green,
            "Everything is synced with remote"
        )
    }

    @available(macOS 26.0, *)
    private func glassActionButton(
        title: String,
        systemImage: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
        }
        .buttonStyle(.borderless)
        .glassEffect(.regular.interactive())
        .accessibilityIdentifier(identifier)
    }

    private func fallbackActionButton(
        title: String,
        systemImage: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier(identifier)
    }

    private func cardBackground(cornerRadius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.primary.opacity(0.04))
    }

    private func cardBorder(cornerRadius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .stroke(Color.primary.opacity(0.08), lineWidth: 1)
    }

    private func abbreviatedPath(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    // MARK: - Actions

    private func openRepo(_ repo: SavedRepo) {
        lastOpenedRepoPath = repo.path
        onOpenRepo?(repo)
    }

    private func triggerCloneRepo() {
        if let onShowCloneRepo {
            onShowCloneRepo()
        } else {
            showCloneRepoSheet = true
        }
    }

    private func triggerAddExistingRepo() {
        if let onShowAddRepo {
            onShowAddRepo()
        } else {
            showAddExistingRepoSheet = true
        }
    }

    private func triggerAddNewRepo() {
        if let onShowAddNewRepo {
            onShowAddNewRepo()
        } else {
            showAddNewRepoSheet = true
        }
    }

    /// Loads local git status immediately, then refreshes remote tracking refs quietly in the background.
    private func loadRepositoryStatuses() async {
        let entries = savedRepos.map { (id: $0.id, path: $0.path) }
        var localStatuses: [UUID: RepoCardStatus] = [:]

        for entry in entries {
            if Task.isCancelled { return }
            guard FileManager.default.fileExists(atPath: entry.path) else { continue }
            if let status = await Self.readGitStatus(at: entry.path) {
                localStatuses[entry.id] = status
            }
        }

        guard !Task.isCancelled else { return }
        repoStatuses = localStatuses

        let remoteEntries = entries.filter { localStatuses[$0.id]?.hasUpstream == true }
        await withTaskGroup(of: (UUID, RepoCardStatus?).self) { group in
            for entry in remoteEntries {
                group.addTask {
                    let didFetch = await Self.fetchRemote(at: entry.path)
                    guard didFetch else { return (entry.id, nil) }
                    let refreshed = await Self.readGitStatus(at: entry.path)
                    return (entry.id, refreshed)
                }
            }

            for await (id, refreshed) in group {
                if Task.isCancelled { return }
                if let refreshed {
                    repoStatuses[id] = refreshed
                }
            }
        }
    }

    nonisolated private static func gitEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let defaultPaths = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        let existingPaths = (env["PATH"] ?? "").split(separator: ":").map(String.init)
        var seen = Set<String>()
        env["PATH"] = (defaultPaths + existingPaths).filter { seen.insert($0).inserted }.joined(separator: ":")
        env["GIT_TERMINAL_PROMPT"] = "0"
        if env["GIT_SSH_COMMAND"] == nil {
            env["GIT_SSH_COMMAND"] = "ssh -o BatchMode=yes"
        }
        return env
    }

    private static func fetchGitHubUsername() async -> String? {
        await Task.detached(priority: .utility) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["gh", "api", "user", "--jq", ".login"]
            process.environment = gitEnvironment()

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = Pipe()

            do {
                try process.run()
                process.waitUntilExit()
                guard process.terminationStatus == 0 else { return nil }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let login = String(data: data, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return login?.isEmpty == false ? login : nil
            } catch {
                return nil
            }
        }.value
    }

    private static func fetchRemote(at path: String) async -> Bool {
        await Task.detached(priority: .utility) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["git", "-C", path, "fetch", "--quiet"]
            process.environment = gitEnvironment()
            process.standardOutput = Pipe()
            process.standardError = Pipe()

            do {
                try process.run()
                process.waitUntilExit()
                return process.terminationStatus == 0
            } catch {
                return false
            }
        }.value
    }

    private static func readGitStatus(at path: String) async -> RepoCardStatus? {
        await Task.detached(priority: .utility) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["git", "-C", path, "status", "--porcelain=v2", "-b"]
            process.environment = gitEnvironment()

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = Pipe()

            do {
                try process.run()
                process.waitUntilExit()
                guard process.terminationStatus == 0 else { return nil }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let output = String(data: data, encoding: .utf8) ?? ""
                return parsePorcelainV2Status(output)
            } catch {
                return nil
            }
        }.value
    }

    nonisolated private static func parsePorcelainV2Status(_ output: String) -> RepoCardStatus {
        var branch: String?
        var hasUpstream = false
        var aheadCount = 0
        var behindCount = 0
        var changedFileCount = 0

        for line in output.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("# branch.head ") {
                let value = String(line.dropFirst("# branch.head ".count))
                branch = value.isEmpty ? nil : value
            } else if line.hasPrefix("# branch.upstream ") {
                hasUpstream = true
            } else if line.hasPrefix("# branch.ab ") {
                let parts = line.dropFirst("# branch.ab ".count).split(separator: " ")
                for part in parts {
                    if part.hasPrefix("+"), let count = Int(part.dropFirst()) {
                        aheadCount = count
                    } else if part.hasPrefix("-"), let count = Int(part.dropFirst()) {
                        behindCount = count
                    }
                }
            } else if !line.hasPrefix("# ") {
                changedFileCount += 1
            }
        }

        return RepoCardStatus(
            branch: branch,
            hasUpstream: hasUpstream,
            aheadCount: aheadCount,
            behindCount: behindCount,
            changedFileCount: changedFileCount
        )
    }
}

#Preview {
    HomeView()
        .modelContainer(for: [SavedRepo.self], inMemory: true)
}
