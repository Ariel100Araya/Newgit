//
//  DocumentationSheets.swift
//  Newgit
//

import SwiftUI

struct AddDocumentationRepoSheet: View {
    let repos: [SavedRepo]
    let fileName: String
    let onAdd: (SavedRepo) -> String?

    @Environment(\.dismiss) private var dismiss
    @State private var selectedRepoID: UUID? = nil
    @State private var searchText: String = ""
    @State private var errorMessage: String? = nil

    private var filteredRepos: [SavedRepo] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return repos }
        return repos.filter {
            $0.name.localizedCaseInsensitiveContains(query) ||
            $0.path.localizedCaseInsensitiveContains(query)
        }
    }

    private var selectedRepo: SavedRepo? {
        guard let id = selectedRepoID else { return nil }
        return repos.first(where: { $0.id == id })
    }

    private func folderExists(at path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Add Documentation")
                    .font(.title3)
                    .bold()
                Text("Choose a repository to create a \(fileName) file at its root.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if repos.count > 5 {
                TextField("Filter repositories…", text: $searchText)
                    .textFieldStyle(.roundedBorder)
            }

            Group {
                if repos.isEmpty {
                    ContentUnavailableView(
                        "All Repositories Have Documentation",
                        systemImage: "checkmark.circle",
                        description: Text("Every saved repository already has a \(fileName) file.")
                    )
                } else if filteredRepos.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                } else {
                    List(filteredRepos, id: \.id, selection: $selectedRepoID) { repo in
                        let exists = folderExists(at: repo.path)
                        HStack(spacing: 10) {
                            Image(systemName: exists ? "folder" : "exclamationmark.triangle")
                                .foregroundStyle(exists ? Color.accentColor : Color.orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(repo.name)
                                    .font(.callout)
                                    .fontWeight(.medium)
                                Text(exists
                                    ? (repo.path as NSString).abbreviatingWithTildeInPath
                                    : "Missing folder: \((repo.path as NSString).abbreviatingWithTildeInPath)")
                                    .font(.caption)
                                    .foregroundStyle(exists ? Color.secondary : Color.orange)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 2)
                        .tag(repo.id)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            selectedRepoID = repo.id
                            commitSelection()
                        }
                    }
                    .listStyle(.inset(alternatesRowBackgrounds: true))
                }
            }
            .frame(maxWidth: .infinity, minHeight: 220, maxHeight: 320)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.2), lineWidth: 1))

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Add Documentation") {
                    commitSelection()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(selectedRepo.map { !folderExists(at: $0.path) } ?? true)
            }
        }
        .padding()
        .frame(width: 480)
        .onChange(of: selectedRepoID) { _, _ in
            errorMessage = nil
        }
        .onAppear {
            if selectedRepoID == nil {
                selectedRepoID = repos.first(where: { folderExists(at: $0.path) })?.id ?? repos.first?.id
            }
        }
    }

    private func commitSelection() {
        guard let repo = selectedRepo else { return }
        if let error = onAdd(repo) {
            errorMessage = error
        } else {
            dismiss()
        }
    }
}

struct DocumentationSectionTabButton: View {
    let section: DocumentationSection
    let index: Int
    let totalCount: Int
    let isSelected: Bool
    let dragPrefix: String
    let onSelect: () -> Void
    let onMove: (_ sourceIndex: Int, _ destinationIndex: Int) -> Void

    @State private var isDropTargeted: Bool = false

    var body: some View {
        Button {
            onSelect()
        } label: {
            Text(section.title)
                .font(.subheadline)
                .fontWeight(isSelected ? .semibold : .regular)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    isSelected ? Color.accentColor.opacity(0.18) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 6)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.accentColor, lineWidth: isDropTargeted ? 2 : 0)
                )
                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
        }
        .buttonStyle(.plain)
        .help(section.sectionID.map { "#\($0) — Drag to reorder" } ?? "\(section.title) — Drag to reorder")
        .accessibilityIdentifier("documentation-section-\(index)")
        .draggable("\(dragPrefix)\(index)")
        .dropDestination(for: String.self) { items, _ in
            guard let payload = items.first,
                  payload.hasPrefix(dragPrefix),
                  let sourceIndex = Int(payload.dropFirst(dragPrefix.count)),
                  sourceIndex != index else {
                return false
            }
            onMove(sourceIndex, index)
            return true
        } isTargeted: { targeted in
            isDropTargeted = targeted
        }
        .contextMenu {
            if totalCount > 1 {
                Button {
                    onMove(index, index - 1)
                } label: {
                    Label("Move Left", systemImage: "arrow.left")
                }
                .disabled(index <= 0)

                Button {
                    onMove(index, index + 1)
                } label: {
                    Label("Move Right", systemImage: "arrow.right")
                }
                .disabled(index >= totalCount - 1)
            }
        }
    }
}

struct AddDocumentationSectionSheet: View {
    let existingIDs: Set<String>
    let onAdd: (_ title: String, _ sectionID: String?) -> String?

    @Environment(\.dismiss) private var dismiss
    @FocusState private var isTitleFocused: Bool
    @FocusState private var isIDFocused: Bool
    @State private var title: String = ""
    @State private var customID: String = ""
    @State private var hasEditedID: Bool = false
    @State private var errorMessage: String? = nil

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var resolvedID: String {
        let candidate = hasEditedID ? customID : title
        return DocumentationSectionParser.slugifySectionID(candidate)
    }

    private var hasDuplicateID: Bool {
        !trimmedTitle.isEmpty && existingIDs.contains(resolvedID.lowercased())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Add Section")
                    .font(.title3)
                    .bold()
                Text("Creates a new tab in this document.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Title")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("e.g. Getting Started", text: $title)
                    .textFieldStyle(.roundedBorder)
                    .focused($isTitleFocused)
                    .onChange(of: title) { _, newValue in
                        if !hasEditedID {
                            customID = newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? ""
                                : DocumentationSectionParser.slugifySectionID(newValue)
                        }
                        errorMessage = nil
                    }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Section ID (used for #links)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    Text("#")
                        .font(.callout.monospaced())
                        .foregroundStyle(.secondary)
                    TextField("getting-started", text: $customID)
                        .textFieldStyle(.roundedBorder)
                        .font(.callout.monospaced())
                        .focused($isIDFocused)
                        .onChange(of: customID) { _, _ in
                            if isIDFocused {
                                hasEditedID = true
                            }
                            errorMessage = nil
                        }
                }
                if hasDuplicateID {
                    Text("ID \"#\(resolvedID)\" is already used; a unique suffix will be added automatically.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Add Section") {
                    submit()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(trimmedTitle.isEmpty)
            }
        }
        .padding()
        .frame(width: 420)
        .onAppear {
            isTitleFocused = true
        }
    }

    private func submit() {
        guard !trimmedTitle.isEmpty else { return }
        if let error = onAdd(trimmedTitle, resolvedID) {
            errorMessage = error
        } else {
            dismiss()
        }
    }
}
