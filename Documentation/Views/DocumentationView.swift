//
//  DocumentationView.swift
//  Newgit
//

import SwiftUI
import SwiftData
import AppKit

struct DocumentationView: View {
    static let windowID = "documentation"
    static let repoWindowID = "documentation-repo"
    static let documentationFileName = "documentation.newgit"
    private static let scrollCoordinateSpaceName = "documentation-scroll-content"

    let standaloneRepoID: UUID?
    let initialSectionIndex: Int?
    let onSectionsChanged: (([DocumentationSection]) -> Void)?

    @Environment(\.openWindow) private var openWindow
    @Query private var savedRepos: [SavedRepo]
    @AppStorage("savedRepoOrder") private var savedRepoOrder: String = ""
    @State private var selectedRepoID: UUID? = nil
    @State private var hasLoadedStandaloneRepo: Bool = false
    @State private var hasAppliedInitialSection: Bool = false

    init(
        standaloneRepoID: UUID? = nil,
        initialSectionIndex: Int? = nil,
        onSectionsChanged: (([DocumentationSection]) -> Void)? = nil
    ) {
        self.standaloneRepoID = standaloneRepoID
        self.initialSectionIndex = initialSectionIndex
        self.onSectionsChanged = onSectionsChanged
    }
    @State private var reposWithDocsIDs: Set<UUID> = []
    @State private var documentationContent: String = ""
    @State private var sections: [DocumentationSection] = []
    @State private var selectedSectionIndex: Int = 0
    @State private var highlightQuery: String? = nil
    @State private var highlightOpacity: Double = 1.0
    @State private var highlightClearTask: Task<Void, Never>? = nil
    @State private var activeHighlightTarget: DocumentationHighlightTarget? = nil
    @State private var pendingScrollRequest: DocumentationScrollRequest? = nil
    @State private var blockFrames: [String: CGRect] = [:]
    @State private var scrollViewController = DocumentationScrollViewController()
    @State private var scrollRequest: DocumentationScrollRequest? = nil
    @State private var documentationError: String? = nil
    @State private var showEditor: Bool = false
    @State private var isInlineEditing: Bool = false
    @State private var inlineEditorController = RichMarkdownEditorController()
    @State private var editableChunks: [DocumentationEditableChunk] = []
    @State private var inlineAutoFocusChunkID: Int? = nil
    @State private var hasUnsavedInlineChanges: Bool = false
    @State private var inlineEditStatusMessage: String? = nil
    @State private var showingDiscardInlineEditsAlert: Bool = false
    @State private var showingAssetsManager: Bool = false
    @State private var showingAddDocumentationSheet: Bool = false
    @State private var showingAddSectionSheet: Bool = false
    @State private var sectionActionError: String? = nil

    private var savedRepoOrderIDs: [UUID] {
        savedRepoOrder
            .split(separator: ",")
            .compactMap { UUID(uuidString: String($0)) }
    }

    private func sortRepos(_ repos: [SavedRepo]) -> [SavedRepo] {
        let orderLookup = Dictionary(
            savedRepoOrderIDs.enumerated().map { ($1, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        return repos.sorted { r1, r2 in
            let i1 = orderLookup[r1.id]
            let i2 = orderLookup[r2.id]
            if let i1, let i2 {
                return i1 < i2
            }
            if i1 != nil || i2 != nil {
                return i1 != nil
            }
            return r1.name.localizedCompare(r2.name) == .orderedAscending
        }
    }

    private var sortedDocumentedRepos: [SavedRepo] {
        sortRepos(savedRepos.filter { reposWithDocsIDs.contains($0.id) })
    }

    private var sortedUndocumentedRepos: [SavedRepo] {
        sortRepos(savedRepos.filter { !reposWithDocsIDs.contains($0.id) })
    }

    private var selectedRepo: SavedRepo? {
        guard let id = selectedRepoID else { return nil }
        return sortedDocumentedRepos.first(where: { $0.id == id })
    }

    private var currentSection: DocumentationSection? {
        guard sections.indices.contains(selectedSectionIndex) else {
            return sections.first
        }
        return sections[selectedSectionIndex]
    }

    var body: some View {
        Group {
            if standaloneRepoID != nil {
                detailContent
            } else {
                NavigationSplitView {
                    sidebar
                        .toolbar {
                            ToolbarItem(placement: .primaryAction) {
                                Button {
                                    refreshDocumentedRepos()
                                    showingAddDocumentationSheet = true
                                } label: {
                                    Image(systemName: "plus")
                                }
                                .help("Add documentation to another repository")
                                .accessibilityIdentifier("documentation-add-repo-button")
                            }
                        }
                } detail: {
                    detailContent
                }
            }
        }
        .frame(minWidth: standaloneRepoID == nil ? 640 : 480, minHeight: 420)
        .navigationTitle(standaloneRepoID != nil ? (selectedRepo?.name ?? "Documentation") : "Documentation")
        .onAppear {
            refreshDocumentedRepos()
        }
        .onDisappear {
            highlightClearTask?.cancel()
            highlightClearTask = nil
        }
        .onChange(of: savedRepos) { _, _ in
            refreshDocumentedRepos()
        }
        .onChange(of: selectedRepoID) { oldID, newID in
            guard oldID != newID else { return }
            exitInlineEditing()
            if standaloneRepoID != nil && oldID == nil && hasLoadedStandaloneRepo {
                return
            }
            loadDocumentation(for: selectedRepo, resetToFirstSection: true)
        }
        .onChange(of: sections) { _, newSections in
            onSectionsChanged?(newSections)
        }
        .alert("Discard unsaved changes?", isPresented: $showingDiscardInlineEditsAlert) {
            Button("Keep Editing", role: .cancel) {}
            Button("Discard", role: .destructive) {
                exitInlineEditing()
            }
        } message: {
            Text("Your inline edits to this page haven't been saved yet.")
        }
        .sheet(isPresented: $showingAddDocumentationSheet) {
            AddDocumentationRepoSheet(
                repos: sortedUndocumentedRepos,
                fileName: Self.documentationFileName
            ) { repo in
                addDocumentation(to: repo)
            }
        }
        .sheet(isPresented: $showingAddSectionSheet) {
            AddDocumentationSectionSheet(
                existingIDs: Set(sections.compactMap { $0.sectionID?.lowercased() })
            ) { title, sectionID in
                addSection(title: title, sectionID: sectionID)
            }
        }
        .alert("Could Not Update Sections", isPresented: Binding(
            get: { sectionActionError != nil },
            set: { if !$0 { sectionActionError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(sectionActionError ?? "")
        }
        .sheet(isPresented: $showingAssetsManager) {
            if let repo = selectedRepo {
                DocumentationAssetsSheet(
                    projectDirectory: repo.path,
                    liveDocumentationContent: liveDocumentationContentForAssetScan(),
                    onRewriteDocumentationContent: { updatedContent in
                        applyRewrittenDocumentationContent(updatedContent)
                    }
                )
            }
        }
        .sheet(isPresented: $showEditor) {
            if let repo = selectedRepo {
                ReadmeEditorView(
                    projectDirectory: repo.path,
                    repoTitle: repo.name,
                    fileName: Self.documentationFileName,
                    editorTitle: "Edit Documentation"
                ) {
                    loadDocumentation(for: repo, resetToFirstSection: false)
                }
            }
        }
    }

    @ViewBuilder
    private var sidebar: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Documentation")
                    .font(.largeTitle)
                    .padding([.leading, .bottom, .trailing])
                    .bold()
                Spacer()
            }
            List(selection: $selectedRepoID) {
                Section("Repositories") {
                    if sortedDocumentedRepos.isEmpty {
                        Text("No \(Self.documentationFileName) files found")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(sortedDocumentedRepos, id: \.id) { repo in
                            repoRow(for: repo)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .accessibilityIdentifier("documentation-sidebar")
        }
        .cornerRadius(12)
        .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 320)
    }

    @ViewBuilder
    private var detailContent: some View {
        detailView
            .background {
                // Hidden shortcut keeps the raw Markdown editor accessible without showing the pencil toolbar button.
                Button {
                    showEditor = true
                } label: {
                    EmptyView()
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
                .disabled(selectedRepo == nil || isInlineEditing)
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityIdentifier("documentation-edit-button")
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        if isInlineEditing {
                            if hasUnsavedInlineChanges {
                                saveInlineEdits(exitAfterSave: true)
                            } else {
                                exitInlineEditing()
                            }
                        } else {
                            beginInlineEditing()
                        }
                    } label: {
                        Image(systemName: isInlineEditing ? "checkmark.circle" : "doc.richtext")
                    }
                    .help(isInlineEditing ? "Save and finish inline editing" : "Edit document directly")
                    .disabled(selectedRepo == nil || documentationError != nil)
                    .accessibilityIdentifier("documentation-inline-edit-button")
                }
            }
    }

    private func repoRow(for repo: SavedRepo) -> some View {
        HStack {
            Text(repo.name)
                .font(.title2)
            Spacer()
        }
        .contentShape(Rectangle())
        .tag(repo.id)
        .accessibilityIdentifier("documentation-repo-\(repo.name)")
        .help("Double-click to open \(repo.name) documentation in a new window")
        .simultaneousGesture(TapGesture(count: 2).onEnded {
            openDocumentationWindow(for: repo)
        })
        .contextMenu {
            Button {
                openDocumentationWindow(for: repo)
            } label: {
                Label("Open in New Window", systemImage: "macwindow.badge.plus")
            }
        }
    }

    private func openDocumentationWindow(for repo: SavedRepo) {
        selectedRepoID = repo.id
        openWindow(id: Self.repoWindowID, value: repo.id)
    }

    @ViewBuilder
    private var detailView: some View {
        if let repo = selectedRepo {
            if let documentationError {
                ContentUnavailableView(
                    "Unable to Read Documentation",
                    systemImage: "exclamationmark.triangle",
                    description: Text(documentationError)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if isInlineEditing {
                inlineEditingDetailView(repo: repo)
            } else if sections.isEmpty || documentationContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ContentUnavailableView(
                    repo.name,
                    systemImage: "doc.text",
                    description: Text("\(Self.documentationFileName) is empty.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    if !sections.isEmpty {
                        sectionTabBar
                        Divider()
                    }

                    if let section = currentSection {
                        sectionContentView(section, repo: repo)
                            .id("\(repo.id.uuidString)-\(section.id)")
                            .environment(\.openURL, OpenURLAction { url in
                                handleDocumentationLink(url)
                            })
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                    if sections.count > 1 {
                        Divider()
                        sectionNavigationBar
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle(repo.name)
            }
        } else if standaloneRepoID != nil {
            ContentUnavailableView(
                "Documentation Unavailable",
                systemImage: "book.closed",
                description: Text("The repository or its \(Self.documentationFileName) file could not be found.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if sortedDocumentedRepos.isEmpty {
            ContentUnavailableView {
                Label("No Documentation Found", systemImage: "book.closed")
            } description: {
                Text("Add a \(Self.documentationFileName) file to the root of a repository to see it here.")
            } actions: {
                Button {
                    refreshDocumentedRepos()
                    showingAddDocumentationSheet = true
                } label: {
                    Label("Add Documentation…", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Text("Select a repository")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }

    @ViewBuilder
    private func inlineEditingDetailView(repo: SavedRepo) -> some View {
        let previewChunks = editableChunks.compactMap { chunk -> DocumentationContentChunk? in
            if case .directive(let displayChunk) = chunk.kind {
                return displayChunk
            }
            return nil
        }

        VStack(spacing: 0) {
            if !sections.isEmpty {
                sectionTabBar
                    .disabled(true)
                    .opacity(0.6)
                Divider()
            }

            RichMarkdownFormattingBar(
                controller: inlineEditorController,
                hasUnsavedChanges: hasUnsavedInlineChanges,
                statusMessage: inlineEditStatusMessage,
                onManageAssets: { showingAssetsManager = true },
                onCancel: requestCancelInlineEditing,
                onSave: { saveInlineEdits(exitAfterSave: false) },
                onSaveAndDone: { saveInlineEdits(exitAfterSave: true) }
            )
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(editableChunks.enumerated()), id: \.element.id) { index, chunk in
                        let isFirst = index == 0
                        let isLast = index == editableChunks.count - 1
                        let isDirective = !chunk.isMarkdown

                        VStack(alignment: .leading, spacing: 4) {
                            InlineEditableBlockContainer(
                                chunkID: chunk.id,
                                isFirst: isFirst,
                                isLast: isLast,
                                placesControlsInHeader: isDirective,
                                onMoveUp: { moveInlineBlock(id: chunk.id, offset: -1) },
                                onMoveDown: { moveInlineBlock(id: chunk.id, offset: 1) },
                                onRemove: { removeInlineBlock(id: chunk.id) },
                                onDropBlock: { draggedID in moveInlineBlock(id: draggedID, onto: chunk.id) }
                            ) { controls in
                                switch chunk.kind {
                                case .markdown:
                                    RichMarkdownDocumentView(
                                        initialMarkdown: chunk.editedText,
                                        projectDirectory: repo.path,
                                        controller: inlineEditorController,
                                        defaultBlockStyle: chunk.defaultBlockStyle,
                                        autoFocus: chunk.id == inlineAutoFocusChunkID,
                                        onMarkdownChange: { updatedMarkdown in
                                            guard let currentIndex = editableChunks.firstIndex(where: { $0.id == chunk.id }) else { return }
                                            editableChunks[currentIndex].editedText = updatedMarkdown
                                            editableChunks[currentIndex].isDirty = true
                                            hasUnsavedInlineChanges = true
                                            inlineEditStatusMessage = nil
                                        }
                                    )
                                case .directive(let displayChunk):
                                    directivePreviewCard(displayChunk, chunks: previewChunks, headerTrailing: controls)
                                }
                            }

                            InlineBlockInsertBar { option in
                                insertInlineBlock(option, afterChunkID: chunk.id)
                            }
                        }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 24)
                .frame(maxWidth: 880, alignment: .topLeading)
                .background(
                    Color(nsColor: .textBackgroundColor),
                    in: RoundedRectangle(cornerRadius: 10)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.secondary.opacity(0.16), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.04), radius: 8, y: 2)
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
                .frame(maxWidth: .infinity, alignment: .top)
            }
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.55))

            if sections.count > 1 {
                Divider()
                sectionNavigationBar
                    .disabled(true)
                    .opacity(0.6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(repo.name)
    }

    @ViewBuilder
    private func directivePreviewCard<Controls: View>(
        _ chunk: DocumentationContentChunk,
        chunks: [DocumentationContentChunk],
        headerTrailing: Controls
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9))
                    Text(directiveLabel(for: chunk))
                        .font(.caption2)
                        .fontWeight(.medium)
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.secondary.opacity(0.1), in: Capsule())

                Spacer(minLength: 8)

                headerTrailing
            }

            Group {
                switch chunk {
                case .search(_, let placeholder, let mode):
                    DocumentationSearchBar(
                        placeholder: placeholder,
                        mode: mode,
                        sections: sections,
                        currentSectionChunks: chunks,
                        currentSectionIndex: selectedSectionIndex,
                        activeTarget: nil,
                        onSelectSection: { _, _ in },
                        onSelectPageMatch: { _, _ in },
                        onClearHighlight: {}
                    )
                case .tableOfContents(_, let title, let mode):
                    DocumentationTableOfContentsView(
                        title: title,
                        mode: mode,
                        sections: sections,
                        currentSectionChunks: chunks,
                        currentSectionIndex: selectedSectionIndex,
                        onSelectSection: { _ in },
                        onSelectSubsection: { _ in }
                    )
                case .markdown:
                    EmptyView()
                }
            }
            .disabled(true)
            .opacity(0.85)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(style: StrokeStyle(lineWidth: 1, dash: [5, 3]))
                .foregroundStyle(Color.secondary.opacity(0.3))
        )
        .padding(.horizontal, 12)
    }

    private func directiveLabel(for chunk: DocumentationContentChunk) -> String {
        switch chunk {
        case .search: return "Search bar (preserved on save)"
        case .tableOfContents: return "Table of contents (preserved on save)"
        case .markdown: return ""
        }
    }

    private func beginInlineEditing() {
        guard let repo = selectedRepo else { return }
        clearHighlight()
        let content = currentSection?.content ?? ""
        let parsed = DocumentationSearchTagParser.editableChunks(from: content)
        if parsed.isEmpty {
            editableChunks = [
                DocumentationEditableChunk(id: 0, originalText: "", editedText: "", kind: .markdown, isDirty: false)
            ]
        } else {
            editableChunks = parsed
        }
        inlineAutoFocusChunkID = editableChunks.first(where: { $0.isMarkdown })?.id
        let controller = RichMarkdownEditorController()
        controller.projectDirectory = repo.path
        inlineEditorController = controller
        hasUnsavedInlineChanges = false
        inlineEditStatusMessage = nil
        isInlineEditing = true
    }

    private func insertInlineBlock(_ option: InlineBlockInsertOption, afterChunkID chunkID: Int) {
        let index = editableChunks.firstIndex(where: { $0.id == chunkID }) ?? max(0, editableChunks.count - 1)
        let nextID = (editableChunks.map(\.id).max() ?? -1) + 1
        let newChunk: DocumentationEditableChunk

        switch option {
        case .textBlock:
            newChunk = DocumentationEditableChunk(
                id: nextID,
                originalText: "",
                editedText: "",
                kind: .markdown,
                isDirty: false,
                defaultBlockStyle: .body
            )
            inlineAutoFocusChunkID = nextID
        case .codeSnippet:
            newChunk = DocumentationEditableChunk(
                id: nextID,
                originalText: "",
                editedText: "",
                kind: .markdown,
                isDirty: false,
                defaultBlockStyle: .code
            )
            inlineAutoFocusChunkID = nextID
        case .image:
            inlineEditorController.prepareImageImportFromPicker { markdownLine in
                let imageID = (editableChunks.map(\.id).max() ?? -1) + 1
                let imageChunk = DocumentationEditableChunk(
                    id: imageID,
                    originalText: markdownLine,
                    editedText: markdownLine,
                    kind: .markdown,
                    isDirty: true,
                    defaultBlockStyle: .body
                )
                let insertPos: Int
                if let currentIdx = editableChunks.firstIndex(where: { $0.id == chunkID }) {
                    insertPos = min(editableChunks.count, currentIdx + 1)
                } else {
                    insertPos = editableChunks.count
                }
                withAnimation(.easeInOut(duration: 0.16)) {
                    editableChunks.insert(imageChunk, at: insertPos)
                }
                hasUnsavedInlineChanges = true
                inlineEditStatusMessage = nil
            }
            return
        case .tableOfContentsPages:
            let raw = "<tableofcontents />"
            newChunk = DocumentationEditableChunk(
                id: nextID,
                originalText: raw,
                editedText: raw,
                kind: .directive(.tableOfContents(id: nextID, title: "Table of Contents", mode: .pages)),
                isDirty: true
            )
        case .tableOfContentsSubsections:
            let raw = "<tableofcontents mode=\"subsections\" />"
            newChunk = DocumentationEditableChunk(
                id: nextID,
                originalText: raw,
                editedText: raw,
                kind: .directive(.tableOfContents(id: nextID, title: "On This Page", mode: .subsections)),
                isDirty: true
            )
        case .searchAllPages:
            let raw = "<search />"
            newChunk = DocumentationEditableChunk(
                id: nextID,
                originalText: raw,
                editedText: raw,
                kind: .directive(.search(id: nextID, placeholder: "Search pages...", mode: .allPages)),
                isDirty: true
            )
        case .searchCurrentPage:
            let raw = "<search mode=\"pageonly\" />"
            newChunk = DocumentationEditableChunk(
                id: nextID,
                originalText: raw,
                editedText: raw,
                kind: .directive(.search(id: nextID, placeholder: "Search this page...", mode: .pageOnly)),
                isDirty: true
            )
        }

        let insertPosition = min(editableChunks.count, index + 1)
        withAnimation(.easeInOut(duration: 0.16)) {
            editableChunks.insert(newChunk, at: insertPosition)
        }
        hasUnsavedInlineChanges = true
        inlineEditStatusMessage = nil
    }

    private func moveInlineBlock(id: Int, offset: Int) {
        guard let fromIndex = editableChunks.firstIndex(where: { $0.id == id }) else { return }
        let toIndex = fromIndex + offset
        guard editableChunks.indices.contains(toIndex) else { return }

        inlineAutoFocusChunkID = nil
        withAnimation(.easeInOut(duration: 0.16)) {
            let item = editableChunks.remove(at: fromIndex)
            editableChunks.insert(item, at: toIndex)
        }
        hasUnsavedInlineChanges = true
        inlineEditStatusMessage = nil
    }

    private func moveInlineBlock(id draggedID: Int, onto targetID: Int) {
        guard draggedID != targetID,
              let fromIndex = editableChunks.firstIndex(where: { $0.id == draggedID }),
              let toIndex = editableChunks.firstIndex(where: { $0.id == targetID }) else {
            return
        }

        inlineAutoFocusChunkID = nil
        withAnimation(.easeInOut(duration: 0.16)) {
            let item = editableChunks.remove(at: fromIndex)
            editableChunks.insert(item, at: toIndex)
        }
        hasUnsavedInlineChanges = true
        inlineEditStatusMessage = nil
    }

    private func removeInlineBlock(id: Int) {
        guard let index = editableChunks.firstIndex(where: { $0.id == id }) else { return }
        inlineAutoFocusChunkID = nil
        withAnimation(.easeInOut(duration: 0.16)) {
            if editableChunks.count <= 1 {
                let nextID = (editableChunks.map(\.id).max() ?? -1) + 1
                editableChunks = [
                    DocumentationEditableChunk(
                        id: nextID,
                        originalText: "",
                        editedText: "",
                        kind: .markdown,
                        isDirty: true,
                        defaultBlockStyle: .body
                    )
                ]
                inlineAutoFocusChunkID = nextID
            } else {
                editableChunks.remove(at: index)
            }
        }
        hasUnsavedInlineChanges = true
        inlineEditStatusMessage = nil
    }

    private func requestCancelInlineEditing() {
        if hasUnsavedInlineChanges {
            showingDiscardInlineEditsAlert = true
        } else {
            exitInlineEditing()
        }
    }

    private func liveDocumentationContentForAssetScan() -> String {
        guard isInlineEditing else { return documentationContent }
        let updatedSectionContent = DocumentationSearchTagParser.reconstructMarkdown(from: editableChunks)
        let targetIndex = sections.indices.contains(selectedSectionIndex) ? selectedSectionIndex : 0
        return DocumentationSectionParser.replacingSectionContent(
            at: targetIndex,
            in: documentationContent,
            with: updatedSectionContent
        )
    }

    private func applyRewrittenDocumentationContent(_ updatedFileContent: String) {
        guard let repo = selectedRepo else { return }
        let fileURL = Self.documentationFileURL(for: repo)
        do {
            try updatedFileContent.write(to: fileURL, atomically: true, encoding: .utf8)
            documentationContent = updatedFileContent
            sections = DocumentationSectionParser.parse(updatedFileContent)
            if !sections.isEmpty {
                selectedSectionIndex = min(selectedSectionIndex, sections.count - 1)
                if isInlineEditing {
                    let parsed = DocumentationSearchTagParser.editableChunks(from: sections[selectedSectionIndex].content)
                    editableChunks = parsed.isEmpty
                        ? [DocumentationEditableChunk(id: 0, originalText: "", editedText: "", kind: .markdown, isDirty: false)]
                        : parsed
                    hasUnsavedInlineChanges = false
                }
            } else {
                selectedSectionIndex = 0
            }
            inlineEditStatusMessage = "Updated duplicate image references"
        } catch {
            inlineEditStatusMessage = "Failed to update image references: \(error.localizedDescription)"
        }
    }

    private func exitInlineEditing() {
        isInlineEditing = false
        editableChunks = []
        inlineAutoFocusChunkID = nil
        hasUnsavedInlineChanges = false
        inlineEditStatusMessage = nil
    }

    private func saveInlineEdits(exitAfterSave: Bool) {
        guard let repo = selectedRepo else { return }
        let updatedSectionContent = DocumentationSearchTagParser.reconstructMarkdown(from: editableChunks)
        let targetIndex = sections.indices.contains(selectedSectionIndex) ? selectedSectionIndex : 0
        let updatedFileContent = DocumentationSectionParser.replacingSectionContent(
            at: targetIndex,
            in: documentationContent,
            with: updatedSectionContent
        )

        let fileURL = Self.documentationFileURL(for: repo)
        do {
            try updatedFileContent.write(to: fileURL, atomically: true, encoding: .utf8)
            documentationContent = updatedFileContent
            sections = DocumentationSectionParser.parse(updatedFileContent)
            if !sections.isEmpty {
                selectedSectionIndex = min(selectedSectionIndex, sections.count - 1)
            } else {
                selectedSectionIndex = 0
            }
            for idx in editableChunks.indices where editableChunks[idx].isDirty {
                editableChunks[idx].originalText = editableChunks[idx].editedText
                editableChunks[idx].isDirty = false
            }
            hasUnsavedInlineChanges = false
            inlineEditStatusMessage = "Saved"
            if exitAfterSave {
                exitInlineEditing()
            }
        } catch {
            inlineEditStatusMessage = "Save failed: \(error.localizedDescription)"
        }
    }

    @ViewBuilder
    private func sectionContentView(_ section: DocumentationSection, repo: SavedRepo) -> some View {
        let chunks = DocumentationSearchTagParser.chunks(from: section.content)
        let containsSearch = chunks.contains {
            if case .search = $0 { return true }
            return false
        }

        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if let activeQuery = highlightQuery, !activeQuery.isEmpty, !containsSearch {
                        highlightBanner(query: activeQuery)
                            .opacity(highlightOpacity)
                    }

                    ForEach(chunks) { chunk in
                        switch chunk {
                        case .markdown(let chunkID, let text):
                            ReadmePreview(
                                markdown: text,
                                projectDirectory: repo.path,
                                wrapsInScrollView: false,
                                highlightQuery: highlightQuery,
                                highlightedBlockIndex: activeHighlightTarget?.chunkID == chunkID
                                    ? activeHighlightTarget?.blockIndex
                                    : nil,
                                highlightOpacity: highlightOpacity,
                                blockIDPrefix: "doc-chunk-\(chunkID)",
                                coordinateSpaceName: Self.scrollCoordinateSpaceName
                            )
                        case .search(_, let placeholder, let mode):
                            DocumentationSearchBar(
                                placeholder: placeholder,
                                mode: mode,
                                sections: sections,
                                currentSectionChunks: chunks,
                                currentSectionIndex: selectedSectionIndex,
                                activeTarget: activeHighlightTarget,
                                onSelectSection: { targetIndex, query in
                                    navigateToSection(targetIndex, highlightQuery: query)
                                },
                                onSelectPageMatch: { query, target in
                                    highlightQuery = query
                                    activeHighlightTarget = target
                                    scheduleHighlightAutoClear()
                                    scrollToTarget(target, alignment: .center, using: proxy)
                                },
                                onClearHighlight: {
                                    clearHighlight()
                                }
                            )
                            .padding(.horizontal)
                            .padding(.vertical, 6)
                        case .tableOfContents(_, let title, let mode):
                            DocumentationTableOfContentsView(
                                title: title,
                                mode: mode,
                                sections: sections,
                                currentSectionChunks: chunks,
                                currentSectionIndex: selectedSectionIndex,
                                onSelectSection: { targetIndex in
                                    navigateToSection(targetIndex, highlightQuery: nil)
                                },
                                onSelectSubsection: { target in
                                    clearHighlight()
                                    scrollToTarget(target, alignment: .top, using: proxy)
                                }
                            )
                            .padding(.horizontal)
                            .padding(.vertical, 6)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .coordinateSpace(name: Self.scrollCoordinateSpaceName)
                .background(DocumentationScrollViewFinder(controller: scrollViewController))
            }
            .onPreferenceChange(ReadmeBlockFramePreferenceKey.self) { frames in
                blockFrames = frames
                if let pending = pendingScrollRequest, let rect = frames[pending.target.anchorID] {
                    Task { @MainActor in
                        await Task.yield()
                        guard pendingScrollRequest?.token == pending.token else { return }
                        if scrollViewController.scroll(to: rect, alignment: pending.alignment) {
                            pendingScrollRequest = nil
                        }
                    }
                }
            }
            .onAppear {
                if let target = activeHighlightTarget {
                    let request = DocumentationScrollRequest(target: target, alignment: .center)
                    pendingScrollRequest = request
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(60))
                        guard activeHighlightTarget == target else { return }
                        scrollToTarget(request, using: proxy)
                    }
                }
            }
            .onChange(of: scrollRequest) { _, newValue in
                guard let newValue else { return }
                scrollToTarget(newValue, using: proxy)
            }
        }
    }

    private func scrollToTarget(
        _ target: DocumentationHighlightTarget,
        alignment: DocumentationScrollAlignment = .center,
        using proxy: ScrollViewProxy
    ) {
        scrollToTarget(DocumentationScrollRequest(target: target, alignment: alignment), using: proxy)
    }

    private func scrollToTarget(_ request: DocumentationScrollRequest, using proxy: ScrollViewProxy) {
        pendingScrollRequest = request
        Task { @MainActor in
            await Task.yield()
            guard pendingScrollRequest?.token == request.token else { return }
            if let rect = blockFrames[request.target.anchorID],
               scrollViewController.scroll(to: rect, alignment: request.alignment) {
                pendingScrollRequest = nil
                return
            }
            withAnimation(.easeInOut(duration: 0.25)) {
                proxy.scrollTo(
                    request.target.anchorID,
                    anchor: request.alignment == .top ? .top : .center
                )
            }
        }
    }

    private func highlightBanner(query: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            Text("Highlighting \"\(query)\"")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button {
                clearHighlight()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Clear highlight")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.yellow.opacity(0.18), in: RoundedRectangle(cornerRadius: 6))
        .padding(.horizontal)
        .padding(.top, 8)
    }

    private static let sectionDragPrefix = "newgit-section-tab:"

    private var sectionTabBar: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                        DocumentationSectionTabButton(
                            section: section,
                            index: index,
                            totalCount: sections.count,
                            isSelected: index == selectedSectionIndex,
                            dragPrefix: Self.sectionDragPrefix,
                            onSelect: {
                                clearHighlight()
                                selectedSectionIndex = index
                            },
                            onMove: { sourceIndex, destinationIndex in
                                moveSection(from: sourceIndex, to: destinationIndex)
                            }
                        )
                    }
                }
                .padding(.leading, 12)
                .padding(.vertical, 8)
            }

            Button {
                showingAddSectionSheet = true
            } label: {
                Image(systemName: "plus")
                    .font(.subheadline.weight(.medium))
                    .frame(width: 24, height: 24)
                    .contentShape(RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Add section")
            .accessibilityIdentifier("documentation-add-section-button")
            .padding(.trailing, 10)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var sectionNavigationBar: some View {
        HStack {
            Button {
                clearHighlight()
                selectedSectionIndex = max(0, selectedSectionIndex - 1)
            } label: {
                Label("Previous", systemImage: "chevron.left")
            }
            .disabled(selectedSectionIndex <= 0)
            .accessibilityIdentifier("documentation-previous-section-button")

            Spacer()

            Text("Page \(selectedSectionIndex + 1) of \(sections.count)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()

            Spacer()

            Button {
                clearHighlight()
                selectedSectionIndex = min(sections.count - 1, selectedSectionIndex + 1)
            } label: {
                HStack(spacing: 4) {
                    Text("Next")
                    Image(systemName: "chevron.right")
                }
            }
            .disabled(selectedSectionIndex >= sections.count - 1)
            .accessibilityIdentifier("documentation-next-section-button")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func refreshDocumentedRepos() {
        let matchingIDs = Set(
            savedRepos
                .filter { Self.hasDocumentationFile(in: $0) }
                .map(\.id)
        )
        reposWithDocsIDs = matchingIDs

        if let standaloneRepoID {
            let isAvailable = matchingIDs.contains(standaloneRepoID)
            let targetID: UUID? = isAvailable ? standaloneRepoID : nil
            let shouldReset = !hasLoadedStandaloneRepo
            selectedRepoID = targetID
            loadDocumentation(for: selectedRepo, resetToFirstSection: shouldReset)
            if isAvailable {
                hasLoadedStandaloneRepo = true
            }
            return
        }

        if let currentSelection = selectedRepoID, !matchingIDs.contains(currentSelection) {
            selectedRepoID = nil
        }
        let didAutoSelect = selectedRepoID == nil
        if didAutoSelect {
            selectedRepoID = sortedDocumentedRepos.first?.id
        }
        loadDocumentation(for: selectedRepo, resetToFirstSection: didAutoSelect)
    }

    private func addDocumentation(to repo: SavedRepo) -> String? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: repo.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return "The folder for \(repo.name) could not be found at \(repo.path)."
        }

        let fileURL = Self.documentationFileURL(for: repo)
        if !Self.hasDocumentationFile(in: repo) {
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
                return "Could not create \(Self.documentationFileName): \(error.localizedDescription)"
            }
        }

        reposWithDocsIDs.insert(repo.id)
        if selectedRepoID == repo.id {
            loadDocumentation(for: repo, resetToFirstSection: true)
        } else {
            selectedRepoID = repo.id
        }
        return nil
    }

    private func addSection(title: String, sectionID: String?) -> String? {
        guard let repo = selectedRepo else {
            return "No repository is currently selected."
        }
        let updatedContent = DocumentationSectionParser.appendingSection(
            title: title,
            sectionID: sectionID,
            in: documentationContent
        )
        let fileURL = Self.documentationFileURL(for: repo)
        do {
            try updatedContent.write(to: fileURL, atomically: true, encoding: .utf8)
            clearHighlight()
            documentationContent = updatedContent
            sections = DocumentationSectionParser.parse(updatedContent)
            selectedSectionIndex = max(0, sections.count - 1)
            documentationError = nil
            return nil
        } catch {
            return "Could not save \(Self.documentationFileName): \(error.localizedDescription)"
        }
    }

    private func moveSection(from sourceIndex: Int, to destinationIndex: Int) {
        guard let repo = selectedRepo,
              sourceIndex != destinationIndex,
              sections.indices.contains(sourceIndex),
              sections.indices.contains(destinationIndex),
              !isInlineEditing else {
            return
        }
        guard let updatedContent = DocumentationSectionParser.movingSection(
            from: sourceIndex,
            to: destinationIndex,
            in: documentationContent
        ) else {
            return
        }

        let fileURL = Self.documentationFileURL(for: repo)
        do {
            try updatedContent.write(to: fileURL, atomically: true, encoding: .utf8)

            let previousSelection = selectedSectionIndex
            let newSelection: Int
            if previousSelection == sourceIndex {
                newSelection = destinationIndex
            } else if sourceIndex < destinationIndex && previousSelection > sourceIndex && previousSelection <= destinationIndex {
                newSelection = previousSelection - 1
            } else if sourceIndex > destinationIndex && previousSelection >= destinationIndex && previousSelection < sourceIndex {
                newSelection = previousSelection + 1
            } else {
                newSelection = previousSelection
            }

            documentationContent = updatedContent
            sections = DocumentationSectionParser.parse(updatedContent)
            selectedSectionIndex = sections.isEmpty ? 0 : min(max(0, newSelection), sections.count - 1)
        } catch {
            sectionActionError = "Could not reorder sections: \(error.localizedDescription)"
        }
    }

    private func loadDocumentation(for repo: SavedRepo?, resetToFirstSection: Bool) {
        guard let repo else {
            documentationContent = ""
            sections = []
            selectedSectionIndex = 0
            documentationError = nil
            return
        }

        let fileURL = Self.documentationFileURL(for: repo)
        do {
            let content = try String(contentsOf: fileURL, encoding: .utf8)
            documentationContent = content
            sections = DocumentationSectionParser.parse(content)
            documentationError = nil

            if resetToFirstSection {
                if !hasAppliedInitialSection, let initialSectionIndex, !sections.isEmpty {
                    selectedSectionIndex = min(max(0, initialSectionIndex), sections.count - 1)
                    hasAppliedInitialSection = true
                } else {
                    selectedSectionIndex = 0
                }
                clearHighlight()
            } else if !sections.isEmpty {
                selectedSectionIndex = min(selectedSectionIndex, sections.count - 1)
            } else {
                selectedSectionIndex = 0
                clearHighlight()
            }
        } catch {
            documentationContent = ""
            sections = []
            selectedSectionIndex = 0
            clearHighlight()
            documentationError = error.localizedDescription
        }
    }

    private func navigateToSection(_ targetIndex: Int, highlightQuery query: String?) {
        guard sections.indices.contains(targetIndex) else { return }

        let trimmedQuery = query?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveQuery = (trimmedQuery?.isEmpty == false) ? trimmedQuery : nil

        guard let effectiveQuery else {
            clearHighlight()
            selectedSectionIndex = targetIndex
            return
        }

        let target = firstMatchTarget(in: sections[targetIndex], query: effectiveQuery)
        highlightQuery = effectiveQuery
        activeHighlightTarget = target
        scheduleHighlightAutoClear()
        selectedSectionIndex = targetIndex
        if let target {
            scrollRequest = DocumentationScrollRequest(target: target)
        }
    }

    private func scheduleHighlightAutoClear() {
        highlightClearTask?.cancel()
        highlightOpacity = 1.0

        highlightClearTask = Task { @MainActor in
            let holdDuration = 18.5
            let fadeDuration = 1.5
            let steps = 30
            let stepDuration = fadeDuration / Double(steps)

            try? await Task.sleep(for: .seconds(holdDuration))
            guard !Task.isCancelled else { return }

            for step in 1...steps {
                try? await Task.sleep(for: .seconds(stepDuration))
                guard !Task.isCancelled else { return }
                let progress = Double(step) / Double(steps)
                let remaining = 1.0 - progress
                highlightOpacity = remaining * remaining
            }

            guard !Task.isCancelled else { return }
            clearHighlight()
        }
    }

    private func firstMatchTarget(in section: DocumentationSection, query: String) -> DocumentationHighlightTarget? {
        let chunks = DocumentationSearchTagParser.chunks(from: section.content)
        for chunk in chunks {
            guard case .markdown(let chunkID, let text) = chunk else { continue }
            if let firstMatch = ReadmePreview.matches(in: text, query: query).first {
                return DocumentationHighlightTarget(chunkID: chunkID, blockIndex: firstMatch.blockIndex)
            }
        }
        return nil
    }

    private func clearHighlight() {
        highlightClearTask?.cancel()
        highlightClearTask = nil
        highlightOpacity = 1.0
        highlightQuery = nil
        activeHighlightTarget = nil
        pendingScrollRequest = nil
        scrollRequest = nil
    }

    private func handleDocumentationLink(_ url: URL) -> OpenURLAction.Result {
        guard url.scheme == nil,
              url.host == nil,
              url.path.isEmpty,
              let fragment = url.fragment(percentEncoded: false)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !fragment.isEmpty else {
            return .systemAction
        }

        if let targetIndex = sections.firstIndex(where: {
            guard let sectionID = $0.sectionID else { return false }
            return sectionID.caseInsensitiveCompare(fragment) == .orderedSame
        }) {
            clearHighlight()
            selectedSectionIndex = targetIndex
            return .handled
        }

        return .discarded
    }

    private static func documentationFileURL(for repo: SavedRepo) -> URL {
        URL(fileURLWithPath: repo.path).appendingPathComponent(documentationFileName)
    }

    private static func hasDocumentationFile(in repo: SavedRepo) -> Bool {
        let url = documentationFileURL(for: repo)
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && !isDirectory.boolValue
    }
}

#Preview {
    DocumentationView()
        .modelContainer(for: SavedRepo.self, inMemory: true)
}
