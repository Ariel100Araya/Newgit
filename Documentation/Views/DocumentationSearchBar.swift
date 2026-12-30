//
//  DocumentationSearchBar.swift
//  Newgit
//

import SwiftUI
import AppKit

struct DocumentationSearchBar: View {
    let placeholder: String
    let mode: DocumentationSearchMode
    let sections: [DocumentationSection]
    let currentSectionChunks: [DocumentationContentChunk]
    let currentSectionIndex: Int
    let activeTarget: DocumentationHighlightTarget?
    let onSelectSection: (Int, String?) -> Void
    let onSelectPageMatch: (String, DocumentationHighlightTarget) -> Void
    let onClearHighlight: () -> Void

    @State private var query: String = ""
    @State private var suppressClearOnQueryReset: Bool = false
    @FocusState private var isSearchFieldFocused: Bool

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var pageResults: [DocumentationSearchResult] {
        guard mode == .allPages, !trimmedQuery.isEmpty else { return [] }
        let needle = trimmedQuery.lowercased()

        return sections.enumerated().compactMap { index, section in
            let titleMatches = section.title.lowercased().contains(needle)
            let idMatches = section.sectionID?.lowercased().contains(needle) ?? false
            let plainContent = DocumentationSearchTagParser.strippingSearchTags(from: section.content)
            let contentMatches = plainContent.lowercased().contains(needle)

            guard titleMatches || idMatches || contentMatches else {
                return nil
            }

            let rank: Int
            if titleMatches {
                rank = 0
            } else if idMatches {
                rank = 1
            } else {
                rank = 2
            }

            let snippet = contentMatches ? makeSnippet(in: plainContent, matching: trimmedQuery) : nil
            return DocumentationSearchResult(
                sectionIndex: index,
                section: section,
                snippet: snippet,
                rank: rank
            )
        }
        .sorted { lhs, rhs in
            if lhs.rank != rhs.rank {
                return lhs.rank < rhs.rank
            }
            return lhs.sectionIndex < rhs.sectionIndex
        }
    }

    private var currentPageMatches: [DocumentationPageMatch] {
        guard mode == .pageOnly, !trimmedQuery.isEmpty else { return [] }
        var matches: [DocumentationPageMatch] = []
        var latestHeading: String? = nil

        for chunk in currentSectionChunks {
            guard case .markdown(let chunkID, let text) = chunk else { continue }
            for match in ReadmePreview.matches(in: text, query: trimmedQuery) {
                if let heading = match.heading {
                    latestHeading = heading
                }
                matches.append(
                    DocumentationPageMatch(
                        target: DocumentationHighlightTarget(chunkID: chunkID, blockIndex: match.blockIndex),
                        heading: match.heading ?? latestHeading,
                        text: match.text
                    )
                )
            }
        }

        return matches
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField(placeholder, text: $query)
                    .textFieldStyle(.plain)
                    .focused($isSearchFieldFocused)
                    .onChange(of: query) { _, newValue in
                        if suppressClearOnQueryReset {
                            suppressClearOnQueryReset = false
                            return
                        }
                        if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            onClearHighlight()
                        }
                    }
                    .onSubmit {
                        if mode == .allPages, let first = pageResults.first {
                            let matchQuery = first.snippet != nil ? trimmedQuery : nil
                            suppressClearOnQueryReset = true
                            resignSearchFocus()
                            onSelectSection(first.sectionIndex, matchQuery)
                            query = ""
                        } else if mode == .pageOnly, let first = currentPageMatches.first {
                            resignSearchFocus()
                            onSelectPageMatch(trimmedQuery, first.target)
                        }
                    }
                    .accessibilityIdentifier(
                        mode == .pageOnly
                            ? "documentation-page-search-field"
                            : "documentation-inline-search-field"
                    )
                if !query.isEmpty {
                    Button {
                        suppressClearOnQueryReset = false
                        query = ""
                        onClearHighlight()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Clear search")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
            )

            if !trimmedQuery.isEmpty {
                Group {
                    if mode == .pageOnly {
                        pageOnlyResultsView
                    } else {
                        allPagesResultsView
                    }
                }
                .padding(.vertical, 4)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
                )
            }
        }
    }

    @ViewBuilder
    private var allPagesResultsView: some View {
        VStack(alignment: .leading, spacing: 2) {
            if pageResults.isEmpty {
                Text("No matching pages")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            } else {
                ForEach(pageResults) { result in
                    Button {
                        let matchQuery = result.snippet != nil ? trimmedQuery : nil
                        suppressClearOnQueryReset = true
                        resignSearchFocus()
                        onSelectSection(result.sectionIndex, matchQuery)
                        query = ""
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Image(systemName: "doc.text")
                                    .foregroundStyle(.secondary)
                                Text(result.section.title)
                                    .fontWeight(.medium)
                                if let sectionID = result.section.sectionID {
                                    Text("#\(sectionID)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if result.sectionIndex == currentSectionIndex {
                                    Text("Current")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            if let snippet = result.snippet {
                                Text(highlightedText(snippet, matching: trimmedQuery))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("documentation-search-result-\(result.sectionIndex)")
                }
            }
        }
    }

    @ViewBuilder
    private var pageOnlyResultsView: some View {
        VStack(alignment: .leading, spacing: 2) {
            if currentPageMatches.isEmpty {
                Text("No matches on this page")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            } else {
                Text("\(currentPageMatches.count) \(currentPageMatches.count == 1 ? "match" : "matches") on this page")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.top, 4)
                    .padding(.bottom, 2)

                ForEach(Array(currentPageMatches.enumerated()), id: \.element.id) { index, match in
                    let isActive = activeTarget == match.target
                    Button {
                        resignSearchFocus()
                        onSelectPageMatch(trimmedQuery, match.target)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            if let heading = match.heading {
                                Text(heading)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Text(highlightedText(match.text, matching: trimmedQuery))
                                .font(.callout)
                                .lineLimit(2)
                                .truncationMode(.tail)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            isActive ? Color.yellow.opacity(0.22) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("documentation-page-match-\(index)")
                }
            }
        }
    }

    private func resignSearchFocus() {
        isSearchFieldFocused = false
        NSApp.keyWindow?.makeFirstResponder(nil)
    }

    private func highlightedText(_ text: String, matching needle: String) -> AttributedString {
        var attributed = AttributedString(text)
        guard !needle.isEmpty else { return attributed }

        var searchStart = text.startIndex
        while searchStart < text.endIndex,
              let range = text.range(of: needle, options: .caseInsensitive, range: searchStart..<text.endIndex) {
            if let attrRange = Range(range, in: attributed) {
                attributed[attrRange].inlinePresentationIntent = .stronglyEmphasized
                attributed[attrRange].foregroundColor = .accentColor
            }
            searchStart = range.upperBound
        }
        return attributed
    }

    private func makeSnippet(in content: String, matching needle: String) -> String? {
        for rawLine in content.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty && trimmed.range(of: needle, options: .caseInsensitive) != nil {
                return trimmed
            }
        }
        return nil
    }
}
