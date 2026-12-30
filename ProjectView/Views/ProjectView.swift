//
//  ProjectView.swift
//  Newgit
//

import SwiftUI
import SwiftData

struct ProjectView: View {
    static let windowID = "project"

    private struct RepoGroup: Codable, Identifiable, Equatable {
        let id: UUID
        var name: String
        var repoIDs: [UUID]
        var isExpanded: Bool
    }

    let repoID: UUID

    @Query private var savedRepos: [SavedRepo]
    @AppStorage("savedRepoOrder") private var savedRepoOrder: String = ""
    @AppStorage("savedRepoGroups") private var savedRepoGroupsData: Data = Data()
    @State private var currentRepoID: UUID
    @State private var selection: ProjectSidebarSelection? = .files
    @State private var documentationSections: [DocumentationSection] = []
    @State private var hasDocumentationFile: Bool = false

    init(repoID: UUID) {
        self.repoID = repoID
        _currentRepoID = State(initialValue: repoID)
    }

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

    private func repos(in group: RepoGroup) -> [SavedRepo] {
        let lookup = Dictionary(uniqueKeysWithValues: savedRepos.map { ($0.id, $0) })
        return group.repoIDs.compactMap { lookup[$0] }
    }

    private var repo: SavedRepo? {
        savedRepos.first(where: { $0.id == currentRepoID })
    }

    var body: some View {
        Group {
            if let repo {
                NavigationSplitView {
                    sidebar(for: repo)
                } detail: {
                    detailView(for: repo)
                }
                .navigationTitle(repo.name)
                .onAppear {
                    refreshDocumentationIndex(for: repo)
                }
                .onChange(of: repo.path) { _, _ in
                    refreshDocumentationIndex(for: repo)
                }
                .onChange(of: repoID) { _, newRepoID in
                    currentRepoID = newRepoID
                }
            } else {
                ContentUnavailableView(
                    "Repository Unavailable",
                    systemImage: "folder.badge.questionmark",
                    description: Text("This saved repository could not be found.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 780, minHeight: 480)
    }

    private func sidebar(for repo: SavedRepo) -> some View {
        VStack(spacing: 0) {
            HStack {
                Menu {
                    if !ungroupedRepos.isEmpty {
                        if repoGroups.isEmpty {
                            ForEach(ungroupedRepos, id: \.id) { candidate in
                                repoMenuButton(for: candidate, currentRepo: repo)
                            }
                        } else {
                            Section("Saved Repositories") {
                                ForEach(ungroupedRepos, id: \.id) { candidate in
                                    repoMenuButton(for: candidate, currentRepo: repo)
                                }
                            }
                        }
                    }

                    ForEach(repoGroups) { group in
                        let groupRepos = repos(in: group)
                        if !groupRepos.isEmpty {
                            Section(group.name) {
                                ForEach(groupRepos, id: \.id) { candidate in
                                    repoMenuButton(for: candidate, currentRepo: repo)
                                }
                            }
                        }
                    }
                } label: {
                    Text(repo.name)
                        .font(.largeTitle)
                        .bold()
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize(horizontal: false, vertical: true)
                .help("Switch repository")
                .accessibilityIdentifier("project-repo-switcher")
                .padding([.leading, .bottom, .trailing])
                Spacer()
            }

            List(selection: $selection) {
                Section("Git") {
                    ForEach(ProjectPrimaryTab.allCases) { tab in
                        Label(tab.title, systemImage: tab.systemImage)
                            .font(.title3)
                            .tag(tab.selection)
                            .accessibilityIdentifier("project-tab-\(tab.rawValue)")
                    }
                }

                Section("Documentation") {
                    if hasDocumentationFile && !documentationSections.isEmpty {
                        ForEach(Array(documentationSections.enumerated()), id: \.element.id) { index, section in
                            Label(section.title, systemImage: "doc.richtext")
                                .font(.title3)
                                .tag(ProjectSidebarSelection.documentationSection(index))
                                .accessibilityIdentifier("project-doc-section-\(index)")
                        }
                    } else if hasDocumentationFile {
                        Label("Overview", systemImage: "doc.richtext")
                            .font(.title3)
                            .tag(ProjectSidebarSelection.documentationOverview)
                            .accessibilityIdentifier("project-doc-overview")
                    } else {
                        Label("No documentation found", systemImage: "book.closed")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                            .tag(ProjectSidebarSelection.documentationOverview)
                            .accessibilityIdentifier("project-doc-empty")
                    }
                }
            }
            .listStyle(.sidebar)
            .accessibilityIdentifier("project-sidebar")
        }
        .cornerRadius(12)
        .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 320)
    }

    @ViewBuilder
    private func detailView(for repo: SavedRepo) -> some View {
        switch selection ?? .files {
        case .files:
            RepoView(repoTitle: repo.name, projectDirectory: repo.path)
                .id(repo.id)
        case .pullRequests:
            PullRequestsView(projectDirectory: repo.path)
                .id(repo.id)
        case .issues:
            IssuesView(projectDirectory: repo.path)
                .id(repo.id)
        case .releases:
            ProjectReleasesView(projectDirectory: repo.path)
                .id(repo.id)
        case .insights:
            ProjectInsightsView(projectDirectory: repo.path)
                .id(repo.id)
        case .blame:
            BlameTimelineView(projectDirectory: repo.path)
                .id(repo.id)
        case .ignoredFiles:
            IgnoredFilesView(projectDirectory: repo.path)
                .id(repo.id)
        case .readme:
            ProjectReadmeView(projectDirectory: repo.path, repoTitle: repo.name)
                .id(repo.id)
        case .documentationOverview:
            ProjectDocumentationView(
                repo: repo,
                sectionIndex: nil,
                hasDocumentationFile: hasDocumentationFile,
                onCreateDocumentation: {
                    createDocumentation(for: repo)
                },
                onSectionsChanged: { updated in
                    documentationSections = updated
                    hasDocumentationFile = true
                }
            )
        case .documentationSection(let index):
            ProjectDocumentationView(
                repo: repo,
                sectionIndex: index,
                hasDocumentationFile: hasDocumentationFile,
                onCreateDocumentation: {
                    createDocumentation(for: repo)
                },
                onSectionsChanged: { updated in
                    documentationSections = updated
                    hasDocumentationFile = true
                }
            )
        }
    }

    @ViewBuilder
    private func repoMenuButton(for candidate: SavedRepo, currentRepo: SavedRepo) -> some View {
        Button {
            switchRepo(to: candidate)
        } label: {
            if candidate.id == currentRepo.id {
                Label(candidate.name, systemImage: "checkmark")
            } else {
                Text(candidate.name)
            }
        }
    }

    private func switchRepo(to targetRepo: SavedRepo) {
        guard targetRepo.id != currentRepoID else { return }
        currentRepoID = targetRepo.id
        refreshDocumentationIndex(for: targetRepo)
        if case .documentationSection(let index) = selection {
            if !hasDocumentationFile || documentationSections.isEmpty {
                selection = .documentationOverview
            } else if !documentationSections.indices.contains(index) {
                selection = .documentationSection(0)
            }
        }
    }

    private func documentationURL(for repo: SavedRepo) -> URL {
        URL(fileURLWithPath: repo.path).appendingPathComponent(DocumentationView.documentationFileName)
    }

    private func refreshDocumentationIndex(for repo: SavedRepo) {
        let fileURL = documentationURL(for: repo)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: fileURL.path, isDirectory: &isDirectory),
              !isDirectory.boolValue else {
            hasDocumentationFile = false
            documentationSections = []
            return
        }

        hasDocumentationFile = true
        if let content = try? String(contentsOf: fileURL, encoding: .utf8) {
            documentationSections = DocumentationSectionParser.parse(content)
        } else {
            documentationSections = []
        }
    }

    private func createDocumentation(for repo: SavedRepo) -> String? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: repo.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return "The folder for \(repo.name) could not be found at \(repo.path)."
        }

        let fileURL = documentationURL(for: repo)
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            let starterContent = """
            <section id="overview" title="Overview">
            # \(repo.name)

            Welcome to the documentation for \(repo.name).

            <tableofcontents />
            </section>
            """
            do {
                try starterContent.write(to: fileURL, atomically: true, encoding: .utf8)
            } catch {
                return "Could not create \(DocumentationView.documentationFileName): \(error.localizedDescription)"
            }
        }

        refreshDocumentationIndex(for: repo)
        selection = documentationSections.isEmpty ? .documentationOverview : .documentationSection(0)
        return nil
    }
}

#Preview {
    ProjectView(repoID: UUID())
        .modelContainer(for: SavedRepo.self, inMemory: true)
}
