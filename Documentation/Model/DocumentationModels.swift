//
//  DocumentationModels.swift
//  Newgit
//

import Foundation
import SwiftUI
import AppKit

struct DocumentationSection: Identifiable, Equatable {
    let id: Int
    let sectionID: String?
    let title: String
    let content: String
}

enum DocumentationScrollAlignment: Equatable {
    case center
    case top
}

final class DocumentationScrollViewController {
    weak var scrollView: NSScrollView?

    @discardableResult
    func scroll(to targetRect: CGRect, alignment: DocumentationScrollAlignment = .center) -> Bool {
        guard let scrollView,
              let documentView = scrollView.documentView else {
            return false
        }

        let clipView = scrollView.contentView
        let contentHeight = documentView.bounds.height
        let visibleHeight = clipView.bounds.height
        let topInset = clipView.contentInsets.top
        let bottomInset = clipView.contentInsets.bottom
        let minY = -topInset
        let maxY = max(minY, contentHeight - visibleHeight + bottomInset)

        let rawFromTop: CGFloat
        switch alignment {
        case .center:
            rawFromTop = targetRect.midY - visibleHeight / 2
        case .top:
            rawFromTop = targetRect.minY - 24
        }
        let clampedFromTop = min(max(minY, rawFromTop), maxY)
        let desiredY: CGFloat
        if documentView.isFlipped {
            desiredY = clampedFromTop
        } else {
            desiredY = max(minY, maxY - clampedFromTop)
        }

        let destination = NSPoint(x: clipView.bounds.origin.x, y: desiredY)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            clipView.animator().setBoundsOrigin(destination)
        }
        scrollView.reflectScrolledClipView(clipView)
        return true
    }
}

struct DocumentationScrollViewFinder: NSViewRepresentable {
    let controller: DocumentationScrollViewController

    func makeNSView(context: Context) -> NSView {
        let view = ScrollViewProbeView()
        view.controller = controller
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let probe = nsView as? ScrollViewProbeView {
            probe.controller = controller
            probe.attachScrollView()
        }
    }

    private final class ScrollViewProbeView: NSView {
        weak var controller: DocumentationScrollViewController?

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            attachScrollView()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            attachScrollView()
        }

        func attachScrollView() {
            if let scrollView = enclosingScrollView {
                controller?.scrollView = scrollView
            } else {
                DispatchQueue.main.async { [weak self] in
                    guard let self, let scrollView = self.enclosingScrollView else { return }
                    self.controller?.scrollView = scrollView
                }
            }
        }
    }
}

struct DocumentationHighlightTarget: Equatable {
    let chunkID: Int
    let blockIndex: Int

    var anchorID: String {
        "doc-chunk-\(chunkID)-\(blockIndex)"
    }
}

struct DocumentationScrollRequest: Equatable {
    let token = UUID()
    let target: DocumentationHighlightTarget
    var alignment: DocumentationScrollAlignment = .center
}

enum DocumentationTableOfContentsMode: Equatable {
    case pages
    case subsections
}

enum DocumentationSearchMode: Equatable {
    case allPages
    case pageOnly
}

struct DocumentationSearchResult: Identifiable {
    let sectionIndex: Int
    let section: DocumentationSection
    let snippet: String?
    let rank: Int

    var id: Int { section.id }
}

struct DocumentationPageMatch: Identifiable {
    let target: DocumentationHighlightTarget
    let heading: String?
    let text: String

    var id: String { target.anchorID }
}

struct DocumentationEditableChunk: Identifiable, Equatable {
    enum Kind: Equatable {
        case markdown
        case directive(DocumentationContentChunk)
    }

    let id: Int
    var originalText: String
    var editedText: String
    let kind: Kind
    var isDirty: Bool
    var defaultBlockStyle: RichMarkdownBlockStyle = .body

    var isMarkdown: Bool {
        if case .markdown = kind { return true }
        return false
    }
}

enum DocumentationContentChunk: Identifiable, Equatable {
    case markdown(id: Int, text: String)
    case search(id: Int, placeholder: String, mode: DocumentationSearchMode)
    case tableOfContents(id: Int, title: String, mode: DocumentationTableOfContentsMode)

    var id: Int {
        switch self {
        case .markdown(let id, _): return id
        case .search(let id, _, _): return id
        case .tableOfContents(let id, _, _): return id
        }
    }
}

struct DocumentationAssetItem: Identifiable, Equatable {
    let url: URL
    let fileName: String
    let relativePath: String
    let byteCount: Int64
    let isImage: Bool
    let referencedBy: [String]
    let contentHash: String?
    let duplicateOf: String?

    var id: String { url.path }
    var isUnused: Bool { referencedBy.isEmpty }
    var isDuplicate: Bool { duplicateOf != nil }
    var hasExternalReferences: Bool {
        referencedBy.contains { $0 != DocumentationView.documentationFileName }
    }
}
