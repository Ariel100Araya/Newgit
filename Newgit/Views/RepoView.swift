//
//  RepoView.swift
//  Newgit
//
//  Created by Ariel Araya-Madrigal on 12/6/25.
//

import SwiftUI
import AppKit

struct RepoView: View {
    // Make these immutable inputs instead of @State so they update predictably when parent passes new values
    let repoTitle: String
    let projectDirectory: String
    @State private var pushTitle: String = ""
    @State private var showCommandOutput: Bool = false
    @State private var gitPush: Bool =  false
    @State private var showPush: Bool = false
    @State private var repoStatus: RepoStatusSnapshot? = nil
    @State private var isLoadingRepoStatus: Bool = false
    
    // New state to drive selectable list + selected diff
    @State private var changedFiles: [String] = []
    @State private var selectedFile: String? = nil
    @State private var selectedFileDiff: String = ""
    // Cache raw command output for the fallback UI to avoid running commands while building the view
    @State private var changedFilesFallbackOutput: String = ""
    
    // Branch state
    @State private var branches: [String] = []
    @State private var currentBranch: String = ""
    // Whether Push action should be enabled
    @State private var canPush: Bool = false
    
    // New states for branch actions
    @State private var showAddBranchSheet: Bool = false
    @State private var newBranchName: String = ""
    @State private var showDeleteBranchSheet: Bool = false
    @State private var branchToDelete: String = ""
    
    @State private var showMergeSheet: Bool = false
    @State private var mergeTargetBranch: String = ""

    @State private var showPRSheet: Bool = false
    @State private var prTitle: String = ""
    @State private var prBody: String = ""
    @State private var prBaseBranch: String = ""
    
    @State private var showStashSheet: Bool = false
    @State private var stashMessage: String = ""
    @State private var stashIncludeUntracked: Bool = true
    
    // Navigation state for the Issues screen
    @State private var showIssuesLink: Bool = false
    // Navigation state for the Insights screen
    @State private var showInsightsLink: Bool = false
    // Navigation state for the Pull Requests screen
    @State private var showPullRequestsLink: Bool = false
    // Navigation state for the Add Release screen
    @State private var showReleaseLink: Bool = false
    // Navigation state for the Ignored Files screen
    @State private var showIgnoredFilesLink: Bool = false
    // Navigation state for the Blame Timeline screen
    @State private var showBlameTimelineLink: Bool = false
    @State private var showReadmeEditor: Bool = false
    
    var body: some View {
        let navigation = NavigationStack {
            repositoryContent
                .navigationDestination(isPresented: $showIssuesLink) {
                    IssuesView(projectDirectory: projectDirectory)
                }
                .navigationDestination(isPresented: $showInsightsLink) {
                    insightsDestinationView()
                }
                .navigationDestination(isPresented: $showPullRequestsLink) {
                    PullRequestsView(projectDirectory: projectDirectory)
                }
                .navigationDestination(isPresented: $showReleaseLink) {
                    ReleaseView(projectDirectory: projectDirectory)
                }
                .navigationDestination(isPresented: $showIgnoredFilesLink) {
                    IgnoredFilesView(projectDirectory: projectDirectory)
                }
                .navigationDestination(isPresented: $showBlameTimelineLink) {
                    BlameTimelineView(projectDirectory: projectDirectory)
                }
        }

        var anyView = AnyView(navigation)

        anyView = AnyView(anyView.sheet(isPresented: $showPush) {
            PushView(projectDirectory: projectDirectory, onSuccess: {
                DispatchQueue.main.async {
                    self.changedFiles = []
                    self.selectedFile = nil
                    self.selectedFileDiff = ""
                    self.changedFilesFallbackOutput = ""
                }
                refreshRepositoryState()
            })
        })

        anyView = AnyView(anyView.sheet(isPresented: $showAddBranchSheet) { addBranchSheet })
        anyView = AnyView(anyView.sheet(isPresented: $showDeleteBranchSheet) { deleteBranchSheet })
        anyView = AnyView(anyView.sheet(isPresented: $showMergeSheet) { mergeBranchSheet })
        anyView = AnyView(anyView.sheet(isPresented: $showPRSheet) { pullRequestSheet })
        anyView = AnyView(anyView.sheet(isPresented: $showStashSheet) { stashSheet })
        anyView = AnyView(anyView.sheet(isPresented: $showReadmeEditor) {
            RichReadmeEditorSheet(projectDirectory: projectDirectory, repoTitle: repoTitle) {
                refreshRepositoryState()
            }
        })

        anyView = AnyView(anyView.onAppear {
            DispatchQueue.global(qos: .userInitiated).async {
                loadChangedFiles()
                loadBranches()
                loadRepoStatus()
                DispatchQueue.global(qos: .utility).async {
                    updatePushAvailability()
                }
            }
        })

        anyView = AnyView(anyView.onChange(of: showPush) { _, newValue in
            if newValue == false {
                refreshRepositoryState()
            }
        })
        anyView = AnyView(anyView.onChange(of: showAddBranchSheet) { oldValue, newValue in
            print("showAddBranchSheet changed -> \(newValue) (old=\(oldValue))")
            if newValue == false { refreshRepositoryState() }
        })
        anyView = AnyView(anyView.onChange(of: showMergeSheet) { oldValue, newValue in
            print("showMergeSheet changed -> \(newValue) (old=\(oldValue))")
            if newValue == false { refreshRepositoryState() }
        })
        anyView = AnyView(anyView.onChange(of: showPRSheet) { oldValue, newValue in
            print("showPRSheet changed -> \(newValue) (old=\(oldValue))")
            if newValue == false { refreshRepositoryState() }
        })
        anyView = AnyView(anyView.onChange(of: showStashSheet) { oldValue, newValue in
            print("showStashSheet changed -> \(newValue) (old=\(oldValue))")
            if newValue == false { refreshRepositoryState() }
        })
        anyView = AnyView(anyView.onChange(of: currentBranch) { _, _ in
            DispatchQueue.global(qos: .utility).async {
                updatePushAvailability()
            }
        })
        anyView = AnyView(anyView.onChange(of: branches) { _, _ in
            DispatchQueue.global(qos: .utility).async {
                updatePushAvailability()
            }
        })
        anyView = AnyView(anyView.onChange(of: changedFiles) { _, newFiles in
            DispatchQueue.main.async {
                self.canPush = !newFiles.isEmpty
            }
            DispatchQueue.global(qos: .utility).async {
                updatePushAvailability()
            }
        })

        anyView = AnyView(anyView.onReceive(NotificationCenter.default.publisher(for: .newgitOpenIssuesInSelectedRepo)) { notification in
            guard let path = notification.object as? String, path == projectDirectory else { return }
            showIssuesLink = true
        })
        anyView = AnyView(anyView.onReceive(NotificationCenter.default.publisher(for: .newgitShowPullRequestsInSelectedRepo)) { notification in
            guard let path = notification.object as? String, path == projectDirectory else { return }
            showPullRequestsLink = true
        })
        anyView = AnyView(anyView.onReceive(NotificationCenter.default.publisher(for: .newgitShowPushInSelectedRepo)) { notification in
            guard let path = notification.object as? String, path == projectDirectory else { return }
            showPush = true
        })
        anyView = AnyView(anyView.onReceive(NotificationCenter.default.publisher(for: .newgitPullInSelectedRepo)) { notification in
            guard let path = notification.object as? String, path == projectDirectory else { return }
            performPull()
        })
        anyView = AnyView(anyView.onReceive(NotificationCenter.default.publisher(for: .newgitShowStashInSelectedRepo)) { notification in
            guard let path = notification.object as? String, path == projectDirectory else { return }
            stashMessage = ""
            stashIncludeUntracked = true
            showStashSheet = true
        })
        anyView = AnyView(anyView.onReceive(NotificationCenter.default.publisher(for: .newgitShowCreatePullRequestInSelectedRepo)) { notification in
            guard let path = notification.object as? String, path == projectDirectory else { return }
            prTitle = ""
            prBody = ""
            prBaseBranch = branches.first(where: { $0 != currentBranch }) ?? (branches.first ?? "main")
            showPRSheet = true
        })
        anyView = AnyView(anyView.onReceive(NotificationCenter.default.publisher(for: .newgitOpenReleaseInSelectedRepo)) { notification in
            guard let path = notification.object as? String, path == projectDirectory else { return }
            showReleaseLink = true
        })
        anyView = AnyView(anyView.onReceive(NotificationCenter.default.publisher(for: .newgitOpenIgnoredFilesInSelectedRepo)) { notification in
            guard let path = notification.object as? String, path == projectDirectory else { return }
            showIgnoredFilesLink = true
        })
        anyView = AnyView(anyView.onReceive(NotificationCenter.default.publisher(for: .newgitOpenReadmeEditorInSelectedRepo)) { notification in
            guard let path = notification.object as? String, path == projectDirectory else { return }
            showReadmeEditor = true
        })
        anyView = AnyView(anyView.onReceive(NotificationCenter.default.publisher(for: .newgitRefreshSelectedRepo)) { notification in
            guard let path = notification.object as? String, path == projectDirectory else { return }
            refreshRepositoryState()
        })
        anyView = AnyView(anyView.onReceive(NotificationCenter.default.publisher(for: .newgitOpenFinderInSelectedRepo)) { notification in
            guard let path = notification.object as? String, path == projectDirectory else { return }
            let homeURL = URL(fileURLWithPath: projectDirectory)
            NSWorkspace.shared.activateFileViewerSelecting([homeURL])
        })
        anyView = AnyView(anyView.onReceive(NotificationCenter.default.publisher(for: .newgitOpenTerminalInSelectedRepo)) { notification in
            guard let path = notification.object as? String, path == projectDirectory else { return }
            openDirectoryInTerminal()
        })
        anyView = AnyView(anyView.onReceive(NotificationCenter.default.publisher(for: .newgitOpenGitHubInSelectedRepo)) { notification in
            guard let path = notification.object as? String, path == projectDirectory else { return }
            openRepositoryInGitHub()
        })

        return anyView
    }

    @ViewBuilder
    private var repositoryContent: some View {
        VStack {
            urgentInsightsBanner()
                .padding([.horizontal, .top])

            HStack {
                VStack {
                    if changedFiles.isEmpty {
                        VStack {
                            Text("It seems like there isn't any changed files. Time to get to work!")
                                .font(.title)
                                .multilineTextAlignment(.center)
                                .padding()
                                .bold()
                            HStack {
                                openMenuView()
                                openTerminalButton()
                                openRepoButton()
                            }
                        }
                    }
                    VStack(alignment: .leading) {
                        if !changedFiles.isEmpty {
                            Text("Changed Files:")
                                .padding()
                                .font(.title)
                                .bold()
                            List(changedFiles, id: \.self) { file in
                                Button(action: {
                                    selectFile(file)
                                }) {
                                    HStack {
                                        Text(file)
                                            .font(.title3)
                                            .foregroundColor(.primary)
                                            .padding(.horizontal)
                                        Spacer()
                                        if selectedFile == file {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button("Add to .gitignore") {
                                        addPathToGitignore(file)
                                    }
                                }
                            }
                            .listStyle(.plain)
                            .frame(minWidth: 240)
                        }
                    }
                }

                if !changedFiles.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading) {
                            Text("Selected File:")
                                .padding()
                                .font(.title)
                                .bold()

                            if let selected = selectedFile {
                                Text(selected)
                                    .padding(.horizontal)
                                    .font(.title3)
                                    .bold()

                                ScrollView {
                                    if selectedFileDiff.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                        Text("Loading diff...")
                                            .italic()
                                            .padding(.horizontal)
                                            .font(.system(.body, design: .monospaced))
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    } else {
                                        LazyVStack(alignment: .leading, spacing: 2) {
                                            ForEach(DiffEditEngine.visibleLines(from: selectedFileDiff)) { line in
                                                diffLineView(line)
                                            }
                                        }
                                        .padding(.horizontal)
                                        .padding(.vertical, 6)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                            } else {
                                Text("Click on a file to select it and see its changes")
                                    .padding(.horizontal)
                                    .font(.title3)
                            }
                        }
                    }
                    Spacer()
                }
            }
        }
        .navigationTitle(repoTitle)
        .accessibilityIdentifier("repo-view-\(repoTitle)")
        .toolbar {
            repoToolbar
        }
    }

    @ToolbarContentBuilder
    private var repoToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .secondaryAction) {
            branchMenu
            actionsMenu
            openMenu
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Push") {
                showPush = true
            }
            .disabled(!canPush)
            .padding(.horizontal)
            .buttonStyle(.borderedProminent)
        }
    }

    private var branchMenu: some View {
        Menu("Branch: \(currentBranch.isEmpty ? "Main" : currentBranch)") {
            ForEach(branches, id: \.self) { branch in
                Button(action: {
                    checkoutBranch(branch)
                }) {
                    HStack {
                        Text(branch)
                        Spacer()
                        if branch == currentBranch {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
            if branches.isEmpty {
                Button("No branches found") { }
            }
            Divider()
            Button("Add Branch...") {
                newBranchName = ""
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    showAddBranchSheet = true
                }
            }
            Button("Delete Branch...") {
                branchToDelete = branches.first(where: { $0 != currentBranch }) ?? ""
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    showDeleteBranchSheet = true
                }
            }
            Button("Merge current into…") {
                mergeTargetBranch = branches.first(where: { $0 != currentBranch }) ?? ""
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    showMergeSheet = true
                }
            }
            Button("Create Pull Request") {
                prTitle = ""
                prBody = ""
                prBaseBranch = branches.first(where: { $0 != currentBranch }) ?? (branches.first ?? "main")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    showPRSheet = true
                }
            }
        }
    }
    // MARK: Actions Menu
    private var actionsMenu: some View {
        Menu("Actions") {
            Button("Pull") { performPull() }
            Button("Push") { showPush = true }
                .disabled(!canPush)
            Button("Stash Changes...") {
                stashMessage = ""
                stashIncludeUntracked = true
                showStashSheet = true
            }
            .disabled(changedFiles.isEmpty)
            Divider()
            Button("Go back to previous commit") {
                confirmAndRevertLatestCommit()
            }
            .help("Create a new commit that reverts the latest commit (HEAD). Requires a clean working tree.")
            Divider()
            Button("Show Insights") {
                showInsightsLink = true
            }
            Button("Show Ignored Files") {
                showIgnoredFilesLink = true
            }
            Button("Edit README") {
                showReadmeEditor = true
            }
            Button("Show Blame Timeline") {
                showBlameTimelineLink = true
            }
            Button("Show Issues") {
                showIssuesLink = true
            }
            Button("Show Pull Requests") {
                showPullRequestsLink = true
            }
            Divider()
            Button("Add New Release") {
                showReleaseLink = true
            }
        }
    }

    private var openMenu: some View {
        Menu("Open") {
            Button("Open workspace in Finder") {
                let homeURL = URL(fileURLWithPath: projectDirectory)
                NSWorkspace.shared.activateFileViewerSelecting([homeURL])
            }
            Divider()
            Button("Open workspace in Xcode") {
                if let xcodeURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.dt.Xcode") {
                    let config = NSWorkspace.OpenConfiguration()
                    config.arguments = [projectDirectory]
                    NSWorkspace.shared.openApplication(at: xcodeURL, configuration: config)
                }
            }
            Button("Open workspace in Visual Studio Code") {
                let vsCodeURL = URL(fileURLWithPath: "/Applications/Visual Studio Code.app")
                let config = NSWorkspace.OpenConfiguration()
                config.arguments = [projectDirectory]
                NSWorkspace.shared.openApplication(at: vsCodeURL, configuration: config)
            }
            Divider()
            Button("Open directory in Terminal") {
                openDirectoryInTerminal()
            }
            Divider()
            Button("Open repository in GitHub") {
                openRepositoryInGitHub()
            }
        }
    }

    private var addBranchSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Create a new branch")
                .font(.headline)
            TextField("Branch name", text: $newBranchName)
                .textFieldStyle(RoundedBorderTextFieldStyle())
            HStack {
                Spacer()
                Button("Cancel") {
                    showAddBranchSheet = false
                }
                Button("Create") {
                    let name = newBranchName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !name.isEmpty else { return }
                    showAddBranchSheet = false
                    createBranch(name)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .frame(minWidth: 420, minHeight: 140)
    }

    private var deleteBranchSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Delete a branch")
                .font(.headline)

            if branches.filter({ $0 != currentBranch }).isEmpty {
                Text("No other branches available to delete.")
                    .foregroundColor(.secondary)
            } else {
                Picker("Branch to delete", selection: $branchToDelete) {
                    ForEach(branches.filter({ $0 != currentBranch }), id: \.self) { b in
                        Text(b).tag(b)
                    }
                }
                .pickerStyle(.menu)
                .onAppear {
                    if branchToDelete.isEmpty {
                        branchToDelete = branches.first(where: { $0 != currentBranch }) ?? ""
                    }
                }
            }

            Text("This will delete the selected local branch. If it has unmerged commits, a force-delete will be attempted.")
                .font(.footnote)
                .foregroundColor(.secondary)

            HStack {
                Spacer()
                Button("Cancel") {
                    showDeleteBranchSheet = false
                }
                Button("Delete") {
                    let toDelete = branchToDelete.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !toDelete.isEmpty else { return }
                    showDeleteBranchSheet = false
                    deleteBranch(toDelete)
                }
                .foregroundColor(.red)
                .keyboardShortcut(.defaultAction)
                .disabled(branches.filter({ $0 != currentBranch }).isEmpty)
            }
        }
        .padding()
        .frame(minWidth: 480, minHeight: 160)
    }

    private var mergeBranchSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Merge current branch into…")
                .font(.headline)

            if branches.filter({ $0 != currentBranch }).isEmpty {
                Text("No other branches available to merge into.")
                    .foregroundColor(.secondary)
            } else {
                Picker("Target branch", selection: $mergeTargetBranch) {
                    ForEach(branches.filter({ $0 != currentBranch }), id: \.self) { b in
                        Text(b).tag(b)
                    }
                }
                .pickerStyle(.menu)
            }

            HStack {
                Spacer()
                Button("Cancel") {
                    showMergeSheet = false
                }
                Button("Merge") {
                    let target = mergeTargetBranch.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !target.isEmpty else { return }
                    showMergeSheet = false
                    mergeCurrentInto(target)
                }
                .disabled(mergeTargetBranch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding()
        .frame(minWidth: 480, minHeight: 160)
    }

    private var pullRequestSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Create Pull Request")
                .font(.headline)

            TextField("PR title", text: $prTitle)
                .textFieldStyle(RoundedBorderTextFieldStyle())

            TextEditor(text: $prBody)
                .frame(height: 120)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.gray.opacity(0.2)))

            Picker("Base branch", selection: $prBaseBranch) {
                ForEach(branches.filter({ $0 != currentBranch }), id: \.self) { b in
                    Text(b).tag(b)
                }
                ForEach(branches, id: \.self) { b in
                    if branches.filter({ $0 != currentBranch }).isEmpty { Text(b).tag(b) }
                }
            }
            .pickerStyle(.menu)

            HStack {
                Spacer()
                Button("Cancel") {
                    showPRSheet = false
                }
                Button("Create PR") {
                    let title = prTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                    let body = prBody.trimmingCharacters(in: .whitespacesAndNewlines)
                    let base = prBaseBranch.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !title.isEmpty, !base.isEmpty else { return }
                    showPRSheet = false
                    createPullRequest(base: base, title: title, body: body)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(prTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || prBaseBranch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding()
        .frame(minWidth: 520, minHeight: 320)
    }

    private var stashSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Stash changes")
                .font(.headline)

            TextField("Message (optional)", text: $stashMessage)
                .textFieldStyle(RoundedBorderTextFieldStyle())

            Toggle("Include untracked files", isOn: $stashIncludeUntracked)

            Text("This stores your current working changes in Git and refreshes the repo view.")
                .font(.footnote)
                .foregroundColor(.secondary)

            HStack {
                Spacer()
                Button("Cancel") {
                    showStashSheet = false
                }
                Button("Stash") {
                    showStashSheet = false
                    performStash(message: stashMessage, includeUntracked: stashIncludeUntracked)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .frame(minWidth: 420, minHeight: 170)
    }
    
    // MARK: - Helpers
    private func shellEscape(_ s: String) -> String {
        // Safely single-quote a string for use in bash -c
        return "'" + s.replacingOccurrences(of: "'", with: "'\\'\''") + "'"
    }
    
    // Try to open the repository page on GitHub if a GitHub remote is configured.
    private func openRepositoryInGitHub() {
        // Attempt to read the origin remote first
        let getOrigin = "cd \(shellEscape(projectDirectory)) && git remote get-url origin"
        print("RepoView.openRepositoryInGitHub: running: \(getOrigin)")
        var res = runCommand(getOrigin)
        var candidate = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
        
        if candidate.isEmpty {
            // Fallback: inspect git remote -v and pick the first URL
            let listRemotes = "cd \(shellEscape(projectDirectory)) && git remote -v"
            print("RepoView.openRepositoryInGitHub: running fallback: \(listRemotes)")
            res = runCommand(listRemotes)
            let lines = res.output.split { $0 == "\n" || $0 == "\r" }.map { String($0) }
            for line in lines {
                // expected format: "origin\t<url> (fetch)" or similar
                let parts = line.split(separator: "\t", maxSplits: 1).map { String($0) }
                if parts.count >= 2 {
                    // take the url portion and trim any trailing " (fetch)" text
                    var urlPart = parts[1]
                    if let paren = urlPart.range(of: " (fetch)") {
                        urlPart = String(urlPart[..<paren.lowerBound])
                    } else if let paren2 = urlPart.range(of: " (push)") {
                        urlPart = String(urlPart[..<paren2.lowerBound])
                    }
                    candidate = urlPart.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !candidate.isEmpty { break }
                }
            }
        }
        
        if candidate.isEmpty {
            showAlert(title: "No remote found", message: "This repository has no configured git remotes.")
            return
        }
        
        if let url = convertGitRemoteToGitHubWebURL(candidate) {
            print("RepoView.openRepositoryInGitHub: opening url: \(url.absoluteString)")
            NSWorkspace.shared.open(url)
        } else {
            showAlert(title: "Not a GitHub remote", message: "The configured remote does not appear to point to GitHub: \(candidate)")
        }
    }

    private func openDirectoryInTerminal() {
        if let terminalURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") {
            let config = NSWorkspace.OpenConfiguration()
            config.arguments = [projectDirectory]
            NSWorkspace.shared.openApplication(at: terminalURL, configuration: config)
        } else if let url = URL(string: "terminal://\(projectDirectory)") {
            NSWorkspace.shared.open(url)
        }
    }
    
    // Confirm with the user and then revert the latest commit (HEAD).
    private func confirmAndRevertLatestCommit() {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = "Revert latest commit?"
            alert.informativeText = "This will create a new commit that undoes the most recent commit (HEAD). This operation requires a clean working tree. Do you want to continue?"
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Revert")
            alert.addButton(withTitle: "Cancel")
            if let window = NSApplication.shared.keyWindow {
                alert.beginSheetModal(for: window) { response in
                    if response == .alertFirstButtonReturn {
                        DispatchQueue.global(qos: .userInitiated).async {
                            revertLatestCommit()
                        }
                    }
                }
            } else {
                if alert.runModal() == .alertFirstButtonReturn {
                    DispatchQueue.global(qos: .userInitiated).async {
                        revertLatestCommit()
                    }
                }
            }
        }
    }

    private func revertLatestCommit() {
        // Verify there is at least one commit
        let headCheck = "cd \(shellEscape(projectDirectory)) && git rev-parse --verify HEAD >/dev/null 2>&1"
        let headRes = runCommand(headCheck)
        if headRes.status != 0 {
            DispatchQueue.main.async {
                showAlert(title: "No commits", message: "Repository has no commits to revert.")
            }
            return
        }

        // Ensure working tree is clean so revert can proceed without leaving conflicts
        let statusCmd = "cd \(shellEscape(projectDirectory)) && git status --porcelain"
        let statusRes = runCommand(statusCmd)
        if !statusRes.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            DispatchQueue.main.async {
                showAlert(title: "Working tree not clean", message: "Please commit or stash your changes before reverting the latest commit.")
            }
            return
        }

        // Perform the revert (non-interactive)
        let revertCmd = "cd \(shellEscape(projectDirectory)) && git revert --no-edit HEAD"
        print("RepoView.revertLatestCommit: running: \(revertCmd)")
        let res = runCommand(revertCmd)
        print("RepoView.revertLatestCommit: exit=\(res.status) output=\(res.output)")
        DispatchQueue.main.async {
            if res.status == 0 {
                showAlert(title: "Revert succeeded", message: "Reverted latest commit.\n\n\(res.output.trimmingCharacters(in: .whitespacesAndNewlines))")
                refreshRepositoryState()
            } else {
                showAlert(title: "Revert failed", message: res.output)
            }
        }
    }
    
    private func convertGitRemoteToGitHubWebURL(_ remote: String) -> URL? {
        var s = remote.trimmingCharacters(in: .whitespacesAndNewlines)
        // Remove .git suffix if present
        if s.hasSuffix(".git") {
            s = String(s.dropLast(4))
        }
        
        // git@github.com:owner/repo  -> https://github.com/owner/repo
        if s.hasPrefix("git@github.com:") {
            let path = String(s.dropFirst("git@github.com:".count))
            return URL(string: "https://github.com/\(path)")
        }
        
        // ssh://git@github.com/owner/repo -> https://github.com/owner/repo
        if s.hasPrefix("ssh://") || s.contains("git@github.com") {
            if let range = s.range(of: "github.com") {
                let after = s[range.upperBound...]
                let path = after.hasPrefix("/") ? String(after) : "/" + String(after)
                return URL(string: "https://github.com\(path)")
            }
        }
        
        // http(s)://...github.com/owner/repo
        if s.contains("github.com") {
            // Ensure scheme
            if s.hasPrefix("http://") || s.hasPrefix("https://") {
                return URL(string: s)
            } else if s.hasPrefix("github.com/") {
                return URL(string: "https://\(s)")
            } else {
                // Unknown but contains github.com
                if let idx = s.range(of: "github.com") {
                    let suffix = s[idx.lowerBound...]
                    let trimmed = suffix.hasPrefix("github.com") ? String(suffix) : String(suffix)
                    if trimmed.hasPrefix("github.com") {
                        return URL(string: "https://\(trimmed)")
                    }
                }
            }
        }
        
        return nil
    }
    
    private func showAlert(title: String, message: String) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = message
            alert.alertStyle = .informational
            alert.addButton(withTitle: "OK")
            if let window = NSApplication.shared.keyWindow {
                alert.beginSheetModal(for: window, completionHandler: nil)
            } else {
                alert.runModal()
            }
        }
    }

    private func showChoiceAlert(
        title: String,
        message: String,
        primaryButtonTitle: String,
        secondaryButtonTitle: String = "Not Now",
        primaryAction: @escaping () -> Void
    ) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = message
            alert.alertStyle = .informational
            alert.addButton(withTitle: primaryButtonTitle)
            alert.addButton(withTitle: secondaryButtonTitle)

            let handleResponse: (NSApplication.ModalResponse) -> Void = { response in
                if response == .alertFirstButtonReturn {
                    primaryAction()
                }
            }

            if let window = NSApplication.shared.keyWindow {
                alert.beginSheetModal(for: window, completionHandler: handleResponse)
            } else {
                let response = alert.runModal()
                handleResponse(response)
            }
        }
    }
    
    private func loadChangedFiles() {
        // Use `git status --porcelain` to capture staged, unstaged and untracked files.
        let cmd = "cd \(shellEscape(projectDirectory)) && git status --porcelain"
        print("RepoView.loadChangedFiles: running: \(cmd)")
        let res = runCommand(cmd)
        let out = res.output
        print("RepoView.loadChangedFiles: exit=\(res.status) output=\(out)")
        
        // Parse porcelain output lines like: "XY <path>". For renames the format can contain "->".
        var parsedFiles: [String] = []
        let lines = out.split { $0 == "\n" || $0 == "\r" }.map { String($0) }
        for line in lines {
            // Don't trim leading whitespace here: git porcelain uses fixed columns for status
            // Keep leading spaces so we can drop the exact first 3 chars (two status cols + space)
            let raw = line.trimmingCharacters(in: .newlines)
            if raw.isEmpty { continue }
            // porcelain: first two chars are status, then a space, then path (or old -> new for renames)
            var pathPortion: String
            if raw.count >= 3 {
                let idx2 = raw.index(raw.startIndex, offsetBy: 2)
                if raw[idx2] == " " {
                    // Expected format: two status chars + space
                    pathPortion = String(raw[raw.index(idx2, offsetBy: 1)...]).trimmingCharacters(in: .whitespaces)
                } else {
                    // Fallback for odd lines: preserve filename by starting at first non-space char
                    if let firstNonSpace = raw.firstIndex(where: { $0 != " " && $0 != "\t" }) {
                        pathPortion = String(raw[firstNonSpace...]).trimmingCharacters(in: .whitespaces)
                    } else {
                        continue
                    }
                }
            } else {
                // Very short lines: fallback to first non-space
                if let firstNonSpace = raw.firstIndex(where: { $0 != " " && $0 != "\t" }) {
                    pathPortion = String(raw[firstNonSpace...]).trimmingCharacters(in: .whitespaces)
                } else {
                    continue
                }
            }
            if pathPortion.contains(" -> ") {
                // For renames, take the destination path (after ->)
                if let arrowRange = pathPortion.range(of: " -> ") {
                    pathPortion = String(pathPortion[arrowRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                }
            }
            if !pathPortion.isEmpty {
                parsedFiles.append(pathPortion)
            }
        }

        parsedFiles = parsedFiles.filter { !pathMatchesGitIgnore($0) }
        
        // Cache raw output and update state on main thread
        DispatchQueue.main.async {
            self.changedFilesFallbackOutput = out
            // Deduplicate while preserving order
            var seen = Set<String>()
            self.changedFiles = parsedFiles.filter { f in
                if seen.contains(f) { return false }
                seen.insert(f)
                return true
            }
            // Ensure the Push button updates quickly when we discover local changes
            self.canPush = !self.changedFiles.isEmpty
        }
    }

    private func pathMatchesGitIgnore(_ path: String) -> Bool {
        let cmd = "cd \(shellEscape(projectDirectory)) && git check-ignore --quiet --no-index -- \(shellEscape(path))"
        return runCommand(cmd).status == 0
    }

    private func addPathToGitignore(_ path: String) {
        let trimmedPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPath.isEmpty else { return }

        let gitignoreURL = URL(fileURLWithPath: projectDirectory).appendingPathComponent(".gitignore")

        do {
            let existingContents: String
            if FileManager.default.fileExists(atPath: gitignoreURL.path) {
                existingContents = try String(contentsOf: gitignoreURL, encoding: .utf8)
            } else {
                existingContents = ""
            }

            let existingEntries = Set(
                existingContents
                    .components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
            )

            if existingEntries.contains(trimmedPath) {
                showAlert(title: "Already ignored", message: "\(trimmedPath) is already in .gitignore.")
                return
            }

            var updatedContents = existingContents
            if !updatedContents.isEmpty, !updatedContents.hasSuffix("\n") {
                updatedContents += "\n"
            }
            updatedContents += trimmedPath + "\n"

            try updatedContents.write(to: gitignoreURL, atomically: true, encoding: .utf8)

            DispatchQueue.global(qos: .userInitiated).async {
                loadChangedFiles()
            }
            showAlert(title: "Added to .gitignore", message: "\(trimmedPath) was added to .gitignore.")
        } catch {
            showAlert(title: "Could not update .gitignore", message: error.localizedDescription)
        }
    }
    
    private func loadBranches() {
        // Load local branches and current branch
        let listCmd = "cd \(shellEscape(projectDirectory)) && git branch --format=\"%(refname:short)\""
        print("RepoView.loadBranches: running: \(listCmd)")
        let listRes = runCommand(listCmd)
        let listOut = listRes.output
        print("RepoView.loadBranches: exit=\(listRes.status) output=\(listOut)")
        let listLines = listOut.split { $0 == "\n" || $0 == "\r" }.map { String($0) }
        DispatchQueue.main.async {
            self.branches = listLines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        let currentCmd = "cd \(shellEscape(projectDirectory)) && git rev-parse --abbrev-ref HEAD"
        let currentRes = runCommand(currentCmd)
        let currentOut = currentRes.output.trimmingCharacters(in: .whitespacesAndNewlines)
        print("RepoView.loadBranches: current exit=\(currentRes.status) output=\(currentOut)")
        DispatchQueue.main.async {
            if !currentOut.isEmpty {
                self.currentBranch = currentOut
            } else if self.branches.count > 0 {
                self.currentBranch = self.branches[0]
            }
            // After we've set the current branch, reconcile push availability
            DispatchQueue.global(qos: .utility).async {
                updatePushAvailability()
            }
        }
    }
    
    private func checkoutBranch(_ branch: String) {
        let cmd = "cd \(shellEscape(projectDirectory)) && git checkout \(shellEscape(branch))"
        print("RepoView.checkoutBranch: running: \(cmd)")
        let res = runCommand(cmd)
        print("RepoView.checkoutBranch: exit=\(res.status) output=\(res.output)")
        // Refresh branch list and changed files after checkout
        loadBranches()
        loadChangedFiles()
    }
    
    private func selectFile(_ file: String) {
        selectedFile = file
        loadDiff(for: file)
    }
    
    private func loadDiff(for file: String) {
        // Try to show the most helpful diff for the file:
        // 1) Changes against HEAD (includes staged + unstaged differences)
        // 2) If empty, try staged diff explicitly
        // 3) If still empty and file is untracked, show the file contents
        let escapedFile = shellEscape(file)
        let baseCmd = "cd \(shellEscape(projectDirectory)) && git --no-pager"
        
        let diffHeadCmd = "\(baseCmd) diff HEAD -- \(escapedFile)"
        print("RepoView.loadDiff: running: \(diffHeadCmd)")
        let resHead = runCommand(diffHeadCmd)
        print("RepoView.loadDiff: headDiff exit=\(resHead.status) outputLength=\(resHead.output.count)")
        
        var finalOutput = resHead.output
        
        if finalOutput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // Try staged diff explicitly
            let stagedCmd = "\(baseCmd) diff --staged -- \(escapedFile)"
            print("RepoView.loadDiff: running staged: \(stagedCmd)")
            let resStaged = runCommand(stagedCmd)
            print("RepoView.loadDiff: stagedDiff exit=\(resStaged.status) outputLength=\(resStaged.output.count)")
            if !resStaged.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                finalOutput = resStaged.output
            } else {
                // Check if file is untracked; if so, show its contents
                let untrackedCmd = "cd \(shellEscape(projectDirectory)) && git ls-files --others --exclude-standard -- \(escapedFile)"
                print("RepoView.loadDiff: checking untracked: \(untrackedCmd)")
                let resUntracked = runCommand(untrackedCmd)
                let isUntracked = !resUntracked.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                print("RepoView.loadDiff: untracked exit=\(resUntracked.status) isUntracked=\(isUntracked)")
                if isUntracked {
                    // Show file contents as a preview for the new file
                    let catCmd = "cd \(shellEscape(projectDirectory)) && cat \(escapedFile)"
                    print("RepoView.loadDiff: running cat for untracked file: \(catCmd)")
                    let resCat = runCommand(catCmd)
                    if !resCat.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        finalOutput = DiffEditEngine.unifiedDiffForNewFile(path: file, contents: resCat.output)
                    } else {
                        finalOutput = "(New file) No readable contents or file is binary."
                    }
                } else {
                    finalOutput = "No diff available for this file. It may be unchanged in the working tree, or the changes are binary. Try checking staged changes."
                }
            }
        }
        
        DispatchQueue.main.async {
            self.selectedFileDiff = finalOutput
        }
    }
    
    /// Perform a git pull and refresh UI state afterwards.
    private func performPull() {
        DispatchQueue.global(qos: .userInitiated).async {
            let pullCmd = "cd \(shellEscape(projectDirectory)) && git pull --no-rebase"
            print("RepoView.performPull: running: \(pullCmd)")
            let res = runCommand(pullCmd)
            print("RepoView.performPull: exit=\(res.status) output=\(res.output)")
            
            // Refresh local state
            self.refreshRepositoryState()
            
            DispatchQueue.main.async {
                let msg = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
                if res.status == 0 {
                    self.showAlert(title: "Pull completed", message: msg.isEmpty ? "Pulled changes successfully." : msg)
                } else {
                    self.showAlert(title: "Pull failed", message: msg.isEmpty ? "git pull returned an error." : msg)
                }
            }
        }
    }

    private func pushCurrentBranch() {
        DispatchQueue.global(qos: .userInitiated).async {
            let branch = currentBranch.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !branch.isEmpty else {
                showAlert(title: "Push failed", message: "Newgit couldn't tell which branch is currently checked out.")
                return
            }

            let escapedDirectory = shellEscape(projectDirectory)
            let upstreamCheckCmd = "cd \(escapedDirectory) && git rev-parse --abbrev-ref --symbolic-full-name @{u} 2>/dev/null"
            let upstreamCheckRes = runCommand(upstreamCheckCmd)

            let pushCmd: String
            if upstreamCheckRes.status == 0 {
                pushCmd = "cd \(escapedDirectory) && git push"
            } else {
                pushCmd = "cd \(escapedDirectory) && git push --set-upstream origin \(shellEscape(branch))"
            }

            print("RepoView.pushCurrentBranch: running: \(pushCmd)")
            let pushRes = runCommand(pushCmd)
            print("RepoView.pushCurrentBranch: exit=\(pushRes.status) output=\(pushRes.output)")

            refreshRepositoryState()

            DispatchQueue.main.async {
                let output = pushRes.output.trimmingCharacters(in: .whitespacesAndNewlines)
                if pushRes.status == 0 {
                    showAlert(
                        title: "Published to GitHub",
                        message: output.isEmpty
                            ? "\(branch) was pushed successfully."
                            : "\(branch) was pushed successfully.\n\n\(output)"
                    )
                } else {
                    showAlert(
                        title: "Push failed",
                        message: output.isEmpty
                            ? "Newgit couldn't push \(branch) right now."
                            : output
                    )
                }
            }
        }
    }

    private func loadRepoStatus() {
        DispatchQueue.main.async {
            self.isLoadingRepoStatus = true
        }

        let snapshot = RepoStatusEngine.load(projectDirectory: projectDirectory)
        DispatchQueue.main.async {
            self.repoStatus = snapshot
            self.isLoadingRepoStatus = false
        }
    }
    
    private func performStash(message: String, includeUntracked: Bool) {
        DispatchQueue.global(qos: .userInitiated).async {
            let statusCmd = "cd \(shellEscape(projectDirectory)) && git status --porcelain"
            let statusRes = runCommand(statusCmd)
            if statusRes.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                DispatchQueue.main.async {
                    showAlert(title: "Nothing to stash", message: "There are no local changes to stash right now.")
                }
                return
            }
            
            var stashCmd = "cd \(shellEscape(projectDirectory)) && git stash push"
            if includeUntracked {
                stashCmd += " --include-untracked"
            }
            let trimmedMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedMessage.isEmpty {
                stashCmd += " -m \(shellEscape(trimmedMessage))"
            }
            
            print("RepoView.performStash: running: \(stashCmd)")
            let res = runCommand(stashCmd)
            print("RepoView.performStash: exit=\(res.status) output=\(res.output)")
            
            refreshRepositoryState()
            
            DispatchQueue.main.async {
                let output = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
                if res.status == 0 {
                    showAlert(title: "Stash created", message: output.isEmpty ? "Your local changes were stashed." : output)
                } else {
                    showAlert(title: "Stash failed", message: output.isEmpty ? "git stash returned an error." : output)
                }
            }
        }
    }

    // Run an immediate refresh in the background and schedule follow-up refreshes
    // to handle any timing races with git or other processes.
    private func refreshRepositoryState() {
        DispatchQueue.global(qos: .userInitiated).async {
            loadChangedFiles()
            loadBranches()
            loadRepoStatus()
        }
        
        // Retry after a short delay to handle async state changes on disk or background hooks
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1.0) {
            loadChangedFiles()
            loadBranches()
            loadRepoStatus()
        }
        
        // One more retry slightly later
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3.0) {
            loadChangedFiles()
            loadBranches()
            loadRepoStatus()
        }
    }
    
    // MARK: - Branch action helpers
    private func createBranch(_ branch: String) {
        DispatchQueue.global(qos: .userInitiated).async {
            let cmd = "cd \(shellEscape(projectDirectory)) && git checkout -b \(shellEscape(branch))"
            print("RepoView.createBranch: running: \(cmd)")
            let res = runCommand(cmd)
            print("RepoView.createBranch: exit=\(res.status) output=\(res.output)")
            DispatchQueue.main.async {
                if res.status == 0 {
                    loadBranches()
                    currentBranch = branch
                    
                    // Automatically publish the created branch (push + set upstream) in background.
                    // ensureUpstreamForCurrentBranch will show success/failure alerts as needed.
                    DispatchQueue.global(qos: .userInitiated).async {
                        _ = ensureUpstreamForCurrentBranch()
                    }
                } else {
                    showAlert(title: "Create branch failed", message: res.output)
                }
            }
        }
    }
    
    private func deleteBranch(_ branch: String) {
        let b = branch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !b.isEmpty else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            // Attempt safe delete first (-d)
            let safeCmd = "cd \(shellEscape(projectDirectory)) && git branch -d \(shellEscape(b))"
            print("RepoView.deleteBranch: running: \(safeCmd)")
            let safeRes = runCommand(safeCmd)
            print("RepoView.deleteBranch: safe exit=\(safeRes.status) output=\(safeRes.output)")
            if safeRes.status == 0 {
                DispatchQueue.main.async {
                    showAlert(title: "Branch deleted", message: "Deleted branch \(b)")
                    refreshRepositoryState()
                }
                return
            }

            // Safe delete failed; try force delete (-D)
            let forceCmd = "cd \(shellEscape(projectDirectory)) && git branch -D \(shellEscape(b))"
            print("RepoView.deleteBranch: attempting force delete: \(forceCmd)")
            let forceRes = runCommand(forceCmd)
            print("RepoView.deleteBranch: force exit=\(forceRes.status) output=\(forceRes.output)")
            DispatchQueue.main.async {
                if forceRes.status == 0 {
                    showAlert(title: "Branch deleted", message: "Force-deleted branch \(b)")
                    refreshRepositoryState()
                } else {
                    showAlert(title: "Delete failed", message: "Could not delete branch \(b).\n\nOutput:\n\(safeRes.output)\n\(forceRes.output)")
                }
            }
        }
    }
    
    private func mergeCurrentInto(_ target: String) {
        DispatchQueue.global(qos: .userInitiated).async {
            // Checkout the target and merge current branch into it
            let cmd = "cd \(shellEscape(projectDirectory)) && git checkout \(shellEscape(target)) && git merge --no-ff \(shellEscape(currentBranch)) -m \"Merge branch '\(currentBranch)' into \(target)\""
            print("RepoView.mergeCurrentInto: running: \(cmd)")
            let res = runCommand(cmd)
            print("RepoView.mergeCurrentInto: exit=\(res.status) output=\(res.output)")
            DispatchQueue.main.async {
                if res.status == 0 {
                    loadBranches()
                    loadChangedFiles()
                    let snapshot = RepoStatusEngine.load(projectDirectory: projectDirectory)
                    if snapshot.aheadCount > 0 && snapshot.behindCount == 0 && !snapshot.hasConflicts {
                        let commitLabel = snapshot.aheadCount == 1 ? "commit" : "commits"
                        showChoiceAlert(
                            title: "Merge completed",
                            message: "\(snapshot.currentBranch) now has \(snapshot.aheadCount) local \(commitLabel) ready to publish. Nothing is broken. Push now to send this merge to GitHub?",
                            primaryButtonTitle: "Push Now"
                        ) {
                            pushCurrentBranch()
                        }
                    } else {
                        let msg = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
                        showAlert(
                            title: "Merge completed",
                            message: msg.isEmpty ? "The merge finished successfully." : msg
                        )
                    }
                } else {
                    showAlert(title: "Merge failed", message: res.output)
                }
            }
        }
    }
    
    private func createPullRequest(base: String, title: String, body: String) {
        DispatchQueue.global(qos: .userInitiated).async {
            // Ensure the branch exists remotely (set upstream) before creating a PR
            if !ensureUpstreamForCurrentBranch() {
                // ensureUpstreamForCurrentBranch will show alerts on failure
                return
            }
            
            let args = ["pr", "create", "--title", title, "--body", body, "--base", base, "--head", currentBranch]
            print("RepoView.createPullRequest: running gh \(args)")
            let res = runGHCommand(args, currentDirectory: projectDirectory)
            print("RepoView.createPullRequest: exit=\(res.status) output=\(res.output)")
            DispatchQueue.main.async {
                if res.status == 0 {
                    showAlert(title: "Pull request created", message: res.output.trimmingCharacters(in: .whitespacesAndNewlines))
                } else {
                    showAlert(title: "gh pr create failed", message: res.output)
                }
            }
        }
    }
    
    /// Ensure the current branch has an upstream on origin. If not, attempt to push and set upstream.
    /// Returns true on success (upstream exists or was created), false otherwise.
    private func ensureUpstreamForCurrentBranch() -> Bool {
        // Check for an upstream tracking branch
        let checkCmd = "cd \(shellEscape(projectDirectory)) && git rev-parse --abbrev-ref --symbolic-full-name @{u} 2>/dev/null"
        print("RepoView.ensureUpstream: running: \(checkCmd)")
        let checkRes = runCommand(checkCmd)
        if checkRes.status == 0 {
            print("RepoView.ensureUpstream: upstream exists: \(checkRes.output)")
            return true
        }
        
        // No upstream — attempt to push and set upstream
        let pushCmd = "cd \(shellEscape(projectDirectory)) && git push --set-upstream origin \(shellEscape(currentBranch))"
        print("RepoView.ensureUpstream: attempting push: \(pushCmd)")
        let pushRes = runCommand(pushCmd)
        print("RepoView.ensureUpstream: push exit=\(pushRes.status) output=\(pushRes.output)")
        
        if pushRes.status == 0 {
            DispatchQueue.main.async {
                showAlert(title: "Branch pushed", message: "Pushed and set upstream for branch \(currentBranch)")
            }
            // Refresh branches/remote status
            refreshRepositoryState()
            return true
        } else {
            DispatchQueue.main.async {
                showAlert(title: "Push failed", message: "Failed to push branch \(currentBranch) to origin:\n\(pushRes.output)")
            }
            return false
        }
    }
    
    private func updatePushAvailability() {
        // Fast path: if our UI already knows about changed files, enable push immediately
        if !changedFiles.isEmpty {
            DispatchQueue.main.async {
                self.canPush = true
                print("RepoView.updatePushAvailability: fast-path canPush=true (changedFiles non-empty)")
            }
            return
        }
        
        // 1) Check for working-tree changes (staged, unstaged, untracked)
        let statusCmd = "cd \(shellEscape(projectDirectory)) && git status --porcelain"
        print("RepoView.updatePushAvailability: running: \(statusCmd)")
        let statusRes = runCommand(statusCmd)
        let hasWorkingChanges = !statusRes.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        
        // 2) Check if upstream exists for current branch
        let upstreamCheckCmd = "cd \(shellEscape(projectDirectory)) && git rev-parse --abbrev-ref --symbolic-full-name @{u} 2>/dev/null"
        let upRes = runCommand(upstreamCheckCmd)
        let upstreamMissing = upRes.status != 0
        
        // 3) If upstream exists, check ahead count using rev-list --left-right
        var aheadCount = 0
        if !upstreamMissing {
            let revListCmd = "cd \(shellEscape(projectDirectory)) && git rev-list --count --left-right @{u}...HEAD 2>/dev/null"
            print("RepoView.updatePushAvailability: running: \(revListCmd)")
            let revRes = runCommand(revListCmd)
            if revRes.status == 0 {
                // Output is like: "<behind>\t<ahead>" or two numbers separated by whitespace
                let trimmed = revRes.output.trimmingCharacters(in: .whitespacesAndNewlines)
                let parts = trimmed.components(separatedBy: CharacterSet.whitespacesAndNewlines).filter { !$0.isEmpty }
                if parts.count >= 2, let ahead = Int(parts.last ?? "0") {
                    aheadCount = ahead
                } else if parts.count == 1, let single = Int(parts[0]) {
                    // In some git versions it may return a single number (treat as ahead)
                    aheadCount = single
                }
            } else {
                print("RepoView.updatePushAvailability: rev-list failed: \(revRes.output)")
            }
        }
        
        // Decide push availability: allow push if working changes exist (so user can commit/push),
        // or we have commits ahead, or there's no upstream so a push can set upstream.
        let shouldEnable = hasWorkingChanges || aheadCount > 0 || upstreamMissing
        DispatchQueue.main.async {
            self.canPush = shouldEnable
            print("RepoView.updatePushAvailability: canPush=\(self.canPush) (workingChanges=\(hasWorkingChanges) ahead=\(aheadCount) upstreamMissing=\(upstreamMissing))")
        }
    }
    
    // MARK: - Small view helpers to reduce expression complexity
    private func openMenuView() -> some View {
        Group {
            if #available(macOS 26.0, *) {
                Menu("Open") {
                    Button("Open workspace in Finder") {
                        let homeURL = URL(fileURLWithPath: projectDirectory)
                        NSWorkspace.shared.activateFileViewerSelecting([homeURL])
                    }
                    Button("Open workspace in Xcode") {
                        if let xcodeURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.dt.Xcode") {
                            let config = NSWorkspace.OpenConfiguration()
                            config.arguments = [projectDirectory]
                            NSWorkspace.shared.openApplication(at: xcodeURL, configuration: config)
                        }
                    }
                    Button("Open workspace in Visual Studio Code") {
                        let vsCodeURL = URL(fileURLWithPath: "/Applications/Visual Studio Code.app")
                        let config = NSWorkspace.OpenConfiguration()
                        config.arguments = [projectDirectory]
                        NSWorkspace.shared.openApplication(at: vsCodeURL, configuration: config)
                    }
                }
                .padding()
                .glassEffect()
                .buttonStyle(.borderless)
            } else {
                Menu("Open") {
                    Button("Open workspace in Finder") {
                        let homeURL = URL(fileURLWithPath: projectDirectory)
                        NSWorkspace.shared.activateFileViewerSelecting([homeURL])
                    }
                    Button("Open workspace in Xcode") {
                        if let xcodeURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.dt.Xcode") {
                            let config = NSWorkspace.OpenConfiguration()
                            config.arguments = [projectDirectory]
                            NSWorkspace.shared.openApplication(at: xcodeURL, configuration: config)
                        }
                    }
                    Button("Open workspace in Visual Studio Code") {
                        let vsCodeURL = URL(fileURLWithPath: "/Applications/Visual Studio Code.app")
                        let config = NSWorkspace.OpenConfiguration()
                        config.arguments = [projectDirectory]
                        NSWorkspace.shared.openApplication(at: vsCodeURL, configuration: config)
                    }
                }
                .padding()
                .buttonStyle(.borderless)
            }
        }
    }
    
    private func openTerminalButton() -> some View {
        Group {
            if #available(macOS 26.0, *) {
                Button("Open directory in Terminal") {
                    if let terminalURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") {
                        let config = NSWorkspace.OpenConfiguration()
                        config.arguments = [projectDirectory]
                        NSWorkspace.shared.openApplication(at: terminalURL, configuration: config)
                    } else {
                        let url = URL(string: "terminal://\(projectDirectory)")!
                        NSWorkspace.shared.open(url)
                    }
                }
                .padding()
                .buttonStyle(.borderless)
                .glassEffect()
            } else {
                Button("Open directory in Terminal") {
                    if let terminalURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") {
                        let config = NSWorkspace.OpenConfiguration()
                        config.arguments = [projectDirectory]
                        NSWorkspace.shared.openApplication(at: terminalURL, configuration: config)
                    } else {
                        let url = URL(string: "terminal://\(projectDirectory)")!
                        NSWorkspace.shared.open(url)
                    }
                }
                .padding()
                .buttonStyle(.borderless)
            }
        }
    }
    
    private func openRepoButton() -> some View {
        Group {
            if #available(macOS 26.0, *) {
                Button("Open repository in GitHub") {
                    openRepositoryInGitHub()
                }
                .padding()
                .buttonStyle(.borderless)
                .glassEffect()
            } else {
                Button("Open repository in GitHub") {
                    openRepositoryInGitHub()
                }
                .padding()
                .buttonStyle(.borderless)
            }
        }
    }

    @ViewBuilder
    private func urgentInsightsBanner() -> some View {
        if let repoStatus, shouldShowInlineInsights(for: repoStatus) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Insights")
                            .font(.headline)
                    }

                    Spacer()

                    Button("Open Insights") {
                        showInsightsLink = true
                    }
                }

                ForEach(highPriorityInsights(for: repoStatus)) { insight in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: iconName(for: insight.severity))
                            .foregroundStyle(color(for: insight.severity))
                            .frame(width: 18)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(insight.title)
                                .font(.subheadline)
                                .bold()
                            Text(insight.detail)
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }

                        Spacer(minLength: 12)

                        if shouldShowPullButton(for: insight, status: repoStatus) {
                            Button("Pull") {
                                performPull()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        } else if shouldShowPushButton(for: insight, status: repoStatus) {
                            Button("Push Now") {
                                pushCurrentBranch()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                    }
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    @ViewBuilder
    private func insightsDestinationView() -> some View {
        repoInsightsView()
            .navigationTitle("Insights")
            .toolbar {
                ToolbarItem(placement: .automatic) {
                    if isLoadingRepoStatus {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Button {
                            DispatchQueue.global(qos: .userInitiated).async {
                                loadRepoStatus()
                            }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .help("Refresh repo insights")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    if let pr = repoStatus?.associatedPullRequest,
                       let url = URL(string: pr.url),
                       !pr.url.isEmpty {
                        Button("Open PR #\(pr.number)") {
                            NSWorkspace.shared.open(url)
                        }
                        .help("Open pull request #\(pr.number)")
                    }
                }
            }
    }

    @ViewBuilder
    private func repoInsightsView() -> some View {
        if let repoStatus {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(repoStatus.insights) { insight in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: iconName(for: insight.severity))
                                .foregroundStyle(color(for: insight.severity))
                                .frame(width: 18)
                            
                            VStack(alignment: .leading, spacing: 2) {
                                Text(insight.title)
                                    .font(.subheadline)
                                    .bold()
                                Text(insight.detail)
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            }

                            Spacer(minLength: 12)

                            if shouldShowPullButton(for: insight, status: repoStatus) {
                                Button("Pull") {
                                    performPull()
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            } else if shouldShowPushButton(for: insight, status: repoStatus) {
                                Button("Push Now") {
                                    pushCurrentBranch()
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }
                        }
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else if isLoadingRepoStatus {
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text("Checking repo insights...")
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
    }

    private func iconName(for severity: RepoInsight.Severity) -> String {
        switch severity {
        case .info:
            return "lightbulb"
        case .warning:
            return "exclamationmark.triangle"
        case .critical:
            return "xmark.octagon"
        }
    }

    private func color(for severity: RepoInsight.Severity) -> Color {
        switch severity {
        case .info:
            return .blue
        case .warning:
            return .orange
        case .critical:
            return .red
        }
    }

    private func diffLineView(_ line: DiffEditLine) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(line.marker)
                .font(.system(.body, design: .monospaced))
                .fontWeight(.semibold)
                .foregroundStyle(diffLineForeground(for: line.kind))
                .frame(width: 18, alignment: .center)

            Text(line.text.isEmpty ? " " : line.text)
                .font(.system(.body, design: .monospaced))
                .foregroundStyle(diffLineForeground(for: line.kind))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(diffLineBackground(for: line.kind))
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private func diffLineBackground(for kind: DiffEditLine.Kind) -> Color {
        switch kind {
        case .addition:
            return Color.green.opacity(0.18)
        case .deletion:
            return Color.red.opacity(0.18)
        case .hunkHeader:
            return Color.accentColor.opacity(0.12)
        default:
            return Color.clear
        }
    }

    private func diffLineForeground(for kind: DiffEditLine.Kind) -> Color {
        switch kind {
        case .addition:
            return .green
        case .deletion:
            return .red
        case .metadata:
            return .secondary
        case .hunkHeader:
            return .accentColor
        default:
            return .primary
        }
    }

    private func repoStatusMetadata(_ status: RepoStatusSnapshot) -> String {
        var metadata: [String] = []
        metadata.append("Branch: \(status.currentBranch)")
        if let upstream = status.upstreamBranch {
            metadata.append("Upstream: \(upstream)")
        } else if !status.isDetachedHead {
            metadata.append("Upstream: none")
        }
        if status.stashCount > 0 {
            metadata.append("Stashes: \(status.stashCount)")
        }
        return metadata.joined(separator: " • ")
    }

    private func highPriorityInsights(for status: RepoStatusSnapshot) -> [RepoInsight] {
        let criticalInsights = status.insights.filter { $0.severity == .critical }
        let remoteChangeInsights = status.insights.filter { $0.title == "Remote has new commits" }
        let publishInsights = status.insights.filter { shouldShowPushButton(for: $0, status: status) }
        if status.branchLooksDeletedAfterPR {
            let branchInsights = status.insights.filter { $0.title == "Branch may have been deleted by a PR" }
            return deduplicatedInsights(criticalInsights + branchInsights + remoteChangeInsights + publishInsights)
        }
        return deduplicatedInsights(criticalInsights + remoteChangeInsights + publishInsights)
    }

    private func shouldShowInlineInsights(for status: RepoStatusSnapshot) -> Bool {
        !highPriorityInsights(for: status).isEmpty
    }

    private func shouldShowPullButton(for insight: RepoInsight, status: RepoStatusSnapshot) -> Bool {
        insight.title == "Remote has new commits" && status.behindCount > 0
    }

    private func shouldShowPushButton(for insight: RepoInsight, status: RepoStatusSnapshot) -> Bool {
        if status.hasConflicts || status.behindCount > 0 || status.isDetachedHead {
            return false
        }

        if insight.title == "Ready to publish" && status.aheadCount > 0 {
            return true
        }

        if insight.title == "Branch is local only" || insight.title == "Branch is not tracking remote" {
            return true
        }

        return false
    }

    private func deduplicatedInsights(_ insights: [RepoInsight]) -> [RepoInsight] {
        var seen: Set<String> = []
        return insights.filter { insight in
            let key = "\(insight.severity.rawValue)|\(insight.title)|\(insight.detail)"
            if seen.contains(key) {
                return false
            }
            seen.insert(key)
            return true
        }
    }
}
