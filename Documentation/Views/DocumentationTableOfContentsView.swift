//
//  DocumentationTableOfContentsView.swift
//  Newgit
//

import SwiftUI

struct DocumentationTableOfContentsView: View {
    let title: String
    let mode: DocumentationTableOfContentsMode
    let sections: [DocumentationSection]
    let currentSectionChunks: [DocumentationContentChunk]
    let currentSectionIndex: Int
    let onSelectSection: (Int) -> Void
    let onSelectSubsection: (DocumentationHighlightTarget) -> Void

    private var subsectionItems: [(chunkID: Int, heading: ReadmePreviewHeading)] {
        guard mode == .subsections else { return [] }
        var items: [(chunkID: Int, heading: ReadmePreviewHeading)] = []
        for chunk in currentSectionChunks {
            guard case .markdown(let chunkID, let text) = chunk else { continue }
            for heading in ReadmePreview.headings(in: text) {
                items.append((chunkID: chunkID, heading: heading))
            }
        }
        return items
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: mode == .subsections ? "list.bullet.indent" : "list.bullet.rectangle")
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.semibold)
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 2)

            Divider()
                .padding(.horizontal, 10)

            switch mode {
            case .pages:
                pagesList
            case .subsections:
                subsectionsList
            }
        }
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
        )
        .accessibilityIdentifier(
            mode == .subsections
                ? "documentation-toc-subsections"
                : "documentation-toc-pages"
        )
    }

    @ViewBuilder
    private var pagesList: some View {
        VStack(alignment: .leading, spacing: 2) {
            if sections.isEmpty {
                Text("No pages available")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
            } else {
                ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                    let isCurrent = index == currentSectionIndex
                    Button {
                        NSApp.keyWindow?.makeFirstResponder(nil)
                        onSelectSection(index)
                    } label: {
                        HStack(spacing: 8) {
                            Text("\(index + 1).")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                                .frame(minWidth: 18, alignment: .trailing)
                            Text(section.title)
                                .font(.callout)
                                .fontWeight(isCurrent ? .semibold : .regular)
                                .foregroundStyle(isCurrent ? Color.accentColor : Color.primary)
                            if let sectionID = section.sectionID {
                                Text("#\(sectionID)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if isCurrent {
                                Text("Current")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            isCurrent ? Color.accentColor.opacity(0.12) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("documentation-toc-page-\(index)")
                }
            }
        }
    }

    @ViewBuilder
    private var subsectionsList: some View {
        let items = subsectionItems
        let minLevel = items.map(\.heading.level).min() ?? 1

        VStack(alignment: .leading, spacing: 2) {
            if items.isEmpty {
                Text("No subsections on this page")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
            } else {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    let relativeDepth = max(0, item.heading.level - minLevel)
                    let indent = CGFloat(relativeDepth) * 14
                    let target = DocumentationHighlightTarget(
                        chunkID: item.chunkID,
                        blockIndex: item.heading.blockIndex
                    )
                    Button {
                        NSApp.keyWindow?.makeFirstResponder(nil)
                        onSelectSubsection(target)
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(relativeDepth == 0 ? Color.accentColor.opacity(0.75) : Color.secondary.opacity(0.5))
                                .frame(width: relativeDepth == 0 ? 5 : 4, height: relativeDepth == 0 ? 5 : 4)
                            Text(item.heading.title)
                                .font(.callout)
                                .fontWeight(relativeDepth == 0 ? .medium : .regular)
                                .foregroundStyle(relativeDepth == 0 ? .primary : .secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer()
                        }
                        .padding(.leading, 10 + indent)
                        .padding(.trailing, 10)
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("documentation-toc-subsection-\(index)")
                }
            }
        }
    }
}
