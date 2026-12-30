//
//  ReleaseView.swift
//  Newgit
//
//  Created by Ariel Araya-Madrigal on 12/6/25.
//

import SwiftUI
#if os(macOS)
import AppKit
import UniformTypeIdentifiers
#endif
import ConfettiSwiftUI

struct ReleaseView: View {
    let projectDirectory: String
    @Environment(\.dismiss) private var dismiss

    @State private var tag: String = ""
    @State private var releaseTitle: String = ""
    @State private var notes: String = ""
    @State private var saveAsDraft: Bool = false
    @State private var selectedFiles: [URL] = []

    @State private var isCreating: Bool = false
    @State private var showOutput: Bool = false
    @State private var commandOutput: String = ""
    @State private var showErrorAlert: Bool = false
    @State private var errorSummary: String = ""

    // File importer flag (fallback to pick files)
    @State private var showFileImporter: Bool = false
    @State private var showMarkdownNotesEditor: Bool = false

    // Optimistic UI state: show a success panel immediately when release starts
    @State private var showSuccessView: Bool = false
    @State private var trigger: Int = 0 // for triggering confetti
    @FocusState private var tagFieldFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if showSuccessView {
                // Compact PushView-style success UI: show only the checkmark + message and confetti.
                VStack {
                    Image(systemName: "checkmark.circle")
                        .imageScale(.large)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.green)
                        .font(.largeTitle)
                        .padding()
                        .confettiCannon(trigger: $trigger)
                    Text(saveAsDraft ? "Draft saved!" : "It’s on it’s way!")
                        .padding()
                        .font(.system(.title2, weight: .bold))
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Create GitHub Release")
                                .font(.title2)
                                .bold()
                            Text("Publish a new release tag, notes, and optional assets to GitHub")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.bottom, 2)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Tag")
                                .font(.headline)
                            TextField("e.g. v1.0.0", text: $tag)
                                .textFieldStyle(.roundedBorder)
                                .focused($tagFieldFocused)
                                .onSubmit { createRelease() }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Title")
                                .font(.headline)
                            TextField("Optional release title", text: $releaseTitle)
                                .textFieldStyle(.roundedBorder)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Notes / Description")
                                    .font(.headline)
                                Spacer()
                                Button {
                                    showMarkdownNotesEditor = true
                                } label: {
                                    Label("Markdown Editor", systemImage: "doc.richtext")
                                }
                                .buttonStyle(.borderless)
                                .controlSize(.small)
                                .help("Edit release notes using the rich Markdown editor")
                            }
                            TextEditor(text: $notes)
                                .frame(minHeight: 72, maxHeight: 140)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(Color.gray.opacity(0.25))
                                )
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Toggle("Save as draft", isOn: $saveAsDraft)
                                .font(.headline)
                            Text("Draft releases stay unpublished until you're ready to publish them on GitHub.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        // Drag & drop area
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Assets")
                                .font(.headline)
                            ZStack {
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(Color.gray.opacity(0.3), lineWidth: 1.5)
                                    .background(
                                        Color(nsColor: .controlBackgroundColor).opacity(0.6),
                                        in: RoundedRectangle(cornerRadius: 8)
                                    )
                                    .frame(minHeight: 88)

                                VStack(spacing: 8) {
                                    if selectedFiles.isEmpty {
                                        Text("Drag and drop files here or click \"Add files…\"")
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                            .multilineTextAlignment(.center)
                                            .padding(.top, 8)
                                    } else {
                                        VStack(alignment: .leading, spacing: 6) {
                                            ForEach(selectedFiles, id: \.self) { url in
                                                HStack {
                                                    Image(nsImage: iconForFile(url))
                                                        .resizable()
                                                        .frame(width: 18, height: 18)
                                                    Text(url.lastPathComponent)
                                                        .lineLimit(1)
                                                        .truncationMode(.middle)
                                                    Spacer()
                                                    Button(action: { removeFile(url) }) {
                                                        Image(systemName: "xmark.circle")
                                                    }
                                                    .buttonStyle(.borderless)
                                                }
                                                .padding(.vertical, 2)
                                            }
                                        }
                                        .padding(.horizontal, 4)
                                    }

                                    HStack(spacing: 8) {
                                        Spacer()
                                        Button("Add files…") {
                                            showFileImporter = true
                                        }
                                        Button("Clear") {
                                            clearFiles()
                                        }
                                        .disabled(selectedFiles.isEmpty)
                                    }
                                }
                                .padding(12)
                            }
                            .onDrop(of: [UTType.fileURL.identifier as String], isTargeted: nil) { providers in
                                handleDrop(providers)
                            }
                        }

                        if showOutput {
                            Divider()
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("Command output")
                                        .font(.headline)
                                    Spacer()
                                    Button("Copy") { copyToPasteboard(commandOutput) }
                                }
                                ScrollView {
                                    Text(commandOutput)
                                        .font(.system(.body, design: .monospaced))
                                        .padding(10)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .frame(minHeight: 100, maxHeight: 220)
                                .background(
                                    Color(nsColor: .controlBackgroundColor),
                                    in: RoundedRectangle(cornerRadius: 8)
                                )
                            }
                        }
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                Divider()

                HStack(spacing: 10) {
                    if isCreating {
                        ProgressView()
                            .controlSize(.small)
                    }

                    Spacer()

                    Button("Cancel") {
                        dismiss()
                    }
                    .keyboardShortcut(.cancelAction)

                    Button(isCreating ? (saveAsDraft ? "Saving…" : "Creating…") : (saveAsDraft ? "Save Draft" : "Create Release")) {
                        createRelease()
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(isCreating || tag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
            }
        }
        .navigationTitle("Create GitHub Release")
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                for u in urls { addFile(u) }
            case .failure(let err):
                print("fileImporter error: \(err)")
            }
        }
        .alert(isPresented: $showErrorAlert) {
            Alert(title: Text("Release Failed"), message: Text(errorSummary), dismissButton: .default(Text("OK")))
        }
        .sheet(isPresented: $showMarkdownNotesEditor) {
            ReleaseNotesMarkdownEditorSheet(
                projectDirectory: projectDirectory,
                releaseTitle: releaseTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? (tag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "New Release" : tag)
                    : releaseTitle,
                notes: $notes
            )
        }
        .frame(minWidth: 500, idealWidth: 540, minHeight: 420)
    }

    // MARK: - File helpers
    private func addFile(_ url: URL) {
        guard !selectedFiles.contains(url) else { return }
        selectedFiles.append(url)
    }

    private func removeFile(_ url: URL) {
        selectedFiles.removeAll { $0 == url }
    }

    private func clearFiles() {
        selectedFiles.removeAll()
    }

    #if os(macOS)
    private func iconForFile(_ url: URL) -> NSImage {
        return NSWorkspace.shared.icon(forFile: url.path)
    }
    #endif

    private func copyToPasteboard(_ s: String) {
        #if os(macOS)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(s, forType: .string)
        #endif
    }

    // MARK: - Drag handling
    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var handled = false
        for prov in providers {
            if prov.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier as String) {
                prov.loadItem(forTypeIdentifier: UTType.fileURL.identifier as String, options: nil) { (item, error) in
                    if let err = error {
                        print("drop loadItem error: \(err)")
                        return
                    }
                    if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                        DispatchQueue.main.async { addFile(url) }
                    } else if let url = item as? URL {
                        DispatchQueue.main.async { addFile(url) }
                    } else if let nsurl = item as? NSURL, let url = nsurl as URL? {
                        DispatchQueue.main.async { addFile(url) }
                    }
                }
                handled = true
            }
        }
        return handled
    }

    // MARK: - Action
    private func createRelease() {
        // First ensure the Tag TextField loses focus so its in-progress edit is committed.
        // Prefer using SwiftUI's FocusState when available.
        tagFieldFocused = false

#if os(macOS)
        // Fallback: also ask AppKit to resign first responder to cover edge cases.
        DispatchQueue.main.async {
            NSApp.keyWindow?.makeFirstResponder(nil)
        }
#endif

        // Run the main action on the next runloop tick so the TextField can commit its value.
        DispatchQueue.main.async {
            guard !self.isCreating else { return }
            let t = self.tag.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { return }

            self.isCreating = true
            // Optimistic UI: hide the form and show the compact "it's on its way" view
            // immediately so the user sees the action is underway.
            self.showOutput = false
            self.commandOutput = ""
            withAnimation {
                self.showSuccessView = true
            }

            DispatchQueue.global(qos: .userInitiated).async {
                var args: [String] = ["release", "create", t]
                if self.saveAsDraft {
                    args.append("--draft")
                }
                if !self.releaseTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    args.append("--title")
                    args.append(self.releaseTitle)
                }
                if !self.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    args.append("--notes")
                    args.append(self.notes)
                }

                // Prepare assets in a unique temporary directory for this run. This lets us:
                // - create zip files named exactly like the original bundle (e.g. Newgit.app.zip)
                // - copy regular files into the temp dir so uploads originate from a single, unique location
                // This avoids using `--name` and prevents filename collisions when multiple releases run concurrently.
                let runTmpDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                var assetPaths: [String] = []
                do {
                    try FileManager.default.createDirectory(at: runTmpDir, withIntermediateDirectories: true, attributes: nil)
                } catch {
                    DispatchQueue.main.async {
                        self.isCreating = false
                        self.commandOutput = "Failed to create temporary directory: \(error.localizedDescription)"
                        self.showErrorAlert = true
                    }
                    return
                }

                for f in self.selectedFiles {
                    var isDir: ObjCBool = false
                    let exists = FileManager.default.fileExists(atPath: f.path, isDirectory: &isDir)

                    if !exists {
                        DispatchQueue.main.async {
                            self.commandOutput += "\nAsset not found: \(f.path). Skipping."
                        }
                        continue
                    }

                    if isDir.boolValue {
                        // Create a zip in the run temp dir named <bundle>.zip so GitHub will display that basename.
                        let zipName = "\(f.lastPathComponent).zip"
                        let zipURL = runTmpDir.appendingPathComponent(zipName)

                        // Zip from the bundle's parent so the archive contains the bundle directory
                        let proc = Process()
                        proc.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
                        proc.currentDirectoryURL = f.deletingLastPathComponent()
                        proc.arguments = ["-r", zipURL.path, f.lastPathComponent]

                        do {
                            try proc.run()
                            proc.waitUntilExit()
                            if proc.terminationStatus == 0 {
                                assetPaths.append(zipURL.path)
                            } else {
                                DispatchQueue.main.async {
                                    self.commandOutput += "\nFailed to zip \(f.lastPathComponent) (zip exit \(proc.terminationStatus)). Skipping this asset."
                                }
                            }
                        } catch {
                            DispatchQueue.main.async {
                                self.commandOutput += "\nError creating zip for \(f.lastPathComponent): \(error). Skipping this asset."
                            }
                        }
                    } else {
                        // Regular file - copy into the run tmp dir so it has the correct basename and uploads from a unique location
                        let dest = runTmpDir.appendingPathComponent(f.lastPathComponent)
                        do {
                            // Remove any existing file at destination then copy
                            if FileManager.default.fileExists(atPath: dest.path) {
                                try FileManager.default.removeItem(at: dest)
                            }
                            try FileManager.default.copyItem(at: f, to: dest)
                            assetPaths.append(dest.path)
                        } catch {
                            DispatchQueue.main.async {
                                self.commandOutput += "\nFailed to copy \(f.lastPathComponent) to temp dir: \(error). Skipping."
                            }
                        }
                    }
                }

                // Do not append asset paths to the create command. We create the release first
                // and upload assets individually so we can control their displayed names and
                // handle gh versions that don't support --name.

                // Run gh
                let createRes = runGHCommand(args, currentDirectory: self.projectDirectory)
                let createRaw = createRes.output.trimmingCharacters(in: .whitespacesAndNewlines)

                var uploadErrors: [String] = []
                if createRes.status == 0 {
                    for p in assetPaths {
                        let basename = URL(fileURLWithPath: p).lastPathComponent
                        // Upload using the file's basename as the asset name. We prepared files
                        // in a unique temp dir using the desired basenames, so `gh` will use
                        // that basename for the asset. Use --clobber to overwrite existing assets.
                        let upArgs: [String] = ["release", "upload", t, p, "--clobber"]
                        let upRes = runGHCommand(upArgs, currentDirectory: self.projectDirectory)
                        let upOut = upRes.output.trimmingCharacters(in: .whitespacesAndNewlines)
                        DispatchQueue.main.async {
                            self.commandOutput += "\n[upload \(basename)] \(upOut)"
                        }
                        if upRes.status != 0 {
                            uploadErrors.append("Failed to upload \(basename): exit \(upRes.status).")
                        }
                    }
                }

                // cleanup run temp directory
                try? FileManager.default.removeItem(at: runTmpDir)

                DispatchQueue.main.async {
                    self.isCreating = false

                    // Preserve create output and any appended per-upload output in the console
                    let currentUploadsOutput = self.commandOutput.trimmingCharacters(in: .whitespacesAndNewlines)
                    self.commandOutput = createRaw + (currentUploadsOutput.isEmpty ? "" : "\n" + currentUploadsOutput)

                    if createRes.status == 0 && uploadErrors.isEmpty {
                        self.showErrorAlert = false
                        // Release succeeded. Show confetti then dismiss after a short delay.
                        withAnimation {
                            self.trigger += 1 // fire confetti once
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            self.dismiss()
                        }
                    } else {
                        // Failure: hide the optimistic success view, show the form/console with details
                        self.showSuccessView = false
                        // ensure the console is visible so the user can see output
                        self.showOutput = true

                        // Build a concise error summary
                        if !uploadErrors.isEmpty {
                            self.errorSummary = uploadErrors.joined(separator: "\n")
                        } else if !createRaw.isEmpty {
                            self.errorSummary = createRaw
                        } else {
                            self.errorSummary = "gh returned an error (exit \(createRes.status))."
                        }
                        self.showErrorAlert = true
                    }
                }
            }
        }
    }
}

private struct ReleaseNotesMarkdownEditorSheet: View {
    let projectDirectory: String
    let releaseTitle: String
    @Binding var notes: String

    @Environment(\.dismiss) private var dismiss
    @State private var editorController = RichMarkdownEditorController()
    @State private var editedMarkdown: String = ""
    @State private var hasUnsavedChanges: Bool = false
    @State private var statusMessage: String? = nil
    @State private var showMarkdownSource: Bool = false
    @State private var sourceSyncRevision: Int = 0
    @State private var editorRevision: UUID = UUID()
    @State private var showingDiscardAlert: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Edit Release Notes")
                        .font(.title2)
                        .bold()
                    Text(releaseTitle)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding()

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
                minSheetHeight: 360,
                onManageAssets: nil,
                onCancel: requestCancel,
                onSave: { saveNotes(closeAfterSave: false) },
                onSaveAndDone: { saveNotes(closeAfterSave: true) }
            )
        }
        .frame(minWidth: 820, minHeight: 560)
        .onAppear {
            editorController.projectDirectory = projectDirectory
            editedMarkdown = notes
            hasUnsavedChanges = false
            statusMessage = nil
            editorRevision = UUID()
        }
        .alert("Discard unsaved changes?", isPresented: $showingDiscardAlert) {
            Button("Keep Editing", role: .cancel) {}
            Button("Discard", role: .destructive) {
                dismiss()
            }
        } message: {
            Text("Your edits to the release notes haven't been saved yet.")
        }
    }

    private func requestCancel() {
        if hasUnsavedChanges {
            showingDiscardAlert = true
        } else {
            dismiss()
        }
    }

    private func saveNotes(closeAfterSave: Bool) {
        notes = editedMarkdown
        hasUnsavedChanges = false
        statusMessage = "Applied"
        if closeAfterSave {
            dismiss()
        }
    }
}

#if DEBUG
struct ReleaseView_Previews: PreviewProvider {
    static var previews: some View {
        ReleaseView(projectDirectory: ".")
    }
}
#endif
