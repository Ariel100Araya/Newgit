//
//  ProjectView.swift
//  Newgit
//

import SwiftUI
import SwiftData

struct ProjectView: View {
    static let windowID = "project"

    let repoID: UUID

    @Query private var savedRepos: [SavedRepo]
    @State private var selection: ProjectSidebarSelection? = .files
    @State private var documentationSections: [DocumentationSection] = []
    @State private var hasDocumentationFile: Bool = false

    private var repo: SavedRepo? {
        savedRepos.first(where: { $0.id == repoID })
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
                Text(repo.name)
                    .font(.largeTitle)
                    .bold()
                    .lineLimit(2)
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
                            .font(.title)
                            .tag(ProjectSidebarSelection.documentationOverview)
                            .accessibilityIdentifier("project-doc-overview")
                    } else {
                        Label("No documentation.newgit", systemImage: "book.closed")
                            .font(.title)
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
        case .issues:
            IssuesView(projectDirectory: repo.path)
        case .releases:
            ProjectReleasesView(projectDirectory: repo.path)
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
