//
//  DocumentationInlineEditingViews.swift
//  Newgit
//

import SwiftUI

struct InlineEditableBlockContainer<Content: View>: View {
    let chunkID: Int
    let isFirst: Bool
    let isLast: Bool
    let placesControlsInHeader: Bool
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onRemove: () -> Void
    let onDropBlock: (Int) -> Void
    @ViewBuilder let content: (AnyView) -> Content

    @State private var isHovered: Bool = false
    @State private var isDropTargeted: Bool = false

    private var dragPayload: String {
        "newgit-doc-block:\(chunkID)"
    }

    var body: some View {
        let headerControls = placesControlsInHeader ? AnyView(actionStrip) : AnyView(EmptyView())

        content(headerControls)
            .overlay(alignment: .topTrailing) {
                if !placesControlsInHeader {
                    actionStrip
                        .padding(.top, 6)
                        .padding(.trailing, 6)
                }
            }
            .overlay(alignment: .top) {
                if isDropTargeted {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(Color.accentColor)
                        .frame(height: 3)
                        .padding(.horizontal, 12)
                        .transition(.opacity)
                }
            }
            .onHover { hovering in
                withAnimation(.easeInOut(duration: 0.12)) {
                    isHovered = hovering
                }
            }
            .dropDestination(for: String.self) { items, _ in
                guard let payload = items.first,
                      let draggedID = Self.parseDragPayload(payload) else {
                    return false
                }
                onDropBlock(draggedID)
                return true
            } isTargeted: { targeted in
                withAnimation(.easeInOut(duration: 0.1)) {
                    isDropTargeted = targeted
                }
            }
    }

    private var actionStrip: some View {
        HStack(spacing: 2) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
                .help("Drag to reorder block")
                .draggable(dragPayload) {
                    Label("Move block", systemImage: "line.3.horizontal")
                        .font(.caption)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3), lineWidth: 1))
                }
                .accessibilityIdentifier("inline-block-drag-\(chunkID)")

            controlButton(
                systemImage: "chevron.up",
                help: "Move block up",
                isDisabled: isFirst,
                identifier: "inline-block-up-\(chunkID)",
                action: onMoveUp
            )
            controlButton(
                systemImage: "chevron.down",
                help: "Move block down",
                isDisabled: isLast,
                identifier: "inline-block-down-\(chunkID)",
                action: onMoveDown
            )

            Divider()
                .frame(height: 12)
                .padding(.horizontal, 2)

            controlButton(
                systemImage: "trash",
                help: "Remove block",
                isDestructive: true,
                identifier: "inline-block-remove-\(chunkID)",
                action: onRemove
            )
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.95), in: Capsule())
        .overlay(
            Capsule()
                .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.06), radius: 3, y: 1)
        .opacity(isHovered ? 1 : 0)
        .allowsHitTesting(isHovered)
    }

    private func controlButton(
        systemImage: String,
        help: String,
        isDisabled: Bool = false,
        isDestructive: Bool = false,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isDestructive ? Color.red.opacity(0.85) : (isDisabled ? Color.secondary.opacity(0.4) : Color.secondary))
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .help(help)
        .accessibilityIdentifier(identifier)
    }

    private static func parseDragPayload(_ payload: String) -> Int? {
        let prefix = "newgit-doc-block:"
        guard payload.hasPrefix(prefix) else { return nil }
        return Int(payload.dropFirst(prefix.count))
    }
}

enum InlineBlockInsertOption {
    case textBlock
    case codeSnippet
    case image
    case tableOfContentsPages
    case tableOfContentsSubsections
    case searchAllPages
    case searchCurrentPage
}

struct InlineBlockInsertBar: View {
    let onSelect: (InlineBlockInsertOption) -> Void
    @State private var isHovered: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            Rectangle()
                .fill(Color.secondary.opacity(isHovered ? 0.25 : 0.1))
                .frame(height: 1)

            Menu {
                Button {
                    onSelect(.textBlock)
                } label: {
                    Label("Text block", systemImage: "text.alignleft")
                }

                Button {
                    onSelect(.codeSnippet)
                } label: {
                    Label("Code snippet", systemImage: "curlybraces")
                }

                Button {
                    onSelect(.image)
                } label: {
                    Label("Image", systemImage: "photo")
                }

                Divider()

                Menu {
                    Button {
                        onSelect(.tableOfContentsPages)
                    } label: {
                        Label("All pages", systemImage: "doc.on.doc")
                    }
                    Button {
                        onSelect(.tableOfContentsSubsections)
                    } label: {
                        Label("Subsections on this page", systemImage: "list.bullet.indent")
                    }
                } label: {
                    Label("Table of contents", systemImage: "list.bullet.rectangle")
                }

                Menu {
                    Button {
                        onSelect(.searchAllPages)
                    } label: {
                        Label("Search all pages", systemImage: "doc.text.magnifyingglass")
                    }
                    Button {
                        onSelect(.searchCurrentPage)
                    } label: {
                        Label("Search this page", systemImage: "magnifyingglass")
                    }
                } label: {
                    Label("Search bar", systemImage: "magnifyingglass")
                }
            } label: {
                Label("Add", systemImage: "plus")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(isHovered ? Color.accentColor : Color.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        isHovered ? Color.accentColor.opacity(0.1) : Color(nsColor: .controlBackgroundColor).opacity(0.8),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule()
                            .stroke(isHovered ? Color.accentColor.opacity(0.35) : Color.secondary.opacity(0.2), lineWidth: 1)
                    )
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Insert a block below")
            .accessibilityIdentifier("inline-editor-add-block-button")

            Rectangle()
                .fill(Color.secondary.opacity(isHovered ? 0.25 : 0.1))
                .frame(height: 1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
    }
}
