//
//  DocumentationSearchTagParser.swift
//  Newgit
//

import Foundation

enum DocumentationSearchTagParser {
    private enum DirectiveKind {
        case search
        case tableOfContents
    }

    private struct DirectiveMatch {
        let kind: DirectiveKind
        let result: NSTextCheckingResult
        let fullRange: Range<String.Index>
    }

    private static let searchTagRegex = try? NSRegularExpression(
        pattern: #"<search(?:\s+((?:"[^"]*"|'[^']*'|[^>"'/])*?))?\s*(?:/>|>(?:\s*</search\s*>)?)"#,
        options: [.caseInsensitive]
    )
    private static let tableOfContentsTagRegex = try? NSRegularExpression(
        pattern: #"<tableofcontents(?:\s+((?:"[^"]*"|'[^']*'|[^>"'/])*?))?\s*(?:/>|>(?:\s*</tableofcontents\s*>)?)"#,
        options: [.caseInsensitive]
    )
    private static let placeholderAttributeRegex = try? NSRegularExpression(
        pattern: #"\bplaceholder\s*=\s*(?:"([^"]*)"|'([^']*)')"#,
        options: [.caseInsensitive]
    )
    private static let titleAttributeRegex = try? NSRegularExpression(
        pattern: #"\btitle\s*=\s*(?:"([^"]*)"|'([^']*)')"#,
        options: [.caseInsensitive]
    )
    private static let modeAttributeRegex = try? NSRegularExpression(
        pattern: #"\bmode\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))"#,
        options: [.caseInsensitive]
    )
    private static let defaultAllPagesPlaceholder = "Search pages..."
    private static let defaultPageOnlyPlaceholder = "Search this page..."
    private static let defaultPagesTOCTitle = "Table of Contents"
    private static let defaultSubsectionsTOCTitle = "On This Page"

    static func chunks(from markdown: String) -> [DocumentationContentChunk] {
        editableChunks(from: markdown).map { entry in
            switch entry.kind {
            case .markdown:
                return .markdown(id: entry.id, text: entry.originalText)
            case .directive(let displayChunk):
                return displayChunk
            }
        }
    }

    static func editableChunks(from markdown: String) -> [DocumentationEditableChunk] {
        var result: [DocumentationEditableChunk] = []
        var markdownLines: [String] = []
        var isInCodeBlock = false
        var nextID = 0

        func flushMarkdown() {
            let text = trimBlankOuterLines(markdownLines).joined(separator: "\n")
            if !text.isEmpty {
                result.append(
                    DocumentationEditableChunk(
                        id: nextID,
                        originalText: text,
                        editedText: text,
                        kind: .markdown,
                        isDirty: false
                    )
                )
                nextID += 1
            }
            markdownLines.removeAll()
        }

        for rawLine in markdown.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                isInCodeBlock.toggle()
                markdownLines.append(rawLine)
                continue
            }

            if isInCodeBlock {
                markdownLines.append(rawLine)
                continue
            }

            var remaining = rawLine
            var foundDirective = false

            while let directive = nextDirective(in: remaining) {
                foundDirective = true
                let before = String(remaining[..<directive.fullRange.lowerBound])
                if !before.trimmingCharacters(in: .whitespaces).isEmpty {
                    markdownLines.append(before)
                }
                flushMarkdown()

                let rawDirective = String(remaining[directive.fullRange])
                let attributeString: String?
                if directive.result.range(at: 1).location != NSNotFound,
                   let attrRange = Range(directive.result.range(at: 1), in: remaining) {
                    attributeString = String(remaining[attrRange])
                } else {
                    attributeString = nil
                }

                let displayChunk: DocumentationContentChunk
                switch directive.kind {
                case .search:
                    let mode = extractMode(from: attributeString)
                    let defaultPlaceholder = mode == .pageOnly
                        ? defaultPageOnlyPlaceholder
                        : defaultAllPagesPlaceholder
                    let placeholder = extractPlaceholder(from: attributeString) ?? defaultPlaceholder
                    displayChunk = .search(id: nextID, placeholder: placeholder, mode: mode)
                case .tableOfContents:
                    let mode = extractTableOfContentsMode(from: attributeString)
                    let defaultTitle = mode == .subsections
                        ? defaultSubsectionsTOCTitle
                        : defaultPagesTOCTitle
                    let title = extractTitle(from: attributeString) ?? defaultTitle
                    displayChunk = .tableOfContents(id: nextID, title: title, mode: mode)
                }
                result.append(
                    DocumentationEditableChunk(
                        id: nextID,
                        originalText: rawDirective,
                        editedText: rawDirective,
                        kind: .directive(displayChunk),
                        isDirty: false
                    )
                )
                nextID += 1

                remaining = String(remaining[directive.fullRange.upperBound...])
            }

            if !foundDirective {
                markdownLines.append(rawLine)
            } else if !remaining.trimmingCharacters(in: .whitespaces).isEmpty {
                markdownLines.append(remaining)
            }
        }

        flushMarkdown()
        return result
    }

    static func reconstructMarkdown(from chunks: [DocumentationEditableChunk]) -> String {
        chunks
            .map { chunk -> String in
                if case .directive = chunk.kind {
                    return chunk.originalText
                }
                return chunk.isDirty ? chunk.editedText : chunk.originalText
            }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
    }

    static func strippingSearchTags(from markdown: String) -> String {
        var outputLines: [String] = []
        var isInCodeBlock = false
        let directiveRegexes = [searchTagRegex, tableOfContentsTagRegex].compactMap { $0 }

        for rawLine in markdown.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                isInCodeBlock.toggle()
                outputLines.append(rawLine)
                continue
            }

            if isInCodeBlock {
                outputLines.append(rawLine)
                continue
            }

            var cleaned = rawLine
            for regex in directiveRegexes {
                let range = NSRange(cleaned.startIndex..., in: cleaned)
                cleaned = regex.stringByReplacingMatches(in: cleaned, options: [], range: range, withTemplate: "")
            }
            if !cleaned.trimmingCharacters(in: .whitespaces).isEmpty {
                outputLines.append(cleaned)
            }
        }

        return outputLines.joined(separator: "\n")
    }

    private static func nextDirective(in text: String) -> DirectiveMatch? {
        var earliest: DirectiveMatch?

        let candidates: [(DirectiveKind, NSRegularExpression?)] = [
            (.search, searchTagRegex),
            (.tableOfContents, tableOfContentsTagRegex)
        ]

        for (kind, regex) in candidates {
            guard let match = firstMatch(regex, in: text),
                  let fullRange = Range(match.range, in: text) else {
                continue
            }
            if let current = earliest {
                if match.range.location < current.result.range.location {
                    earliest = DirectiveMatch(kind: kind, result: match, fullRange: fullRange)
                }
            } else {
                earliest = DirectiveMatch(kind: kind, result: match, fullRange: fullRange)
            }
        }

        return earliest
    }

    private static func firstMatch(_ regex: NSRegularExpression?, in text: String) -> NSTextCheckingResult? {
        guard let regex else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        return regex.firstMatch(in: text, options: [], range: range)
    }

    private static func extractMode(from attributeString: String?) -> DocumentationSearchMode {
        guard let value = extractModeValue(from: attributeString), value == "pageonly" else {
            return .allPages
        }
        return .pageOnly
    }

    private static func extractTableOfContentsMode(from attributeString: String?) -> DocumentationTableOfContentsMode {
        guard let value = extractModeValue(from: attributeString), value == "subsections" else {
            return .pages
        }
        return .subsections
    }

    private static func extractModeValue(from attributeString: String?) -> String? {
        guard let attributeString, let match = firstMatch(modeAttributeRegex, in: attributeString) else {
            return nil
        }
        for group in [1, 2, 3] {
            let nsRange = match.range(at: group)
            if nsRange.location != NSNotFound,
               let range = Range(nsRange, in: attributeString) {
                return String(attributeString[range])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
            }
        }
        return nil
    }

    private static func extractPlaceholder(from attributeString: String?) -> String? {
        extractQuotedAttribute(matching: placeholderAttributeRegex, in: attributeString)
    }

    private static func extractTitle(from attributeString: String?) -> String? {
        extractQuotedAttribute(matching: titleAttributeRegex, in: attributeString)
    }

    private static func extractQuotedAttribute(
        matching regex: NSRegularExpression?,
        in attributeString: String?
    ) -> String? {
        guard let attributeString, let match = firstMatch(regex, in: attributeString) else {
            return nil
        }
        for group in [1, 2] {
            let nsRange = match.range(at: group)
            if nsRange.location != NSNotFound,
               let range = Range(nsRange, in: attributeString) {
                let value = String(attributeString[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty {
                    return value
                }
            }
        }
        return nil
    }

    private static func trimBlankOuterLines(_ lines: [String]) -> [String] {
        var start = 0
        var end = lines.count
        while start < end && lines[start].trimmingCharacters(in: .whitespaces).isEmpty {
            start += 1
        }
        while end > start && lines[end - 1].trimmingCharacters(in: .whitespaces).isEmpty {
            end -= 1
        }
        return Array(lines[start..<end])
    }
}
