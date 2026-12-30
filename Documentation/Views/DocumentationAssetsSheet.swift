//
//  DocumentationAssetsSheet.swift
//  Newgit
//

import SwiftUI
import AppKit

struct DocumentationAssetsSheet: View {
    enum Filter: String, CaseIterable, Identifiable {
        case all = "All"
        case unused = "Unused"
        case duplicates = "Duplicates"
        case inUse = "In Use"

        var id: String { rawValue }
    }

    let projectDirectory: String
    let liveDocumentationContent: String
    var targetDocumentFileName: String = DocumentationView.documentationFileName
    var sheetTitle: String = "Manage Documentation Images"
    var onRewriteDocumentationContent: ((String) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var selectedFolderRelativePath: String = RichMarkdownImageImporter.defaultFolderName
    @State private var currentDocumentationContent: String = ""
    @State private var items: [DocumentationAssetItem] = []
    @State private var filter: Filter = .all
    @State private var showingTrashAllConfirmation: Bool = false
    @State private var showingDeduplicateConfirmation: Bool = false
    @State private var statusMessage: String? = nil

    private var availableFolders: [String] {
        var folders: [String] = [RichMarkdownImageImporter.defaultFolderName]
        if case .customFolder(let custom) = RichMarkdownImageImporter.savedOption(for: projectDirectory) {
            let trimmed = custom.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
            if !trimmed.isEmpty && !folders.contains(trimmed) {
                folders.append(trimmed)
            }
        }
        return folders
    }

    private var unusedItems: [DocumentationAssetItem] {
        items.filter(\.isUnused)
    }

    private var duplicateItems: [DocumentationAssetItem] {
        items.filter(\.isDuplicate)
    }

    private var removableDuplicates: [DocumentationAssetItem] {
        duplicateItems.filter { !$0.hasExternalReferences }
    }

    private var skippedExternalDuplicatesCount: Int {
        duplicateItems.count - removableDuplicates.count
    }

    private var filteredItems: [DocumentationAssetItem] {
        switch filter {
        case .all: return items
        case .unused: return items.filter(\.isUnused)
        case .duplicates: return items.filter(\.isDuplicate)
        case .inUse: return items.filter { !$0.isUnused }
        }
    }

    private var totalBytes: Int64 {
        items.reduce(0) { $0 + $1.byteCount }
    }

    private var unusedBytes: Int64 {
        unusedItems.reduce(0) { $0 + $1.byteCount }
    }

    private var duplicateBytes: Int64 {
        duplicateItems.reduce(0) { $0 + $1.byteCount }
    }

    private var removableDuplicateBytes: Int64 {
        removableDuplicates.reduce(0) { $0 + $1.byteCount }
    }

    private var selectedFolderURL: URL {
        URL(fileURLWithPath: projectDirectory).appendingPathComponent(selectedFolderRelativePath, isDirectory: true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(sheetTitle)
                        .font(.title3)
                        .bold()
                    Text(summaryLine)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Rescan folder")
            }

            HStack(spacing: 10) {
                if availableFolders.count > 1 {
                    Picker("Folder", selection: $selectedFolderRelativePath) {
                        ForEach(availableFolders, id: \.self) { folder in
                            Text("\(folder)/").tag(folder)
                        }
                    }
                    .frame(maxWidth: 220)
                    .onChange(of: selectedFolderRelativePath) { _, _ in
                        refresh()
                    }
                } else {
                    Label("\(selectedFolderRelativePath)/", systemImage: "folder")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Picker("Filter", selection: $filter) {
                    ForEach(Filter.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }
            .fixedSize(horizontal: false, vertical: true)

            Group {
                if items.isEmpty {
                    ContentUnavailableView(
                        "No Files Found",
                        systemImage: "photo.on.rectangle.angled",
                        description: Text("Images saved to \(selectedFolderRelativePath)/ will appear here.")
                    )
                } else if filteredItems.isEmpty {
                    ContentUnavailableView(
                        emptyFilterTitle,
                        systemImage: emptyFilterSymbol,
                        description: Text(emptyFilterDescription)
                    )
                } else {
                    List(filteredItems) { item in
                        assetRow(item)
                    }
                    .listStyle(.inset(alternatesRowBackgrounds: true))
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 280)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.2), lineWidth: 1))

            if let statusMessage {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button("Show in Finder") {
                    if FileManager.default.fileExists(atPath: selectedFolderURL.path) {
                        NSWorkspace.shared.activateFileViewerSelecting([selectedFolderURL])
                    } else {
                        NSWorkspace.shared.open(URL(fileURLWithPath: projectDirectory))
                    }
                }

                Spacer()

                Button("Remove Duplicates (\(removableDuplicates.count))") {
                    showingDeduplicateConfirmation = true
                }
                .disabled(removableDuplicates.isEmpty)

                Button("Move Unused to Trash (\(unusedItems.count))", role: .destructive) {
                    showingTrashAllConfirmation = true
                }
                .disabled(unusedItems.isEmpty)

                Button("Done") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .frame(width: 680)
        .onAppear {
            currentDocumentationContent = liveDocumentationContent
            refresh()
        }
        .alert("Move \(unusedItems.count) unused file(s) to Trash?", isPresented: $showingTrashAllConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Move to Trash", role: .destructive) {
                trash(unusedItems)
            }
        } message: {
            Text("This will move \(formattedBytes(unusedBytes)) of unreferenced files from \(selectedFolderRelativePath)/ to the Trash. You can restore them from Trash anytime.")
        }
        .alert("Remove \(removableDuplicates.count) duplicate file(s)?", isPresented: $showingDeduplicateConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Remove Duplicates", role: .destructive) {
                deduplicate(removableDuplicates)
            }
        } message: {
            Text(deduplicateConfirmationMessage)
        }
    }

    private var emptyFilterTitle: String {
        switch filter {
        case .all: return "No Files Found"
        case .unused: return "No Unused Files"
        case .duplicates: return "No Duplicate Files"
        case .inUse: return "No Referenced Files"
        }
    }

    private var emptyFilterSymbol: String {
        switch filter {
        case .all: return "photo.on.rectangle.angled"
        case .unused, .duplicates: return "checkmark.circle"
        case .inUse: return "doc.text.magnifyingglass"
        }
    }

    private var emptyFilterDescription: String {
        switch filter {
        case .all:
            return "Images saved to \(selectedFolderRelativePath)/ will appear here."
        case .unused:
            return "Every file in \(selectedFolderRelativePath)/ is referenced by your docs."
        case .duplicates:
            return "No files in \(selectedFolderRelativePath)/ share identical SHA-256 content."
        case .inUse:
            return "None of the files in \(selectedFolderRelativePath)/ are currently referenced."
        }
    }

    private var deduplicateConfirmationMessage: String {
        var message = "This will move \(formattedBytes(removableDuplicateBytes)) of duplicate files from \(selectedFolderRelativePath)/ to the Trash and update references in \(DocumentationView.documentationFileName) to point to the kept copy."
        if skippedExternalDuplicatesCount > 0 {
            message += " \(skippedExternalDuplicatesCount) duplicate(s) referenced by other files will be skipped."
        }
        return message
    }

    private var summaryLine: String {
        var parts = [
            "\(items.count) \(items.count == 1 ? "file" : "files") (\(formattedBytes(totalBytes)))",
            "\(unusedItems.count) unused (\(formattedBytes(unusedBytes)))"
        ]
        if !duplicateItems.isEmpty {
            parts.append("\(duplicateItems.count) duplicate (\(formattedBytes(duplicateBytes)))")
        }
        return parts.joined(separator: " · ")
    }

    private func assetRow(_ item: DocumentationAssetItem) -> some View {
        HStack(spacing: 12) {
            Group {
                if item.isImage, let img = NSImage(contentsOf: item.url) {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "doc")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 42, height: 42)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.fileName)
                        .font(.callout)
                        .fontWeight(.medium)
                        .lineLimit(1)
                    Text(item.isUnused ? "Unused" : "In use")
                        .font(.caption2)
                        .fontWeight(.semibold)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            item.isUnused ? Color.orange.opacity(0.18) : Color.green.opacity(0.16),
                            in: Capsule()
                        )
                        .foregroundStyle(item.isUnused ? Color.orange : Color.green)
                    if item.isDuplicate {
                        Text("Duplicate")
                            .font(.caption2)
                            .fontWeight(.semibold)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.purple.opacity(0.16), in: Capsule())
                            .foregroundStyle(Color.purple)
                    }
                }
                Text(subtitle(for: item))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Button {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.borderless)
            .help("Reveal in Finder")

            Button(role: .destructive) {
                trash([item])
            } label: {
                Image(systemName: "trash")
                    .foregroundStyle(item.isUnused ? Color.red : Color.secondary)
            }
            .buttonStyle(.borderless)
            .help(item.isUnused ? "Move to Trash" : "Move to Trash (currently referenced)")
        }
        .padding(.vertical, 2)
    }

    private func subtitle(for item: DocumentationAssetItem) -> String {
        var parts = [formattedBytes(item.byteCount)]
        if let canonicalName = item.duplicateOf {
            parts.append("Duplicate of \(canonicalName)")
        }
        if !item.isUnused {
            parts.append("Used in \(item.referencedBy.joined(separator: ", "))")
        }
        return parts.joined(separator: " · ")
    }

    private func refresh() {
        items = DocumentationAssetsManager.scan(
            projectDirectory: projectDirectory,
            folderRelativePath: selectedFolderRelativePath,
            liveDocumentationContent: currentDocumentationContent,
            targetDocumentFileName: targetDocumentFileName
        )
    }

    private func trash(_ targets: [DocumentationAssetItem]) {
        let result = DocumentationAssetsManager.moveToTrash(targets, projectDirectory: projectDirectory)
        if result.errors.isEmpty {
            statusMessage = "Moved \(result.trashedCount) \(result.trashedCount == 1 ? "file" : "files") to Trash."
        } else {
            statusMessage = result.errors.joined(separator: " · ")
        }
        refresh()
    }

    private func deduplicate(_ targets: [DocumentationAssetItem]) {
        let result = DocumentationAssetsManager.deduplicateAndTrash(
            duplicates: targets,
            allItems: items,
            liveDocumentationContent: currentDocumentationContent,
            projectDirectory: projectDirectory,
            targetDocumentFileName: targetDocumentFileName
        )
        if let rewritten = result.rewrittenContent {
            currentDocumentationContent = rewritten
            onRewriteDocumentationContent?(rewritten)
        }

        var messages: [String] = []
        if result.trashedCount > 0 {
            var msg = "Moved \(result.trashedCount) duplicate \(result.trashedCount == 1 ? "file" : "files") to Trash"
            if result.rewrittenContent != nil {
                msg += " and updated \(targetDocumentFileName)"
            }
            messages.append(msg + ".")
        }
        if !result.skippedExternalFiles.isEmpty {
            messages.append("Skipped \(result.skippedExternalFiles.count) referenced externally: \(result.skippedExternalFiles.joined(separator: ", ")).")
        }
        if !result.errors.isEmpty {
            messages.append(result.errors.joined(separator: " · "))
        }
        statusMessage = messages.isEmpty ? "No duplicate files were removed." : messages.joined(separator: " ")
        refresh()
    }

    private func formattedBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}
