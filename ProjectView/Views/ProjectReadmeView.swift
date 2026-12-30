//
//  ProjectReadmeView.swift
//  Newgit
//

import SwiftUI
import AppKit

private func starterReadmeMarkdown(for repoTitle: String) -> String {
    """
    # \(repoTitle)

    Write what this project does, how to get started, and anything people should know before they use it.
    """
}

private func resolvedReadmeFileName(in projectDirectory: String) -> String {
    let candidateNames = ["README.md", "readme.md", "README.markdown", "README.txt", "README"]
    let rootURL = URL(fileURLWithPath: projectDirectory)
    let fm = FileManager.default
    return candidateNames.first { candidate in
        let url = rootURL.appendingPathComponent(candidate)
        var isDir: ObjCBool = false
        return fm.fileExists(atPath: url.path, isDirectory: &isDir) && !isDir.boolValue
    } ?? "README.md"
}

struct ProjectReadmeView: View {
    let projectDirectory: String
    let repoTitle: String

    @State private var readmeFileName: String = "README.md"
    @State private var markdown: String = ""
    @State private var fileExists: Bool = false
    @State private var errorMessage: String? = nil

    @State private var isEditing: Bool = false
    @State private var editorController = RichMarkdownEditorController()
    @State private var editedMarkdown: String = ""
    @State private var hasUnsavedChanges: Bool = false
    @State private var statusMessage: String? = nil
    @State private var editorRevision: UUID = UUID()
    @State private var showMarkdownSource: Bool = false
    @State private var sourceSyncRevision: Int = 0

    @State private var showingRawEditor: Bool = false
    @State private var showingDiscardAlert: Bool = false
    @State private var showingAssetsManager: Bool = false

    private var readmeURL: URL {
        URL(fileURLWithPath: projectDirectory).appendingPathComponent(readmeFileName)
    }

    var body: some View {
        Group {
            if let errorMessage {
                ContentUnavailableView {
                    Label("Unable to Read README", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Retry") {
                        loadReadme()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if isEditing {
                inlineEditorView
            } else if !fileExists {
                ContentUnavailableView {
                    Label("No README Found", systemImage: "doc.text")
                } description: {
                    Text("Create a README.md file to introduce \(repoTitle).")
                } actions: {
                    Button {
                        beginEditing()
                    } label: {
                        Label("Create README.md", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ContentUnavailableView {
                    Label(readmeFileName, systemImage: "doc.text")
                } description: {
                    Text("\(readmeFileName) is empty.")
                } actions: {
                    Button("Edit \(readmeFileName)") {
                        beginEditing()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ReadmePreview(
                    markdown: markdown,
                    projectDirectory: projectDirectory,
                    wrapsInScrollView: true
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("README")
        .background {
            // Hidden shortcut keeps the raw Markdown editor accessible without showing the pencil toolbar button.
            Button {
                showingRawEditor = true
            } label: {
                EmptyView()
            }
            .keyboardShortcut("m", modifiers: [.command, .shift])
            .disabled(isEditing)
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityIdentifier("readme-raw-edit-button")
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    if isEditing {
                        if hasUnsavedChanges {
                            saveEdits(exitAfterSave: true)
                        } else {
                            exitEditing()
                        }
                    } else {
                        beginEditing()
                    }
                } label: {
                    Image(systemName: isEditing ? "checkmark.circle" : "doc.richtext")
                }
                .help(isEditing ? "Save and finish editing" : "Edit \(readmeFileName)")
                .disabled(errorMessage != nil)
                .accessibilityIdentifier("readme-inline-edit-button")
            }
        }
        .onAppear {
            editorController.projectDirectory = projectDirectory
            loadReadme()
        }
        .onChange(of: projectDirectory) { _, newDirectory in
            editorController.projectDirectory = newDirectory
            exitEditing()
            loadReadme()
        }
        .alert("Discard unsaved changes?", isPresented: $showingDiscardAlert) {
            Button("Keep Editing", role: .cancel) {}
            Button("Discard", role: .destructive) {
                exitEditing()
            }
        } message: {
            Text("Your edits to \(readmeFileName) haven't been saved yet.")
        }
        .sheet(isPresented: $showingAssetsManager) {
            DocumentationAssetsSheet(
                projectDirectory: projectDirectory,
                liveDocumentationContent: isEditing ? editedMarkdown : markdown,
                targetDocumentFileName: readmeFileName,
                sheetTitle: "Manage README Images",
                onRewriteDocumentationContent: { updatedContent in
                    applyRewrittenContent(updatedContent)
                }
            )
        }
        .sheet(isPresented: $showingRawEditor) {
            ReadmeEditorView(
                projectDirectory: projectDirectory,
                repoTitle: repoTitle,
                fileName: readmeFileName,
                editorTitle: "Edit \(readmeFileName)"
            ) {
                loadReadme()
            }
        }
    }

    private var inlineEditorView: some View {
        RichReadmeEditorWorkspace(
            projectDirectory: projectDirectory,
            controller: editorController,
            editedMarkdown: $editedMarkdown,
            hasUnsavedChanges: $hasUnsavedChanges,
            statusMessage: $statusMessage,
            showMarkdownSource: $showMarkdownSource,
            sourceSyncRevision: $sourceSyncRevision,
            editorRevision: editorRevision,
            minSheetHeight: 360,
            onManageAssets: { showingAssetsManager = true },
            onCancel: requestCancelEditing,
            onSave: { saveEdits(exitAfterSave: false) },
            onSaveAndDone: { saveEdits(exitAfterSave: true) }
        )
    }

    private func loadReadme() {
        let rootURL = URL(fileURLWithPath: projectDirectory)
        let fm = FileManager.default
        let resolvedName = resolvedReadmeFileName(in: projectDirectory)
        let url = rootURL.appendingPathComponent(resolvedName)

        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else {
            readmeFileName = "README.md"
            markdown = ""
            fileExists = false
            errorMessage = nil
            return
        }

        do {
            let content = try String(contentsOf: url, encoding: .utf8)
            readmeFileName = resolvedName
            markdown = content
            fileExists = true
            errorMessage = nil
        } catch {
            readmeFileName = resolvedName
            markdown = ""
            fileExists = true
            errorMessage = error.localizedDescription
        }
    }

    private func beginEditing() {
        editorController.projectDirectory = projectDirectory
        if fileExists {
            editedMarkdown = markdown
            hasUnsavedChanges = false
        } else {
            readmeFileName = "README.md"
            editedMarkdown = starterReadmeMarkdown(for: repoTitle)
            hasUnsavedChanges = true
        }
        statusMessage = nil
        editorRevision = UUID()
        isEditing = true
    }

    private func requestCancelEditing() {
        if hasUnsavedChanges {
            showingDiscardAlert = true
        } else {
            exitEditing()
        }
    }

    private func exitEditing() {
        isEditing = false
        editedMarkdown = ""
        hasUnsavedChanges = false
        statusMessage = nil
    }

    private func saveEdits(exitAfterSave: Bool) {
        do {
            try editedMarkdown.write(to: readmeURL, atomically: true, encoding: .utf8)
            markdown = editedMarkdown
            fileExists = true
            errorMessage = nil
            hasUnsavedChanges = false
            statusMessage = "Saved"
            if exitAfterSave {
                exitEditing()
            }
        } catch {
            statusMessage = "Save failed: \(error.localizedDescription)"
        }
    }

    private func applyRewrittenContent(_ updatedContent: String) {
        do {
            try updatedContent.write(to: readmeURL, atomically: true, encoding: .utf8)
            markdown = updatedContent
            fileExists = true
            if isEditing {
                editedMarkdown = updatedContent
                hasUnsavedChanges = false
                editorRevision = UUID()
            }
            statusMessage = "Updated duplicate image references"
        } catch {
            statusMessage = "Failed to update image references: \(error.localizedDescription)"
        }
    }
}

struct RichReadmeEditorWorkspace: View {
    let projectDirectory: String
    let controller: RichMarkdownEditorController
    @Binding var editedMarkdown: String
    @Binding var hasUnsavedChanges: Bool
    @Binding var statusMessage: String?
    @Binding var showMarkdownSource: Bool
    @Binding var sourceSyncRevision: Int
    let editorRevision: UUID
    let minSheetHeight: CGFloat
    var onManageAssets: (() -> Void)? = nil
    let onCancel: () -> Void
    let onSave: () -> Void
    let onSaveAndDone: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            RichMarkdownFormattingBar(
                controller: controller,
                hasUnsavedChanges: hasUnsavedChanges,
                statusMessage: statusMessage,
                onManageAssets: onManageAssets,
                showMarkdownSource: $showMarkdownSource,
                onCancel: onCancel,
                onSave: onSave,
                onSaveAndDone: onSaveAndDone
            )
            Divider()

            if showMarkdownSource {
                HSplitView {
                    markdownSourcePane
                        .frame(minWidth: 260, idealWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
                    richEditorScrollPane
                        .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                richEditorScrollPane
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var markdownSourcePane: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Label("Markdown", systemImage: "chevron.left.forwardslash.chevron.right")
                    .font(.caption)
                    .fontWeight(.medium)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.65))

            Divider()

            LiveMarkdownSourceEditor(
                text: Binding(
                    get: { editedMarkdown },
                    set: { newValue in
                        guard editedMarkdown != newValue else { return }
                        editedMarkdown = newValue
                        hasUnsavedChanges = true
                        statusMessage = nil
                        sourceSyncRevision += 1
                    }
                )
            )
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private var richEditorScrollPane: some View {
        ScrollView {
            RichMarkdownDocumentView(
                initialMarkdown: editedMarkdown,
                projectDirectory: projectDirectory,
                controller: controller,
                autoFocus: !showMarkdownSource,
                externalMarkdown: editedMarkdown,
                externalMarkdownRevision: sourceSyncRevision,
                onMarkdownChange: { updatedMarkdown in
                    editedMarkdown = updatedMarkdown
                    hasUnsavedChanges = true
                    statusMessage = nil
                }
            )
            .id(editorRevision)
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
            .frame(maxWidth: 880, minHeight: minSheetHeight, alignment: .topLeading)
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
    }
}

private struct LiveMarkdownSourceEditor: NSViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor
        guard let textView = scrollView.documentView as? NSTextView else { return scrollView }

        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.usesFindBar = true
        textView.font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        textView.textColor = .textColor
        textView.backgroundColor = .textBackgroundColor
        textView.textContainerInset = NSSize(width: 12, height: 14)
        textView.isHorizontallyResizable = false
        textView.textContainer?.widthTracksTextView = true
        textView.string = text
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        context.coordinator.text = $text

        guard textView.string != text else { return }
        let savedOrigin = scrollView.contentView.bounds.origin
        let savedSelection = textView.selectedRange()
        context.coordinator.isApplyingExternalUpdate = true
        textView.string = text
        let newLength = (text as NSString).length
        let clampedLocation = min(savedSelection.location, newLength)
        let clampedLength = min(savedSelection.length, max(0, newLength - clampedLocation))
        textView.setSelectedRange(NSRange(location: clampedLocation, length: clampedLength))
        scrollView.contentView.scroll(to: savedOrigin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        context.coordinator.isApplyingExternalUpdate = false
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        var isApplyingExternalUpdate: Bool = false

        init(text: Binding<String>) {
            self.text = text
        }

        func textDidChange(_ notification: Notification) {
            guard !isApplyingExternalUpdate,
                  let textView = notification.object as? NSTextView else { return }
            text.wrappedValue = textView.string
        }
    }
}

struct RichReadmeEditorSheet: View {
    let projectDirectory: String
    let repoTitle: String
    var fileName: String? = nil
    var editorTitle: String? = nil
    let onSave: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var resolvedFileName: String = "README.md"
    @State private var editorController = RichMarkdownEditorController()
    @State private var editedMarkdown: String = ""
    @State private var hasUnsavedChanges: Bool = false
    @State private var statusMessage: String? = nil
    @State private var editorRevision: UUID = UUID()
    @State private var showMarkdownSource: Bool = false
    @State private var sourceSyncRevision: Int = 0
    @State private var showingDiscardAlert: Bool = false
    @State private var showingAssetsManager: Bool = false
    @State private var showingRawEditor: Bool = false

    private var readmeURL: URL {
        URL(fileURLWithPath: projectDirectory).appendingPathComponent(resolvedFileName)
    }

    private var resolvedTitle: String {
        editorTitle ?? "Edit \(resolvedFileName)"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(resolvedTitle)
                        .font(.title2)
                        .bold()
                    Text(repoTitle)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding()
            .background {
                // Hidden shortcut keeps the raw Markdown editor accessible without showing the pencil button.
                Button {
                    showingRawEditor = true
                } label: {
                    EmptyView()
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityIdentifier("readme-sheet-raw-edit-button")
            }

            Divider()

            RichReadmeEditorWorkspace(
                projectDirectory: projectDirectory,
                controller: editorController,
                editedMarkdown: $editedMarkdown,
                hasUnsavedChanges: $hasUnsavedChanges,
                statusMessage: $statusMessage,
                showMarkdownSource: $showMarkdownSource,
                sourceSyncRevision: $sourceSyncRevision,
                editorRevision: editorRevision,
                minSheetHeight: 380,
                onManageAssets: { showingAssetsManager = true },
                onCancel: requestCancel,
                onSave: { saveReadme(closeAfterSave: false) },
                onSaveAndDone: { saveReadme(closeAfterSave: true) }
            )
        }
        .frame(minWidth: 920, minHeight: 640)
        .onAppear(perform: loadReadme)
        .alert("Discard unsaved changes?", isPresented: $showingDiscardAlert) {
            Button("Keep Editing", role: .cancel) {}
            Button("Discard", role: .destructive) {
                dismiss()
            }
        } message: {
            Text("Your edits to \(resolvedFileName) haven't been saved yet.")
        }
        .sheet(isPresented: $showingAssetsManager) {
            DocumentationAssetsSheet(
                projectDirectory: projectDirectory,
                liveDocumentationContent: editedMarkdown,
                targetDocumentFileName: resolvedFileName,
                sheetTitle: "Manage README Images",
                onRewriteDocumentationContent: { updatedContent in
                    applyRewrittenContent(updatedContent)
                }
            )
        }
        .sheet(isPresented: $showingRawEditor) {
            ReadmeEditorView(
                projectDirectory: projectDirectory,
                repoTitle: repoTitle,
                fileName: resolvedFileName,
                editorTitle: resolvedTitle
            ) {
                onSave()
                loadReadme()
            }
        }
    }

    private func loadReadme() {
        editorController.projectDirectory = projectDirectory
        resolvedFileName = fileName ?? resolvedReadmeFileName(in: projectDirectory)
        let url = readmeURL
        if FileManager.default.fileExists(atPath: url.path) {
            do {
                editedMarkdown = try String(contentsOf: url, encoding: .utf8)
                hasUnsavedChanges = false
                statusMessage = nil
            } catch {
                editedMarkdown = ""
                hasUnsavedChanges = false
                statusMessage = "Could not load \(resolvedFileName): \(error.localizedDescription)"
            }
        } else {
            editedMarkdown = starterReadmeMarkdown(for: repoTitle)
            hasUnsavedChanges = true
            statusMessage = nil
        }
        editorRevision = UUID()
    }

    private func requestCancel() {
        if hasUnsavedChanges {
            showingDiscardAlert = true
        } else {
            dismiss()
        }
    }

    private func saveReadme(closeAfterSave: Bool) {
        if !hasUnsavedChanges {
            if closeAfterSave {
                dismiss()
            }
            return
        }

        do {
            try editedMarkdown.write(to: readmeURL, atomically: true, encoding: .utf8)
            hasUnsavedChanges = false
            statusMessage = "Saved"
            onSave()
            if closeAfterSave {
                dismiss()
            }
        } catch {
            statusMessage = "Save failed: \(error.localizedDescription)"
        }
    }

    private func applyRewrittenContent(_ updatedContent: String) {
        do {
            try updatedContent.write(to: readmeURL, atomically: true, encoding: .utf8)
            editedMarkdown = updatedContent
            hasUnsavedChanges = false
            editorRevision = UUID()
            statusMessage = "Updated duplicate image references"
            onSave()
        } catch {
            statusMessage = "Failed to update image references: \(error.localizedDescription)"
        }
    }
}
