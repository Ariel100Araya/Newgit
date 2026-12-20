//
//  CloneRepoView.swift
//  Newgit
//
//  Created by Ariel Araya-Madrigal on 12/6/25.
//

import SwiftUI
import SwiftData
#if os(macOS)
import AppKit
#endif

struct CloneRepoView: View {
    @State private var projectTitle: String = ""
    @State private var projectDirectory: String = ""
    @State private var projectLink: String = ""
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var savedRepos: [SavedRepo]
    @State private var showSaveAlert: Bool = false
    @State private var saveMessage: String = ""

    // GH repo list state
    struct GHRepo: Codable, Identifiable, Equatable {
        var id: String { name }
        let name: String
        let sshUrl: String
        let url: String // e.g. https://github.com/owner/repo
    }
    @State private var ghRepos: [GHRepo] = []
    @State private var selectedGHRepo: GHRepo? = nil
    @State private var searchText: String = ""
    @State private var useHTTPS: Bool = true
    @State private var ghAuthMessage: String = ""
    @State private var showGHAuthAlert: Bool = false

    // Cloning state
    @State private var isCloning: Bool = false
    @State private var cloningOutput: String = ""
    @State private var showCloneAlert: Bool = false
    @State private var cloneMessage: String = ""

    private var filteredGHRepos: [GHRepo] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ghRepos }
        return ghRepos.filter { repo in
            repo.name.localizedCaseInsensitiveContains(trimmed) ||
            repo.url.localizedCaseInsensitiveContains(trimmed) ||
            repo.sshUrl.localizedCaseInsensitiveContains(trimmed)
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            reposPane
                .frame(minWidth: 250, idealWidth: 290, maxWidth: 330)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(Color.primary.opacity(0.02))

            Divider()

            detailsPane
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: 780, idealWidth: 860, minHeight: 440, idealHeight: 500)
        .navigationTitle("Add Repository")
        .accessibilityIdentifier("clone-repo-screen")
        .alert(saveMessage, isPresented: $showSaveAlert) {
            Button("OK", role: .cancel) {}
        }
        .alert(cloneMessage, isPresented: $showCloneAlert) {
            Button("OK", role: .cancel) {}
        }
        .onAppear {
            loadGHRepos()
        }
    }

    // MARK: - Panes

    private var reposPane: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Repositories")
                    .font(.headline)

                if !ghRepos.isEmpty {
                    let countText = searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? "\(ghRepos.count)"
                        : "\(filteredGHRepos.count) of \(ghRepos.count)"
                    Text(countText)
                        .font(.caption2)
                        .fontWeight(.medium)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.12), in: Capsule())
                }

                Spacer()

                Button {
                    loadGHRepos()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Refresh GitHub repositories")
                .accessibilityLabel("Refresh")
            }
            .padding(.horizontal, 14)
            .padding(.top, 16)

            repoSearchField
                .padding(.horizontal, 14)

            Divider()

            if filteredGHRepos.isEmpty {
                emptyReposView
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(filteredGHRepos) { repo in
                            repoRow(repo)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                }
            }
        }
    }

    private var repoSearchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .font(.caption)
            TextField("Search repositories…", text: $searchText)
                .textFieldStyle(.plain)
                .accessibilityIdentifier("clone-repo-search-field")
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.primary.opacity(0.1), lineWidth: 1)
        )
    }

    private var emptyReposView: some View {
        VStack(spacing: 8) {
            Image(systemName: ghRepos.isEmpty ? "tray" : "magnifyingglass")
                .font(.title3)
                .foregroundStyle(.tertiary)
            Text(
                ghRepos.isEmpty
                    ? "No GitHub repos found. Make sure 'gh' is installed and authenticated."
                    : "No repositories match \"\(searchText)\""
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            if !searchText.isEmpty {
                Button("Clear Search") {
                    searchText = ""
                }
                .buttonStyle(.link)
                .font(.caption)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .padding(.horizontal, 10)
    }

    private func repoRow(_ repo: GHRepo) -> some View {
        let isSelected = selectedGHRepo == repo
        return Button {
            selectGHRepo(repo)
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(repo.name)
                        .font(.body)
                        .fontWeight(isSelected ? .semibold : .regular)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(repo.url)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 4)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? Color.accentColor.opacity(0.14) : Color.clear,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var detailsPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Clone Repository")
                            .font(.title2)
                            .bold()
                        Text("Select a GitHub repo or paste a clone link")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Enter a project directory")
                            .font(.headline)
                        HStack(spacing: 8) {
                            TextField("Project Directory", text: $projectDirectory)
                                .textFieldStyle(.roundedBorder)
                                Button("Browse") {
                                    browseForDirectory()
                                }
                            // I added this button a year ago, knowing what it was, now i do not because idk why i need it lol
                            /*
                            Button("Scan for repos") {
                                scanLocalRepos()
                            }
                             */
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Enter a title")
                            .font(.headline)
                        TextField("Enter a title", text: $projectTitle)
                            .textFieldStyle(.roundedBorder)
                            .onChange(of: projectTitle) { _, newValue in
                                let sanitized = RepoNameSanitizer.forTyping(newValue)
                                if sanitized != newValue {
                                    projectTitle = sanitized
                                }
                            }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Repository link")
                            .font(.headline)
                        TextField("https://github.com/owner/repo or git@github.com:owner/repo.git", text: Binding(get: { projectLink }, set: { new in
                            projectLink = new
                            if selectedGHRepo != nil {
                                selectedGHRepo = nil
                            }
                            autofillTitleFromLinkIfNeeded()
                        }))
                        .textFieldStyle(.roundedBorder)

                        Text("Paste a GitHub HTTPS or SSH URL and Newgit will run the equivalent of `git clone <url>`.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider()

            HStack(spacing: 10) {
                if isCloning {
                    ProgressView()
                        .controlSize(.small)
                    Text("Cloning…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                
                // what the heck was i thinking here?!? I already had this in another section...
                /*
                Button("Add Repository") {
                    addExistingRepositoryEntry()
                }
                .buttonStyle(.bordered)
                .disabled(projectTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || projectDirectory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                 
                 */
                Button("Clone") {
                    Task { await performCloneAndAdd() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(projectLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || projectDirectory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isCloning)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
        }
    }

    private func addExistingRepositoryEntry() {
        // Validate inputs
        let sanitizedTitle = RepoNameSanitizer.forSaving(projectTitle)
        let trimmedPath = projectDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sanitizedTitle.isEmpty, !trimmedPath.isEmpty else {
            saveMessage = "Please enter both a project title and directory."
            showSaveAlert = true
            return
        }

        let repo = SavedRepo(name: sanitizedTitle, path: trimmedPath)
        modelContext.insert(repo)
        do {
            try modelContext.save()
            SavedRepoBackupStore.shared.sync(repos: savedRepos + [repo])
            saveMessage = "Saved \(sanitizedTitle)"
        } catch {
            saveMessage = "Save failed: \(error.localizedDescription)"
            print("ModelContext save error: \(error)")
        }
        showSaveAlert = true
        // Clear inputs after adding
        projectTitle = ""
        projectDirectory = ""
    }

    // MARK: - Helpers
    private func shellEscape(_ s: String) -> String {
        return "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func normalizedCloneURL(_ rawValue: String) -> String {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        if trimmed.hasPrefix("git@") || trimmed.hasPrefix("ssh://") {
            return trimmed
        }

        if trimmed.hasPrefix("https://github.com/") || trimmed.hasPrefix("http://github.com/") {
            let withoutFragment = trimmed.split(separator: "#", maxSplits: 1).first.map(String.init) ?? trimmed
            let withoutQuery = withoutFragment.split(separator: "?", maxSplits: 1).first.map(String.init) ?? withoutFragment
            let cleaned = withoutQuery.hasSuffix("/") ? String(withoutQuery.dropLast()) : withoutQuery
            return cleaned.hasSuffix(".git") ? cleaned : "\(cleaned).git"
        }

        return trimmed
    }

    private func inferredRepositoryName(from link: String) -> String {
        let normalized = normalizedCloneURL(link)
        guard !normalized.isEmpty else { return "" }

        let parts = normalized.split { $0 == "/" || $0 == ":" }.map(String.init)
        let rawName = parts.last?.replacingOccurrences(of: ".git", with: "") ?? ""
        return RepoNameSanitizer.forSaving(rawName)
    }

    private func autofillTitleFromLinkIfNeeded() {
        let trimmedTitle = projectTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedTitle.isEmpty else { return }

        let inferredName = inferredRepositoryName(from: projectLink)
        guard !inferredName.isEmpty else { return }

        projectTitle = RepoNameSanitizer.forTyping(inferredName)
    }

    private func runGHLogin() async {
        DispatchQueue.global(qos: .userInitiated).async {
            let res = runGHCommand(["auth", "login", "--web"]) // opens browser
            DispatchQueue.main.async {
                if res.status == 0 {
                    ghAuthMessage = "GitHub login started (web)."
                } else {
                    ghAuthMessage = "gh auth login failed: \(res.output)"
                }
                showGHAuthAlert = true
                // Try reloading repos after auth attempt
                loadGHRepos()
            }
        }
    }

    private func performCloneSync(repoURL: String, targetPath: String) -> (output: String, status: Int32) {
        // Ensure parent directory exists
        let parent = (targetPath as NSString).deletingLastPathComponent
        let mkCmd = "mkdir -p \(shellEscape(parent))"
        _ = runCommand(mkCmd)

        // Run git clone
        let cloneCmd = "git clone \(shellEscape(repoURL)) \(shellEscape(targetPath))"
        return runCommand(cloneCmd)
    }

    private func performCloneAndAdd() async {
        let link = normalizedCloneURL(projectLink)
        let base = projectDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
        // Use save-time sanitizer for derived paths/names
        let title = RepoNameSanitizer.forSaving(projectTitle)
        guard !link.isEmpty, !base.isEmpty else {
            cloneMessage = "Please provide both repo link and target directory"
            showCloneAlert = true
            return
        }

        // Determine target path
        var targetPath = base
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: base, isDirectory: &isDir)
        if exists && isDir.boolValue {
            // derive repo name
            let derivedName: String
            if !title.isEmpty {
                derivedName = title
            } else {
                derivedName = inferredRepositoryName(from: link).isEmpty ? "repo" : inferredRepositoryName(from: link)
            }
            targetPath = (base as NSString).appendingPathComponent(derivedName)
        } else {
            // base treated as the full target path
            targetPath = base
        }

        DispatchQueue.main.async {
            isCloning = true
            cloningOutput = "Cloning..."
        }

        let result = await withCheckedContinuation { (continuation: CheckedContinuation<(String, Int32), Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let res = performCloneSync(repoURL: link, targetPath: targetPath)
                continuation.resume(returning: (res.output, res.status))
            }
        }

        DispatchQueue.main.async {
            isCloning = false
            cloningOutput = result.0
            if result.1 == 0 {
                let nameToSave = title.isEmpty ? RepoNameSanitizer.forSaving(URL(fileURLWithPath: targetPath).lastPathComponent) : title
                let repo = SavedRepo(name: nameToSave, path: targetPath)
                modelContext.insert(repo)
                do {
                    try modelContext.save()
                    SavedRepoBackupStore.shared.sync(repos: savedRepos + [repo])
                    cloneMessage = "Cloned and saved \(nameToSave)"
                    dismiss()
                } catch {
                    cloneMessage = "Cloned but failed to save: \(error.localizedDescription)"
                }
                showCloneAlert = true
                projectTitle = ""
                projectLink = ""
                projectDirectory = ""
                dismiss()
            } else {
                cloneMessage = "Clone failed (exit \(result.1)): see output"
                showCloneAlert = true
            }
        }
    }

     private func browseForDirectory() {
         #if os(macOS)
         let panel = NSOpenPanel()
         panel.canChooseFiles = false
         panel.canChooseDirectories = true
         panel.allowsMultipleSelection = false
         panel.canCreateDirectories = true
         panel.begin { response in
             if response == .OK, let url = panel.url {
                 DispatchQueue.main.async {
                     projectDirectory = url.path
                 }
             }
         }
         #else
         // On non-macOS platforms we could use fileImporter in SwiftUI; for now do nothing
         #endif
     }

     private func selectGHRepo(_ repo: GHRepo) {
         selectedGHRepo = repo
         // When selecting from GH, show immediate-typing sanitized name (spaces -> '-')
         projectTitle = RepoNameSanitizer.forTyping(repo.name)
         if useHTTPS {
             // Use the repo.url (https) and ensure .git suffix
             var http = repo.url
             if !http.hasSuffix(".git") { http += ".git" }
             projectLink = http
         } else {
             projectLink = repo.sshUrl
         }
         // If the sshUrl looks like a local path (from scan), set projectDirectory
         if repo.sshUrl.hasPrefix("/") {
             projectDirectory = repo.sshUrl
             projectLink = ""
         }
     }

     private func loadGHRepos() {
         // Try to use gh CLI to list repos as JSON
         let args = ["repo", "list", "--limit", "100", "--json", "name,sshUrl,url"]
         let out = runGHCommand(args).output
         let data = Data(out.utf8)
         do {
             let decoded = try JSONDecoder().decode([GHRepo].self, from: data)
             DispatchQueue.main.async {
                 ghRepos = decoded
                 if let current = decoded.first {
                     // don't auto-select, but keep selection if already set
                     if selectedGHRepo == nil {
                         // leave unselected
                     }
                 }
             }
         } catch {
             // Fallback: try to parse simple lines (if gh isn't available or output isn't JSON)
             let lines = out.split { $0 == "\n" || $0 == "\r" }.map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
             // Try to map lines like "owner/repo\tSSH_URL" or just "owner/repo"
             var parsed: [GHRepo] = []
             for line in lines {
                 // If the line contains whitespace separated values, try to extract last token as URL
                 let parts = line.split(separator: " ").map { String($0) }
                 if parts.count >= 2, parts.last?.contains("@github.com:") == true || parts.last?.contains("github.com") == true {
                     let name = parts.first ?? line
                     let url = parts.last ?? ""
                     // try to infer http url
                     let httpUrl = url.contains("github.com") ? (url.contains("http") ? url : "https://github.com/\(name)") : "https://github.com/\(name)"
                     parsed.append(GHRepo(name: name, sshUrl: url, url: httpUrl))
                 } else {
                     // no URL available, use name and empty URL
                     parsed.append(GHRepo(name: line, sshUrl: "", url: "https://github.com/\(line)"))
                 }
             }
             DispatchQueue.main.async {
                 ghRepos = parsed
             }
         }
     }

    // Scan a base directory for local git repos (folders containing .git)
    private func scanLocalRepos() {
        let base = projectDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty else { return }
        let shellEscapedBase = base.replacingOccurrences(of: "'", with: "'\\''")
        let finalCmd = "find '\(shellEscapedBase)' -type d -name .git -prune -print"
        let out = runCommand(finalCmd).output
        let lines = out.split { $0 == "\n" || $0 == "\r" }.map { String($0) }
        var found: [GHRepo] = []
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            var repoDir = trimmed
            if repoDir.hasSuffix("/.git") { repoDir = String(repoDir.dropLast(5)) }
            let name = URL(fileURLWithPath: repoDir).lastPathComponent
            // For local repos we set the sshUrl to the local path and provide a file:// URL
            let fileURL = "file://\(repoDir)"
            found.append(GHRepo(name: name, sshUrl: repoDir, url: fileURL))
        }
        if !found.isEmpty {
            DispatchQueue.main.async { ghRepos = found }
        }
    }
 }

 #Preview {
     CloneRepoView()
 }
  
