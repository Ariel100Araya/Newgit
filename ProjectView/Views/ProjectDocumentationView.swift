//
//  ProjectDocumentationView.swift
//  Newgit
//

import SwiftUI

struct ProjectDocumentationView: View {
    let repo: SavedRepo
    let sectionIndex: Int?
    let hasDocumentationFile: Bool
    let onCreateDocumentation: () -> String?
    let onSectionsChanged: ([DocumentationSection]) -> Void

    @State private var creationError: String? = nil

    var body: some View {
        if hasDocumentationFile {
            DocumentationView(
                standaloneRepoID: repo.id,
                initialSectionIndex: sectionIndex,
                onSectionsChanged: onSectionsChanged
            )
            .id("\(repo.id.uuidString)-\(sectionIndex ?? -1)")
        } else {
            ContentUnavailableView {
                Label("No Documentation Found", systemImage: "book.closed")
            } description: {
                Text("Add a \(DocumentationView.documentationFileName) file to the root of \(repo.name) to view and edit docs here.")
                if let creationError {
                    Text(creationError)
                        .foregroundStyle(.red)
                }
            } actions: {
                Button {
                    creationError = onCreateDocumentation()
                } label: {
                    Label("Create \(DocumentationView.documentationFileName)", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("Documentation")
        }
    }
}
