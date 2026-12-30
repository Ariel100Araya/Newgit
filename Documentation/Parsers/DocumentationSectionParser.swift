//
//  DocumentationSectionParser.swift
//  Newgit
//

import Foundation

enum DocumentationSectionParser {
    private static let openTagRegex = try? NSRegularExpression(
        pattern: #"<section(?:\s+([^>]*))?>"#,
        options: [.caseInsensitive]
    )
    private static let closeTagRegex = try? NSRegularExpression(
        pattern: #"</section\s*>"#,
        options: [.caseInsensitive]
    )
    private static let titleAttributeRegex = try? NSRegularExpression(
        pattern: #"(?:title|name)\s*=\s*(?:"([^"]*)"|'([^']*)')"#,
        options: [.caseInsensitive]
    )
    private static let idAttributeRegex = try? NSRegularExpression(
        pattern: #"\bid\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))"#,
        options: [.caseInsensitive]
    )

    static func parse(_ markdown: String) -> [DocumentationSection] {
        parseWithRanges(markdown).map(\.section)
    }

    static func replacingSectionContent(
        at targetIndex: Int,
        in markdown: String,
        with newContent: String
    ) -> String {
        let trimmedNew = trimBlankOuterLines(newContent.components(separatedBy: .newlines)).joined(separator: "\n")
        let parsed = parseWithRanges(markdown)
        guard parsed.indices.contains(targetIndex) else {
            return trimmedNew
        }
        guard let contentRange = parsed[targetIndex].contentRange else {
            return trimmedNew
        }
        var updated = markdown
        updated.replaceSubrange(contentRange, with: trimmedNew)
        return updated
    }

    static func slugifySectionID(_ raw: String) -> String {
        let lowered = raw.lowercased()
            .replacingOccurrences(of: " ", with: "-")
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        var cleaned = ""
        for scalar in lowered.unicodeScalars {
            let ch: Character = allowed.contains(scalar) ? Character(scalar) : "-"
            if ch == "-" && cleaned.last == "-" { continue }
            cleaned.append(ch)
        }
        let trimmed = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: "-_"))
        return trimmed.isEmpty ? "section" : trimmed
    }

    static func appendingSection(
        title: String,
        sectionID: String?,
        in markdown: String
    ) -> String {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveTitle = cleanTitle.isEmpty ? "New Section" : cleanTitle
        let parsed = parseWithRanges(markdown)
        let existingIDs = Set(parsed.compactMap { $0.section.sectionID?.lowercased() })

        let baseID = slugifySectionID(sectionID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? (sectionID ?? effectiveTitle) : effectiveTitle)
        var uniqueID = baseID
        var suffix = 2
        while existingIDs.contains(uniqueID.lowercased()) {
            uniqueID = "\(baseID)-\(suffix)"
            suffix += 1
        }

        let newBlock = """
        <section id="\(uniqueID)" title="\(escapedAttribute(effectiveTitle))">
        # \(effectiveTitle)

        </section>
        """

        let trimmedMarkdown = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedMarkdown.isEmpty else {
            return newBlock + "\n"
        }

        if parsed.contains(where: { $0.rawOpenTag != nil }) {
            return trimmedMarkdown + "\n\n" + newBlock + "\n"
        }

        let firstTitle = parsed.first?.section.title ?? "Overview"
        let firstID = uniqueID.lowercased() == slugifySectionID(firstTitle).lowercased()
            ? "\(slugifySectionID(firstTitle))-1"
            : slugifySectionID(firstTitle)
        let wrappedExisting = """
        <section id="\(firstID)" title="\(escapedAttribute(firstTitle))">
        \(trimmedMarkdown)
        </section>
        """
        return wrappedExisting + "\n\n" + newBlock + "\n"
    }

    static func movingSection(
        from sourceIndex: Int,
        to destinationIndex: Int,
        in markdown: String
    ) -> String? {
        var parsed = parseWithRanges(markdown)
        guard sourceIndex != destinationIndex,
              parsed.indices.contains(sourceIndex),
              parsed.indices.contains(destinationIndex) else {
            return nil
        }

        let moved = parsed.remove(at: sourceIndex)
        parsed.insert(moved, at: destinationIndex)

        let blocks = parsed.map { entry -> String in
            let openTag = entry.rawOpenTag ?? defaultOpenTag(for: entry.section)
            let body = entry.section.content
            if body.isEmpty {
                return "\(openTag)\n</section>"
            }
            return "\(openTag)\n\(body)\n</section>"
        }
        return blocks.joined(separator: "\n\n") + "\n"
    }

    private static func escapedAttribute(_ value: String) -> String {
        value.replacingOccurrences(of: "\"", with: "'")
    }

    private static func defaultOpenTag(for section: DocumentationSection) -> String {
        if let sectionID = section.sectionID, !sectionID.isEmpty {
            return "<section id=\"\(escapedAttribute(sectionID))\" title=\"\(escapedAttribute(section.title))\">"
        }
        return "<section title=\"\(escapedAttribute(section.title))\">"
    }

    private struct ParsedSectionEntry {
        let section: DocumentationSection
        let contentRange: Range<String.Index>?
        let rawOpenTag: String?
    }

    private static func parseWithRanges(_ markdown: String) -> [ParsedSectionEntry] {
        guard !markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return []
        }

        var rawSections: [(sectionID: String?, title: String?, rawOpenTag: String?, lines: [String], contentRange: Range<String.Index>?)] = []
        var currentLines: [String] = []
        var currentSectionID: String? = nil
        var currentTitle: String? = nil
        var currentRawOpenTag: String? = nil
        var currentRangeStart: String.Index? = nil
        var currentRangeEnd: String.Index? = nil
        var isInCodeBlock = false
        var hasFoundSectionTag = false

        func recordSlice(_ range: Range<String.Index>, text: String) {
            currentLines.append(text)
            guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            if currentRangeStart == nil {
                currentRangeStart = range.lowerBound
            }
            currentRangeEnd = range.upperBound
        }

        func flushCurrentSection() {
            let trimmedContent = trimBlankOuterLines(currentLines)
            if !trimmedContent.isEmpty {
                let range: Range<String.Index>?
                if let start = currentRangeStart, let end = currentRangeEnd, start <= end {
                    range = start..<end
                } else {
                    range = nil
                }
                rawSections.append((
                    sectionID: currentSectionID,
                    title: currentTitle,
                    rawOpenTag: currentRawOpenTag,
                    lines: trimmedContent,
                    contentRange: range
                ))
            }
            currentLines.removeAll()
            currentSectionID = nil
            currentTitle = nil
            currentRawOpenTag = nil
            currentRangeStart = nil
            currentRangeEnd = nil
        }

        var lineStart = markdown.startIndex
        while lineStart <= markdown.endIndex {
            let lineEnd = markdown[lineStart...].firstIndex(where: { $0.isNewline }) ?? markdown.endIndex
            let lineRange = lineStart..<lineEnd
            let rawLine = String(markdown[lineRange])
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") {
                isInCodeBlock.toggle()
                recordSlice(lineRange, text: rawLine)
            } else if isInCodeBlock {
                recordSlice(lineRange, text: rawLine)
            } else if let match = firstMatch(openTagRegex, in: rawLine),
                      let matchRange = Range(match.range, in: rawLine) {
                hasFoundSectionTag = true
                let openLower = markdown.index(lineStart, offsetBy: rawLine.distance(from: rawLine.startIndex, to: matchRange.lowerBound))
                let openUpper = markdown.index(lineStart, offsetBy: rawLine.distance(from: rawLine.startIndex, to: matchRange.upperBound))

                let beforeOpen = String(markdown[lineStart..<openLower])
                if !beforeOpen.trimmingCharacters(in: .whitespaces).isEmpty {
                    recordSlice(lineStart..<openLower, text: beforeOpen)
                }
                flushCurrentSection()

                currentRawOpenTag = String(rawLine[matchRange])

                let attributeString: String?
                if match.range(at: 1).location != NSNotFound,
                   let attrRange = Range(match.range(at: 1), in: rawLine) {
                    attributeString = String(rawLine[attrRange])
                } else {
                    attributeString = nil
                }
                currentSectionID = extractID(from: attributeString)
                currentTitle = extractTitle(from: attributeString)

                let remainder = String(markdown[openUpper..<lineEnd])
                if let closeMatch = firstMatch(closeTagRegex, in: remainder),
                   let closeRange = Range(closeMatch.range, in: remainder) {
                    let closeLower = markdown.index(openUpper, offsetBy: remainder.distance(from: remainder.startIndex, to: closeRange.lowerBound))
                    let inlineContent = String(markdown[openUpper..<closeLower])
                    if !inlineContent.trimmingCharacters(in: .whitespaces).isEmpty {
                        recordSlice(openUpper..<closeLower, text: inlineContent)
                    }
                    flushCurrentSection()
                } else if !remainder.trimmingCharacters(in: .whitespaces).isEmpty {
                    recordSlice(openUpper..<lineEnd, text: remainder)
                }
            } else if let closeMatch = firstMatch(closeTagRegex, in: rawLine),
                      let closeRange = Range(closeMatch.range, in: rawLine) {
                hasFoundSectionTag = true
                let closeLower = markdown.index(lineStart, offsetBy: rawLine.distance(from: rawLine.startIndex, to: closeRange.lowerBound))
                let closeUpper = markdown.index(lineStart, offsetBy: rawLine.distance(from: rawLine.startIndex, to: closeRange.upperBound))

                let beforeClose = String(markdown[lineStart..<closeLower])
                if !beforeClose.trimmingCharacters(in: .whitespaces).isEmpty {
                    recordSlice(lineStart..<closeLower, text: beforeClose)
                }
                flushCurrentSection()

                let afterClose = String(markdown[closeUpper..<lineEnd])
                if !afterClose.trimmingCharacters(in: .whitespaces).isEmpty {
                    recordSlice(closeUpper..<lineEnd, text: afterClose)
                }
            } else {
                recordSlice(lineRange, text: rawLine)
            }

            if lineEnd == markdown.endIndex {
                break
            }
            lineStart = markdown.index(after: lineEnd)
        }

        flushCurrentSection()

        if !hasFoundSectionTag {
            let trimmed = trimBlankOuterLines(markdown.components(separatedBy: .newlines))
            let fallbackTitle = firstHeading(in: trimmed) ?? "Overview"
            let section = DocumentationSection(id: 0, sectionID: nil, title: fallbackTitle, content: trimmed.joined(separator: "\n"))
            return [ParsedSectionEntry(section: section, contentRange: markdown.startIndex..<markdown.endIndex, rawOpenTag: nil)]
        }

        return rawSections.enumerated().map { index, entry in
            let title = nonEmpty(entry.title)
                ?? firstHeading(in: entry.lines)
                ?? "Section \(index + 1)"
            let section = DocumentationSection(
                id: index,
                sectionID: nonEmpty(entry.sectionID),
                title: title,
                content: entry.lines.joined(separator: "\n")
            )
            return ParsedSectionEntry(section: section, contentRange: entry.contentRange, rawOpenTag: entry.rawOpenTag)
        }
    }

    private static func firstMatch(_ regex: NSRegularExpression?, in text: String) -> NSTextCheckingResult? {
        guard let regex else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        return regex.firstMatch(in: text, options: [], range: range)
    }

    private static func extractTitle(from attributeString: String?) -> String? {
        guard let attributeString, let match = firstMatch(titleAttributeRegex, in: attributeString) else {
            return nil
        }
        for group in [1, 2] {
            let nsRange = match.range(at: group)
            if nsRange.location != NSNotFound, let range = Range(nsRange, in: attributeString) {
                return nonEmpty(String(attributeString[range]))
            }
        }
        return nil
    }

    private static func extractID(from attributeString: String?) -> String? {
        guard let attributeString, let match = firstMatch(idAttributeRegex, in: attributeString) else {
            return nil
        }
        for group in [1, 2, 3] {
            let nsRange = match.range(at: group)
            if nsRange.location != NSNotFound, let range = Range(nsRange, in: attributeString) {
                return nonEmpty(String(attributeString[range]))
            }
        }
        return nil
    }

    private static func nonEmpty(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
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

    private static func firstHeading(in lines: [String]) -> String? {
        var isInCodeBlock = false
        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                isInCodeBlock.toggle()
                continue
            }
            if isInCodeBlock { continue }

            let markerCount = line.prefix(while: { $0 == "#" }).count
            guard (1...6).contains(markerCount) else { continue }
            let markerEnd = line.index(line.startIndex, offsetBy: markerCount)
            guard markerEnd < line.endIndex, line[markerEnd] == " " else { continue }
            let title = String(line[line.index(after: markerEnd)...]).trimmingCharacters(in: .whitespaces)
            if !title.isEmpty {
                return title
            }
        }
        return nil
    }
}
