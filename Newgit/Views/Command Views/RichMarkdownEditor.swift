//
//  RichMarkdownEditor.swift
//  Newgit
//

import SwiftUI
import AppKit
import Observation
import UniformTypeIdentifiers
import CryptoKit

// MARK: - Custom AttributedString Keys

extension NSAttributedString.Key {
    static let markdownBlockKind = NSAttributedString.Key("com.newgit.markdown.blockKind")
    static let markdownListNumber = NSAttributedString.Key("com.newgit.markdown.listNumber")
    static let markdownInlineCode = NSAttributedString.Key("com.newgit.markdown.inlineCode")
    static let markdownLinkTarget = NSAttributedString.Key("com.newgit.markdown.linkTarget")
    static let markdownImageAlt = NSAttributedString.Key("com.newgit.markdown.imageAlt")
    static let markdownImageSource = NSAttributedString.Key("com.newgit.markdown.imageSource")
}

// MARK: - Block Style Model

enum RichMarkdownBlockStyle: String, CaseIterable, Identifiable {
    case body
    case heading1
    case heading2
    case heading3
    case heading4
    case bullet
    case numbered
    case quote
    case code

    var id: String { rawValue }

    var title: String {
        switch self {
        case .body: return "Normal text"
        case .heading1: return "Heading 1"
        case .heading2: return "Heading 2"
        case .heading3: return "Heading 3"
        case .heading4: return "Heading 4"
        case .bullet: return "Bulleted List"
        case .numbered: return "Numbered List"
        case .quote: return "Quote"
        case .code: return "Code Block"
        }
    }

    var rawKind: String {
        switch self {
        case .body: return "paragraph"
        case .heading1: return "h1"
        case .heading2: return "h2"
        case .heading3: return "h3"
        case .heading4: return "h4"
        case .bullet: return "bullet"
        case .numbered: return "numbered"
        case .quote: return "quote"
        case .code: return "code"
        }
    }

    init(rawKind: String?) {
        switch rawKind {
        case "h1": self = .heading1
        case "h2": self = .heading2
        case "h3": self = .heading3
        case "h4", "h5", "h6": self = .heading4
        case "bullet": self = .bullet
        case "numbered": self = .numbered
        case "quote": self = .quote
        case "code": self = .code
        default: self = .body
        }
    }

    var headingLevel: Int? {
        switch self {
        case .heading1: return 1
        case .heading2: return 2
        case .heading3: return 3
        case .heading4: return 4
        default: return nil
        }
    }

    static var menuCases: [RichMarkdownBlockStyle] {
        [.body, .heading1, .heading2, .heading3, .heading4]
    }
}

// MARK: - Shared Formatting Controller

@Observable
final class RichMarkdownEditorController {
    var currentStyle: RichMarkdownBlockStyle = .body
    var isBold: Bool = false
    var isItalic: Bool = false
    var isUnderline: Bool = false
    var isInlineCode: Bool = false
    var hasActiveEditor: Bool = false

    var projectDirectory: String = ""
    var showingLinkSheet: Bool = false
    var linkText: String = ""
    var linkURL: String = ""
    var pendingImageImport: PendingRichMarkdownImageImport? = nil

    fileprivate weak var activeTextView: RichMarkdownNSTextView?
    private var savedLinkSelection: NSRange = NSRange(location: 0, length: 0)

    func attach(_ textView: RichMarkdownNSTextView) {
        activeTextView = textView
        hasActiveEditor = true
        refreshSelectionState(from: textView)
    }

    func refreshSelectionState(from textView: RichMarkdownNSTextView) {
        guard activeTextView === textView else { return }
        guard let storage = textView.textStorage else { return }

        let selected = textView.selectedRange()
        let attrs: [NSAttributedString.Key: Any]
        if storage.length == 0 {
            attrs = textView.typingAttributes
        } else if selected.location < storage.length {
            attrs = storage.attributes(at: selected.location, effectiveRange: nil)
        } else {
            attrs = storage.attributes(at: max(0, storage.length - 1), effectiveRange: nil)
        }

        let rawKind = attrs[.markdownBlockKind] as? String
        let style = RichMarkdownBlockStyle(rawKind: rawKind)
        if currentStyle != style {
            currentStyle = style
        }

        let font = (attrs[.font] as? NSFont) ?? RichMarkdownCodec.font(for: rawKind ?? "paragraph")
        let traits = NSFontManager.shared.traits(of: font)
        isBold = traits.contains(.boldFontMask)
        isItalic = traits.contains(.italicFontMask)
        let underline = (attrs[.underlineStyle] as? Int) ?? 0
        isUnderline = underline != 0
        isInlineCode = (attrs[.markdownInlineCode] as? Bool) ?? false
    }

    func applyBlockStyle(_ style: RichMarkdownBlockStyle) {
        guard let textView = activeTextView else { return }
        textView.applyBlockStyle(style)
        refreshSelectionState(from: textView)
    }

    func toggleBold() {
        guard let textView = activeTextView else { return }
        textView.toggleFontTrait(.boldFontMask)
        refreshSelectionState(from: textView)
    }

    func toggleItalic() {
        guard let textView = activeTextView else { return }
        textView.toggleFontTrait(.italicFontMask)
        refreshSelectionState(from: textView)
    }

    func toggleUnderline() {
        guard let textView = activeTextView else { return }
        textView.toggleUnderlineAttribute()
        refreshSelectionState(from: textView)
    }

    func toggleInlineCode() {
        guard let textView = activeTextView else { return }
        textView.toggleInlineCodeAttribute()
        refreshSelectionState(from: textView)
    }

    func toggleList(_ listStyle: RichMarkdownBlockStyle) {
        guard let textView = activeTextView else { return }
        let target: RichMarkdownBlockStyle = currentStyle == listStyle ? .body : listStyle
        textView.applyBlockStyle(target)
        refreshSelectionState(from: textView)
    }

    func toggleQuote() {
        guard let textView = activeTextView else { return }
        let target: RichMarkdownBlockStyle = currentStyle == .quote ? .body : .quote
        textView.applyBlockStyle(target)
        refreshSelectionState(from: textView)
    }

    func toggleCodeBlock() {
        guard let textView = activeTextView else { return }
        let target: RichMarkdownBlockStyle = currentStyle == .code ? .body : .code
        textView.applyBlockStyle(target)
        refreshSelectionState(from: textView)
    }

    func prepareLinkSheet() {
        guard let textView = activeTextView else { return }
        let range = textView.selectedRange()
        savedLinkSelection = range
        if range.length > 0, let text = textView.textStorage?.attributedSubstring(from: range).string {
            linkText = text
        } else {
            linkText = ""
        }
        linkURL = ""
        showingLinkSheet = true
    }

    func insertLink() {
        guard let textView = activeTextView else {
            showingLinkSheet = false
            return
        }
        let cleanURL = linkURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanText = linkText.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayText = cleanText.isEmpty ? cleanURL : cleanText
        guard !cleanURL.isEmpty, !displayText.isEmpty else {
            showingLinkSheet = false
            return
        }
        textView.insertLink(text: displayText, target: cleanURL, replacingRange: savedLinkSelection)
        showingLinkSheet = false
        refreshSelectionState(from: textView)
    }

    func prepareImageImportFromPicker(onInsertMarkdown: ((String) -> Void)? = nil) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = "Choose Image"

        guard panel.runModal() == .OK,
              let url = panel.url,
              let image = NSImage(contentsOf: url) else {
            return
        }

        presentImageImport(
            image: image,
            sourceURL: url,
            suggestedAlt: RichMarkdownImageImporter.suggestedAltText(from: url),
            targetTextView: onInsertMarkdown == nil ? activeTextView : nil,
            insertionRange: onInsertMarkdown == nil ? activeTextView?.selectedRange() : nil,
            onInsertMarkdown: onInsertMarkdown
        )
    }

    func presentImageImport(
        image: NSImage,
        sourceURL: URL?,
        suggestedAlt: String,
        targetTextView: RichMarkdownNSTextView?,
        insertionRange: NSRange?,
        onInsertMarkdown: ((String) -> Void)? = nil
    ) {
        pendingImageImport = PendingRichMarkdownImageImport(
            sourceURL: sourceURL,
            image: image,
            suggestedAlt: suggestedAlt,
            targetTextView: targetTextView,
            insertionRange: insertionRange,
            onInsertMarkdown: onInsertMarkdown
        )
    }

    func completeImageImport(relativeMarkdownPath: String, altText: String) {
        guard let pending = pendingImageImport else { return }
        pendingImageImport = nil

        let cleanAlt = altText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let onInsertMarkdown = pending.onInsertMarkdown {
            onInsertMarkdown("![\(cleanAlt)](\(relativeMarkdownPath))")
            return
        }

        if let textView = pending.targetTextView ?? activeTextView {
            textView.insertImage(
                alt: cleanAlt,
                source: relativeMarkdownPath,
                projectDirectory: projectDirectory,
                at: pending.insertionRange
            )
            refreshSelectionState(from: textView)
        }
    }
}

// MARK: - Image Import Model & Storage Helper

struct PendingRichMarkdownImageImport: Identifiable {
    let id = UUID()
    let sourceURL: URL?
    let image: NSImage
    let suggestedAlt: String
    weak var targetTextView: RichMarkdownNSTextView?
    let insertionRange: NSRange?
    let onInsertMarkdown: ((String) -> Void)?
}

enum DocumentationHashManifest {
    static let fileName = "structure.newgit"
    static let currentVersion = 1

    struct Entry: Codable, Equatable {
        let sha256: String
        let byteCount: Int64
        let modifiedAt: Double
    }

    struct Manifest: Codable, Equatable {
        var version: Int = DocumentationHashManifest.currentVersion
        var images: [String: Entry] = [:]
    }

    static func manifestURL(in projectDirectory: String) -> URL {
        URL(fileURLWithPath: projectDirectory)
            .appendingPathComponent(RichMarkdownImageImporter.defaultFolderName, isDirectory: true)
            .appendingPathComponent(fileName)
    }

    static func load(from projectDirectory: String) -> Manifest {
        let url = manifestURL(in: projectDirectory)
        guard let data = try? Data(contentsOf: url),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
              manifest.version == currentVersion else {
            return Manifest()
        }
        return manifest
    }

    static func save(_ manifest: Manifest, in projectDirectory: String) {
        let url = manifestURL(in: projectDirectory)
        let folderURL = url.deletingLastPathComponent()
        let fm = FileManager.default
        if manifest.images.isEmpty && !fm.fileExists(atPath: url.path) {
            return
        }
        do {
            try fm.createDirectory(at: folderURL, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(manifest)
            try data.write(to: url, options: .atomic)
        } catch {
            // Cache write failures shouldn't block image imports or scanning.
        }
    }

    static func isValid(_ entry: Entry, byteCount: Int64, modifiedAt: Double) -> Bool {
        entry.byteCount == byteCount && abs(entry.modifiedAt - modifiedAt) < 0.001
    }

    static func relativeKey(for fileURL: URL, in projectDirectory: String) -> String {
        RichMarkdownImageImporter.relativePath(of: fileURL, inside: projectDirectory)
            ?? fileURL.lastPathComponent
    }

    static func cachedOrComputedHash(
        for fileURL: URL,
        relativeKey: String,
        byteCount: Int64,
        modifiedAt: Double,
        manifest: inout Manifest
    ) -> (hash: String, didMutate: Bool)? {
        if let entry = manifest.images[relativeKey],
           isValid(entry, byteCount: byteCount, modifiedAt: modifiedAt) {
            return (entry.sha256, false)
        }
        guard let computed = RichMarkdownImageImporter.sha256Hex(ofFileAt: fileURL) else {
            return nil
        }
        manifest.images[relativeKey] = Entry(
            sha256: computed,
            byteCount: byteCount,
            modifiedAt: modifiedAt
        )
        return (computed, true)
    }

    static func record(fileURL: URL, sha256: String, byteCount: Int64, in projectDirectory: String) {
        let values = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey])
        let modifiedAt = values?.contentModificationDate?.timeIntervalSince1970 ?? Date().timeIntervalSince1970
        let key = relativeKey(for: fileURL, in: projectDirectory)
        var manifest = load(from: projectDirectory)
        let entry = Entry(sha256: sha256, byteCount: byteCount, modifiedAt: modifiedAt)
        if manifest.images[key] != entry {
            manifest.images[key] = entry
            save(manifest, in: projectDirectory)
        }
    }

    static func remove(fileURLs: [URL], in projectDirectory: String) {
        guard !fileURLs.isEmpty else { return }
        var manifest = load(from: projectDirectory)
        var didMutate = false
        for url in fileURLs {
            let key = relativeKey(for: url, in: projectDirectory)
            if manifest.images.removeValue(forKey: key) != nil {
                didMutate = true
            }
        }
        if didMutate {
            save(manifest, in: projectDirectory)
        }
    }
}

enum RichMarkdownImageImporter {
    static let defaultFolderName = ".newgitdocs"
    private static let preferenceKey = "richMarkdownImageFolderByRepo"
    static let defaultMaxDimension: CGFloat = 1600
    static let defaultJPEGQuality: CGFloat = 0.68

    enum StorageOption: Equatable {
        case defaultFolder
        case customFolder(relativePath: String)

        var folderRelativePath: String {
            switch self {
            case .defaultFolder:
                return RichMarkdownImageImporter.defaultFolderName
            case .customFolder(let relativePath):
                let trimmed = relativePath.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
                return trimmed.isEmpty ? RichMarkdownImageImporter.defaultFolderName : trimmed
            }
        }
    }

    struct EncodedImage {
        let data: Data
        let fileExtension: String
        let isCompressedMediumQuality: Bool
    }

    struct SavedImageResult {
        let relativeMarkdownPath: String
        let fileURL: URL
        let byteCount: Int
        let contentHash: String
        let reusedExisting: Bool
    }

    static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func sha256Hex(ofFileAt url: URL) -> String? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
            return nil
        }
        return sha256Hex(of: data)
    }

    static func findExistingFile(
        matchingHash targetHash: String,
        byteCount: Int,
        in directory: URL,
        projectDirectory: String? = nil
    ) -> URL? {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        var manifest = projectDirectory.map { DocumentationHashManifest.load(from: $0) }
        var didMutateManifest = false
        defer {
            if didMutateManifest, let projectDirectory, let manifest {
                DocumentationHashManifest.save(manifest, in: projectDirectory)
            }
        }

        for url in entries {
            guard url.lastPathComponent != DocumentationHashManifest.fileName,
                  let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]),
                  values.isRegularFile == true,
                  values.fileSize == byteCount else {
                continue
            }

            let existingHash: String?
            if let projectDirectory, var loadedManifest = manifest {
                let key = DocumentationHashManifest.relativeKey(for: url, in: projectDirectory)
                let modifiedAt = values.contentModificationDate?.timeIntervalSince1970 ?? 0
                if let result = DocumentationHashManifest.cachedOrComputedHash(
                    for: url,
                    relativeKey: key,
                    byteCount: Int64(byteCount),
                    modifiedAt: modifiedAt,
                    manifest: &loadedManifest
                ) {
                    existingHash = result.hash
                    if result.didMutate {
                        didMutateManifest = true
                        manifest = loadedManifest
                    }
                } else {
                    existingHash = nil
                }
            } else {
                existingHash = sha256Hex(ofFileAt: url)
            }

            if existingHash == targetHash {
                return url
            }
        }
        return nil
    }

    static func savedOption(for projectDirectory: String) -> StorageOption {
        let map = UserDefaults.standard.dictionary(forKey: preferenceKey) as? [String: String] ?? [:]
        guard let stored = map[projectDirectory]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !stored.isEmpty,
              stored != defaultFolderName else {
            return .defaultFolder
        }
        return .customFolder(relativePath: stored)
    }

    static func saveOption(_ option: StorageOption, for projectDirectory: String) {
        var map = UserDefaults.standard.dictionary(forKey: preferenceKey) as? [String: String] ?? [:]
        switch option {
        case .defaultFolder:
            map[projectDirectory] = defaultFolderName
        case .customFolder(let relativePath):
            map[projectDirectory] = relativePath
        }
        UserDefaults.standard.set(map, forKey: preferenceKey)
    }

    static func isImageFileURL(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        let ext = url.pathExtension
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext) else { return false }
        return type.conforms(to: .image)
    }

    static func suggestedAltText(from url: URL?) -> String {
        guard let url else { return "image" }
        let base = url.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return base.isEmpty ? "image" : base
    }

    static func relativePath(of folderURL: URL, inside projectDirectory: String) -> String? {
        let rootPath = URL(fileURLWithPath: projectDirectory).standardizedFileURL.path
        let folderPath = folderURL.standardizedFileURL.path
        if folderPath == rootPath {
            return ""
        }
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        guard folderPath.hasPrefix(prefix) else {
            return nil
        }
        return String(folderPath.dropFirst(prefix.count))
    }

    static func originalByteCount(sourceURL: URL?, image: NSImage) -> Int? {
        if let sourceURL,
           let values = try? sourceURL.resourceValues(forKeys: [.fileSizeKey]),
           let size = values.fileSize {
            return size
        }
        return image.tiffRepresentation?.count
    }

    static func encode(
        image: NSImage,
        sourceURL: URL?,
        mediumQuality: Bool
    ) -> EncodedImage? {
        if !mediumQuality,
           let sourceURL,
           let originalData = try? Data(contentsOf: sourceURL) {
            let ext = sourceURL.pathExtension.lowercased()
            return EncodedImage(
                data: originalData,
                fileExtension: ext.isEmpty ? "png" : ext,
                isCompressedMediumQuality: false
            )
        }

        let targetMaxDimension: CGFloat = mediumQuality ? defaultMaxDimension : 4096
        let quality: CGFloat = mediumQuality ? defaultJPEGQuality : 0.9

        guard let resizedBitmap = makeBitmap(from: image, maxDimension: targetMaxDimension) else {
            return nil
        }

        if hasTransparentPixels(in: resizedBitmap) {
            guard let pngData = resizedBitmap.representation(using: .png, properties: [:]) else {
                return nil
            }
            return EncodedImage(
                data: pngData,
                fileExtension: "png",
                isCompressedMediumQuality: mediumQuality
            )
        }

        guard let jpegData = resizedBitmap.representation(
            using: .jpeg,
            properties: [.compressionFactor: quality]
        ) else {
            return nil
        }
        return EncodedImage(
            data: jpegData,
            fileExtension: "jpg",
            isCompressedMediumQuality: mediumQuality
        )
    }

    static func saveImage(
        _ image: NSImage,
        sourceURL: URL?,
        preferredName: String,
        option: StorageOption,
        projectDirectory: String,
        mediumQuality: Bool
    ) throws -> SavedImageResult {
        guard let encoded = encode(image: image, sourceURL: sourceURL, mediumQuality: mediumQuality) else {
            throw NSError(
                domain: "com.newgit.richmarkdown",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Could not encode the image data."]
            )
        }

        let folderRel = option.folderRelativePath
        let targetDirectory = URL(fileURLWithPath: projectDirectory)
            .appendingPathComponent(folderRel, isDirectory: true)
        try FileManager.default.createDirectory(at: targetDirectory, withIntermediateDirectories: true)

        let contentHash = sha256Hex(of: encoded.data)
        if let existingURL = findExistingFile(
            matchingHash: contentHash,
            byteCount: encoded.data.count,
            in: targetDirectory,
            projectDirectory: projectDirectory
        ) {
            let relativeMarkdownPath = folderRel.isEmpty
                ? existingURL.lastPathComponent
                : "\(folderRel)/\(existingURL.lastPathComponent)"
            return SavedImageResult(
                relativeMarkdownPath: relativeMarkdownPath,
                fileURL: existingURL,
                byteCount: encoded.data.count,
                contentHash: contentHash,
                reusedExisting: true
            )
        }

        let baseName = sanitizedFileName(preferredName)
        let destination = uniqueDestinationURL(
            baseName: baseName,
            fileExtension: encoded.fileExtension,
            in: targetDirectory
        )
        try encoded.data.write(to: destination, options: .atomic)
        DocumentationHashManifest.record(
            fileURL: destination,
            sha256: contentHash,
            byteCount: Int64(encoded.data.count),
            in: projectDirectory
        )

        let relativeMarkdownPath = folderRel.isEmpty
            ? destination.lastPathComponent
            : "\(folderRel)/\(destination.lastPathComponent)"
        return SavedImageResult(
            relativeMarkdownPath: relativeMarkdownPath,
            fileURL: destination,
            byteCount: encoded.data.count,
            contentHash: contentHash,
            reusedExisting: false
        )
    }

    private static func makeBitmap(from image: NSImage, maxDimension: CGFloat) -> NSBitmapImageRep? {
        var proposedRect = NSRect(origin: .zero, size: image.size)
        guard let cgImage = image.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil) else {
            return nil
        }

        let sourceWidth = CGFloat(cgImage.width)
        let sourceHeight = CGFloat(cgImage.height)
        guard sourceWidth > 0, sourceHeight > 0 else { return nil }

        let largestSide = max(sourceWidth, sourceHeight)
        let scale = largestSide > maxDimension ? maxDimension / largestSide : 1.0
        let targetWidth = max(1, Int((sourceWidth * scale).rounded()))
        let targetHeight = max(1, Int((sourceHeight * scale).rounded()))

        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: targetWidth,
            pixelsHigh: targetHeight,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .calibratedRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        bitmap.size = NSSize(width: targetWidth, height: targetHeight)

        NSGraphicsContext.saveGraphicsState()
        guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
            NSGraphicsContext.restoreGraphicsState()
            return nil
        }
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        let drawRect = NSRect(x: 0, y: 0, width: targetWidth, height: targetHeight)
        if let graphicsCG = context.cgContext as CGContext? {
            graphicsCG.draw(cgImage, in: drawRect)
        }
        NSGraphicsContext.restoreGraphicsState()
        return bitmap
    }

    private static func hasTransparentPixels(in bitmap: NSBitmapImageRep) -> Bool {
        guard let data = bitmap.bitmapData else { return false }
        let width = bitmap.pixelsWide
        let height = bitmap.pixelsHigh
        let bytesPerRow = bitmap.bytesPerRow
        let samples = bitmap.samplesPerPixel
        guard samples >= 4 else { return false }

        // Sample across the image so opaque RGBA screenshots can still compress as JPEG.
        let stepX = max(1, width / 64)
        let stepY = max(1, height / 64)
        for y in stride(from: 0, to: height, by: stepY) {
            let rowPtr = data.advanced(by: y * bytesPerRow)
            for x in stride(from: 0, to: width, by: stepX) {
                let alpha = rowPtr[x * samples + 3]
                if alpha < 250 {
                    return true
                }
            }
        }
        return false
    }

    private static func sanitizedFileName(_ name: String) -> String {
        let lower = name.lowercased()
            .replacingOccurrences(of: " ", with: "-")
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = lower.unicodeScalars
            .map { allowed.contains($0) ? Character($0) : "-" }
        var collapsed = ""
        for ch in cleaned {
            if ch == "-" && collapsed.last == "-" { continue }
            collapsed.append(ch)
        }
        let trimmed = collapsed.trimmingCharacters(in: CharacterSet(charactersIn: "-_"))
        return trimmed.isEmpty ? "image" : String(trimmed.prefix(48))
    }

    private static func uniqueDestinationURL(baseName: String, fileExtension: String, in folder: URL) -> URL {
        var candidate = folder.appendingPathComponent("\(baseName).\(fileExtension)")
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(baseName)-\(counter).\(fileExtension)")
            counter += 1
        }
        return candidate
    }
}

private struct RichMarkdownImageImportSheet: View {
    let pending: PendingRichMarkdownImageImport
    let projectDirectory: String
    let onCancel: () -> Void
    let onInsert: (_ relativePath: String, _ altText: String) -> Void

    @State private var altText: String = ""
    @State private var useCustomFolder: Bool = false
    @State private var customFolderRelativePath: String = "images"
    @State private var mediumQuality: Bool = true
    @State private var rememberChoice: Bool = true
    @State private var estimatedOutputText: String? = nil
    @State private var duplicateMatchPath: String? = nil
    @State private var errorMessage: String? = nil

    private var selectedOption: RichMarkdownImageImporter.StorageOption {
        useCustomFolder
            ? .customFolder(relativePath: customFolderRelativePath)
            : .defaultFolder
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add Image")
                .font(.headline)

            HStack(alignment: .top, spacing: 14) {
                Image(nsImage: pending.image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 120, height: 90)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25), lineWidth: 1))

                VStack(alignment: .leading, spacing: 8) {
                    TextField("Alt text (description)", text: $altText)
                        .textFieldStyle(.roundedBorder)

                    if let sizeSummary = estimatedOutputText {
                        Text(sizeSummary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if let duplicateMatchPath {
                        Label("Identical image already exists — will reuse \(duplicateMatchPath)", systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                            .lineLimit(2)
                    }

                    Toggle("Save as medium quality (recommended)", isOn: $mediumQuality)
                        .toggleStyle(.checkbox)
                        .font(.callout)
                        .onChange(of: mediumQuality) { _, _ in
                            refreshEstimate()
                        }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Save location")
                    .font(.subheadline)
                    .fontWeight(.medium)

                Picker("Save location", selection: $useCustomFolder) {
                    Text("Default folder (.\("newgitdocs")/)").tag(false)
                    Text("Custom folder inside repository").tag(true)
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                .onChange(of: useCustomFolder) { _, _ in
                    refreshEstimate()
                }

                if useCustomFolder {
                    HStack(spacing: 8) {
                        TextField("Subfolder path (e.g. docs/images)", text: $customFolderRelativePath)
                            .textFieldStyle(.roundedBorder)
                            .onChange(of: customFolderRelativePath) { _, _ in
                                refreshEstimate()
                            }
                        Button("Choose...") {
                            chooseCustomFolder()
                        }
                    }
                    .padding(.leading, 20)
                }

                Toggle("Remember location for this repository", isOn: $rememberChoice)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel") {
                    onCancel()
                }
                Button("Insert Image") {
                    commitImport()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(useCustomFolder && customFolderRelativePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding()
        .frame(width: 480)
        .onAppear {
            altText = pending.suggestedAlt
            let saved = RichMarkdownImageImporter.savedOption(for: projectDirectory)
            switch saved {
            case .defaultFolder:
                useCustomFolder = false
            case .customFolder(let rel):
                useCustomFolder = true
                customFolderRelativePath = rel
            }
            refreshEstimate()
        }
    }

    private func chooseCustomFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: projectDirectory)
        panel.prompt = "Use Folder"

        guard panel.runModal() == .OK, let folderURL = panel.url else { return }
        if let rel = RichMarkdownImageImporter.relativePath(of: folderURL, inside: projectDirectory) {
            customFolderRelativePath = rel.isEmpty ? RichMarkdownImageImporter.defaultFolderName : rel
            useCustomFolder = true
            errorMessage = nil
        } else {
            errorMessage = "Please choose a folder inside this repository so the Markdown link stays portable."
        }
    }

    private func refreshEstimate() {
        let originalBytes = RichMarkdownImageImporter.originalByteCount(
            sourceURL: pending.sourceURL,
            image: pending.image
        )
        let encoded = RichMarkdownImageImporter.encode(
            image: pending.image,
            sourceURL: pending.sourceURL,
            mediumQuality: mediumQuality
        )

        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB]
        formatter.countStyle = .file

        if let encoded {
            let newText = formatter.string(fromByteCount: Int64(encoded.data.count))
            if let originalBytes {
                let oldText = formatter.string(fromByteCount: Int64(originalBytes))
                estimatedOutputText = "\(oldText) → \(newText) (.\(encoded.fileExtension))"
            } else {
                estimatedOutputText = "Estimated size: \(newText) (.\(encoded.fileExtension))"
            }

            let folderRel = selectedOption.folderRelativePath
            let targetDirectory = URL(fileURLWithPath: projectDirectory)
                .appendingPathComponent(folderRel, isDirectory: true)
            if FileManager.default.fileExists(atPath: targetDirectory.path) {
                let contentHash = RichMarkdownImageImporter.sha256Hex(of: encoded.data)
                if let existingURL = RichMarkdownImageImporter.findExistingFile(
                    matchingHash: contentHash,
                    byteCount: encoded.data.count,
                    in: targetDirectory,
                    projectDirectory: projectDirectory
                ) {
                    duplicateMatchPath = folderRel.isEmpty
                        ? existingURL.lastPathComponent
                        : "\(folderRel)/\(existingURL.lastPathComponent)"
                } else {
                    duplicateMatchPath = nil
                }
            } else {
                duplicateMatchPath = nil
            }
        } else {
            estimatedOutputText = nil
            duplicateMatchPath = nil
        }
    }

    private func commitImport() {
        do {
            let preferredName = pending.sourceURL?.deletingPathExtension().lastPathComponent
                ?? altText
            let result = try RichMarkdownImageImporter.saveImage(
                pending.image,
                sourceURL: pending.sourceURL,
                preferredName: preferredName,
                option: selectedOption,
                projectDirectory: projectDirectory,
                mediumQuality: mediumQuality
            )
            if rememberChoice {
                RichMarkdownImageImporter.saveOption(selectedOption, for: projectDirectory)
            }
            onInsert(result.relativeMarkdownPath, altText)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Formatting Bar

struct RichMarkdownFormattingBar: View {
    @Bindable var controller: RichMarkdownEditorController
    let hasUnsavedChanges: Bool
    let statusMessage: String?
    var onManageAssets: (() -> Void)? = nil
    var showMarkdownSource: Binding<Bool>? = nil
    let onCancel: () -> Void
    let onSave: () -> Void
    let onSaveAndDone: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Menu {
                        ForEach(RichMarkdownBlockStyle.menuCases) { style in
                            Button {
                                controller.applyBlockStyle(style)
                            } label: {
                                if controller.currentStyle == style {
                                    Label(style.title, systemImage: "checkmark")
                                } else {
                                    Text(style.title)
                                }
                            }
                        }
                    } label: {
                        Text(controller.currentStyle.title)
                            .lineLimit(1)
                            .frame(minWidth: 96, alignment: .leading)
                    }
                    .menuStyle(.button)
                    .fixedSize()
                    .disabled(!controller.hasActiveEditor)
                    .help("Paragraph style")
                    .accessibilityIdentifier("rich-editor-style-menu")

                    Divider()
                        .frame(height: 18)
                        .padding(.horizontal, 2)

                    formattingButton("bold", help: "Bold (⌘B)", systemImage: "bold", isActive: controller.isBold && controller.currentStyle.headingLevel == nil) {
                        controller.toggleBold()
                    }
                    formattingButton("italic", help: "Italic (⌘I)", systemImage: "italic", isActive: controller.isItalic) {
                        controller.toggleItalic()
                    }
                    formattingButton("underline", help: "Underline (⌘U)", systemImage: "underline", isActive: controller.isUnderline) {
                        controller.toggleUnderline()
                    }
                    formattingButton("inline-code", help: "Inline code", systemImage: "chevron.left.forwardslash.chevron.right", isActive: controller.isInlineCode) {
                        controller.toggleInlineCode()
                    }

                    Divider()
                        .frame(height: 18)
                        .padding(.horizontal, 2)

                    formattingButton("bullet", help: "Bulleted list", systemImage: "list.bullet", isActive: controller.currentStyle == .bullet) {
                        controller.toggleList(.bullet)
                    }
                    formattingButton("numbered", help: "Numbered list", systemImage: "list.number", isActive: controller.currentStyle == .numbered) {
                        controller.toggleList(.numbered)
                    }
                    formattingButton("quote", help: "Quote", systemImage: "quote.opening", isActive: controller.currentStyle == .quote) {
                        controller.toggleQuote()
                    }
                    formattingButton("code-block", help: "Code block", systemImage: "curlybraces", isActive: controller.currentStyle == .code) {
                        controller.toggleCodeBlock()
                    }

                    Divider()
                        .frame(height: 18)
                        .padding(.horizontal, 2)

                    formattingButton("link", help: "Insert link", systemImage: "link", isActive: false) {
                        controller.prepareLinkSheet()
                    }
                    formattingButton("image", help: "Insert image (or drag/paste)", systemImage: "photo", isActive: false) {
                        controller.prepareImageImportFromPicker()
                    }
                    if let onManageAssets {
                        Button(action: onManageAssets) {
                            Image(systemName: "photo.stack")
                                .font(.system(size: 13, weight: .medium))
                                .frame(width: 26, height: 24)
                                .foregroundStyle(Color.primary)
                                .contentShape(RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                        .disabled(controller.projectDirectory.isEmpty)
                        .help("Manage saved images in .newgitdocs/")
                        .accessibilityIdentifier("rich-editor-manage-assets-button")
                    }
                    if let showMarkdownSource {
                        Divider()
                            .frame(height: 18)
                            .padding(.horizontal, 2)

                        let isShowingSource = showMarkdownSource.wrappedValue
                        Button {
                            showMarkdownSource.wrappedValue.toggle()
                        } label: {
                            Image(systemName: "rectangle.split.2x1")
                                .font(.system(size: 13, weight: .medium))
                                .frame(width: 26, height: 24)
                                .background(
                                    isShowingSource ? Color.accentColor.opacity(0.2) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 6)
                                )
                                .foregroundStyle(isShowingSource ? Color.accentColor : Color.primary)
                                .contentShape(RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                        .help(isShowingSource ? "Hide live Markdown source" : "Show live Markdown source")
                        .accessibilityIdentifier("rich-editor-markdown-source-button")
                    }
                }
                .padding(.vertical, 1)
            }

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                if let statusMessage, !statusMessage.isEmpty {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if hasUnsavedChanges {
                    Circle()
                        .fill(Color.orange)
                        .frame(width: 6, height: 6)
                    Text("Unsaved")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Button("Cancel") {
                    onCancel()
                }
                .accessibilityIdentifier("rich-editor-cancel-button")

                Button("Save") {
                    onSave()
                }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!hasUnsavedChanges)
                .accessibilityIdentifier("rich-editor-save-button")

                Button("Done") {
                    onSaveAndDone()
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("rich-editor-done-button")
            }
            .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(item: $controller.pendingImageImport) { pending in
            RichMarkdownImageImportSheet(
                pending: pending,
                projectDirectory: controller.projectDirectory,
                onCancel: {
                    controller.pendingImageImport = nil
                },
                onInsert: { relativePath, altText in
                    controller.completeImageImport(relativeMarkdownPath: relativePath, altText: altText)
                }
            )
        }
        .sheet(isPresented: $controller.showingLinkSheet) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Add Link")
                    .font(.headline)
                TextField("Text people will click", text: $controller.linkText)
                    .textFieldStyle(.roundedBorder)
                TextField("https://example.com or #section-id", text: $controller.linkURL)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Spacer()
                    Button("Cancel") {
                        controller.showingLinkSheet = false
                    }
                    Button("Insert") {
                        controller.insertLink()
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(controller.linkURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding()
            .frame(width: 420)
        }
    }

    private func formattingButton(
        _ id: String,
        help: String,
        systemImage: String,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 26, height: 24)
                .background(
                    isActive ? Color.accentColor.opacity(0.2) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 6)
                )
                .foregroundStyle(isActive ? Color.accentColor : Color.primary)
                .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .disabled(!controller.hasActiveEditor)
        .help(help)
        .accessibilityIdentifier("rich-editor-\(id)-button")
    }
}

// MARK: - Rich Markdown SwiftUI View

private struct RichMarkdownWidthPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 {
            value = next
        }
    }
}

struct RichMarkdownDocumentView: View {
    let initialMarkdown: String
    let projectDirectory: String
    let controller: RichMarkdownEditorController
    var defaultBlockStyle: RichMarkdownBlockStyle = .body
    var autoFocus: Bool = false
    var externalMarkdown: String? = nil
    var externalMarkdownRevision: Int = 0
    let onMarkdownChange: (String) -> Void

    @State private var availableWidth: CGFloat = 0
    @State private var measuredHeight: CGFloat = 48
    @State private var isFocused: Bool = false
    @State private var isHovered: Bool = false
    @State private var isImageDropTargeted: Bool = false

    var body: some View {
        RichMarkdownTextViewRepresentable(
            initialMarkdown: initialMarkdown,
            projectDirectory: projectDirectory,
            controller: controller,
            defaultBlockStyle: defaultBlockStyle,
            autoFocus: autoFocus,
            externalMarkdown: externalMarkdown,
            externalMarkdownRevision: externalMarkdownRevision,
            availableWidth: availableWidth,
            measuredHeight: $measuredHeight,
            isFocused: $isFocused,
            isImageDropTargeted: $isImageDropTargeted,
            onMarkdownChange: onMarkdownChange
        )
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: measuredHeight, alignment: .top)
        .clipped()
        .background {
            GeometryReader { geo in
                Color.clear.preference(
                    key: RichMarkdownWidthPreferenceKey.self,
                    value: geo.size.width
                )
            }
        }
        .onPreferenceChange(RichMarkdownWidthPreferenceKey.self) { newWidth in
            if newWidth > 20 && abs(newWidth - availableWidth) > 0.5 {
                availableWidth = newWidth
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isImageDropTargeted ? Color.accentColor.opacity(0.08) : (isFocused ? Color.accentColor.opacity(0.03) : (isHovered ? Color.secondary.opacity(0.04) : Color.clear)))
        )
        .overlay {
            if isImageDropTargeted {
                RoundedRectangle(cornerRadius: 6)
                    .stroke(style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .foregroundStyle(Color.accentColor)
            } else {
                RoundedRectangle(cornerRadius: 6)
                    .stroke(isFocused ? Color.accentColor.opacity(0.35) : (isHovered ? Color.secondary.opacity(0.18) : Color.clear), lineWidth: 1)
            }
        }
        .onHover { hovering in
            isHovered = hovering
        }
        .animation(.easeInOut(duration: 0.12), value: isFocused)
        .animation(.easeInOut(duration: 0.12), value: isHovered)
        .animation(.easeInOut(duration: 0.12), value: isImageDropTargeted)
    }
}

private struct RichMarkdownTextViewRepresentable: NSViewRepresentable {
    let initialMarkdown: String
    let projectDirectory: String
    let controller: RichMarkdownEditorController
    var defaultBlockStyle: RichMarkdownBlockStyle = .body
    var autoFocus: Bool = false
    var externalMarkdown: String? = nil
    var externalMarkdownRevision: Int = 0
    let availableWidth: CGFloat
    @Binding var measuredHeight: CGFloat
    @Binding var isFocused: Bool
    @Binding var isImageDropTargeted: Bool
    let onMarkdownChange: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            controller: controller,
            measuredHeight: $measuredHeight,
            isFocused: $isFocused,
            isImageDropTargeted: $isImageDropTargeted,
            lastAppliedExternalRevision: externalMarkdownRevision,
            onMarkdownChange: onMarkdownChange
        )
    }

    func makeNSView(context: Context) -> RichMarkdownNSTextView {
        let textView = RichMarkdownNSTextView()
        textView.delegate = context.coordinator
        textView.editorController = controller
        textView.defaultBlockKind = defaultBlockStyle.rawKind
        textView.registerForDraggedTypes([.fileURL, .png, .tiff])
        textView.onLayoutMetricsChange = { [weak coordinator = context.coordinator] height in
            coordinator?.updateMeasuredHeight(height)
        }
        textView.onFocusChange = { [weak coordinator = context.coordinator] focused in
            coordinator?.updateFocus(focused)
        }
        textView.onImageDragHover = { [weak coordinator = context.coordinator] hovering in
            coordinator?.updateImageDragHover(hovering)
        }
        textView.isRichText = true
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isEditable = true
        textView.isSelectable = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.usesFindBar = true
        textView.drawsBackground = false
        textView.backgroundColor = .clear
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = false
        textView.textContainerInset = NSSize(width: 12, height: 10)
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.heightTracksTextView = false
        let initialWidth = availableWidth > 20 ? availableWidth : 640
        let contentWidth = max(40, initialWidth - textView.textContainerInset.width * 2)
        textView.textContainer?.containerSize = NSSize(width: contentWidth, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.lineFragmentPadding = 0
        textView.linkTextAttributes = [
            .foregroundColor: NSColor.linkColor,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand
        ]

        let attributed = RichMarkdownCodec.attributedString(
            from: initialMarkdown,
            projectDirectory: projectDirectory
        )
        textView.textStorage?.setAttributedString(attributed)
        textView.normalizeCodeBlockSpacing()
        textView.resetTypingAttributesToCurrentSelection()
        textView.recalculateHeight()

        if autoFocus {
            DispatchQueue.main.async {
                textView.window?.makeFirstResponder(textView)
                let endLocation = textView.textStorage?.length ?? 0
                textView.setSelectedRange(NSRange(location: endLocation, length: 0))
                controller.attach(textView)
            }
        }

        return textView
    }

    func updateNSView(_ textView: RichMarkdownNSTextView, context: Context) {
        textView.editorController = controller
        context.coordinator.onMarkdownChange = onMarkdownChange

        if let externalMarkdown,
           externalMarkdownRevision != context.coordinator.lastAppliedExternalRevision {
            context.coordinator.lastAppliedExternalRevision = externalMarkdownRevision
            context.coordinator.isApplyingExternalUpdate = true
            let attributed = RichMarkdownCodec.attributedString(
                from: externalMarkdown,
                projectDirectory: projectDirectory
            )
            textView.textStorage?.setAttributedString(attributed)
            textView.normalizeCodeBlockSpacing()
            textView.resetTypingAttributesToCurrentSelection()
            textView.recalculateHeight()
            textView.needsDisplay = true
            context.coordinator.isApplyingExternalUpdate = false
        }

        let effectiveWidth = availableWidth > 20 ? availableWidth : textView.bounds.width
        if effectiveWidth > 20 {
            let contentWidth = max(40, effectiveWidth - textView.textContainerInset.width * 2)
            if let container = textView.textContainer,
               abs(container.containerSize.width - contentWidth) > 0.5 {
                container.containerSize = NSSize(width: contentWidth, height: CGFloat.greatestFiniteMagnitude)
                textView.recalculateHeight()
                textView.needsDisplay = true
            }
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        let controller: RichMarkdownEditorController
        var measuredHeight: Binding<CGFloat>
        var isFocused: Binding<Bool>
        var isImageDropTargeted: Binding<Bool>
        var lastAppliedExternalRevision: Int
        var isApplyingExternalUpdate: Bool = false
        var onMarkdownChange: (String) -> Void

        init(
            controller: RichMarkdownEditorController,
            measuredHeight: Binding<CGFloat>,
            isFocused: Binding<Bool>,
            isImageDropTargeted: Binding<Bool>,
            lastAppliedExternalRevision: Int,
            onMarkdownChange: @escaping (String) -> Void
        ) {
            self.controller = controller
            self.measuredHeight = measuredHeight
            self.isFocused = isFocused
            self.isImageDropTargeted = isImageDropTargeted
            self.lastAppliedExternalRevision = lastAppliedExternalRevision
            self.onMarkdownChange = onMarkdownChange
        }

        func updateImageDragHover(_ hovering: Bool) {
            DispatchQueue.main.async {
                if self.isImageDropTargeted.wrappedValue != hovering {
                    self.isImageDropTargeted.wrappedValue = hovering
                }
            }
        }

        func updateMeasuredHeight(_ newHeight: CGFloat) {
            let clamped = max(44, ceil(newHeight))
            guard abs(measuredHeight.wrappedValue - clamped) > 0.5 else { return }
            DispatchQueue.main.async {
                if abs(self.measuredHeight.wrappedValue - clamped) > 0.5 {
                    self.measuredHeight.wrappedValue = clamped
                }
            }
        }

        func updateFocus(_ focused: Bool) {
            DispatchQueue.main.async {
                if self.isFocused.wrappedValue != focused {
                    self.isFocused.wrappedValue = focused
                }
            }
        }

        func textDidBeginEditing(_ notification: Notification) {
            guard let textView = notification.object as? RichMarkdownNSTextView else { return }
            controller.attach(textView)
            updateFocus(true)
        }

        func textDidEndEditing(_ notification: Notification) {
            updateFocus(false)
        }

        func textDidChange(_ notification: Notification) {
            guard !isApplyingExternalUpdate,
                  let textView = notification.object as? RichMarkdownNSTextView,
                  let storage = textView.textStorage else { return }
            let markdown = RichMarkdownCodec.markdown(from: storage)
            onMarkdownChange(markdown)
            textView.normalizeCodeBlockSpacing()
            controller.refreshSelectionState(from: textView)
            textView.recalculateHeight()
            textView.needsDisplay = true
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let textView = notification.object as? RichMarkdownNSTextView else { return }
            controller.attach(textView)
            textView.resetTypingAttributesToCurrentSelection()
        }

        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard let richView = textView as? RichMarkdownNSTextView else { return false }
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                return richView.handleInsertNewline()
            }
            if commandSelector == #selector(NSResponder.deleteBackward(_:)) {
                return richView.handleDeleteBackward()
            }
            return false
        }

        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            // While editing, clicking inside a link lets the user edit the text rather than navigating away.
            return true
        }
    }
}

// MARK: - NSTextView Subclass

final class RichMarkdownNSTextView: NSTextView {
    weak var editorController: RichMarkdownEditorController?
    var defaultBlockKind: String = "paragraph"
    var onLayoutMetricsChange: ((CGFloat) -> Void)?
    var onFocusChange: ((Bool) -> Void)?
    var onImageDragHover: ((Bool) -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        if canAcceptImageDrop(from: sender) {
            onImageDragHover?(true)
            return .copy
        }
        return super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        if canAcceptImageDrop(from: sender) {
            return .copy
        }
        return super.draggingUpdated(sender)
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        onImageDragHover?(false)
        super.draggingExited(sender)
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        onImageDragHover?(false)
        super.draggingEnded(sender)
    }

    override func paste(_ sender: Any?) {
        let pasteboard = NSPasteboard.general
        if let pasted = extractImage(from: pasteboard, allowWhenStringPresent: false) {
            let suggestedAlt = pasted.sourceURL != nil
                ? RichMarkdownImageImporter.suggestedAltText(from: pasted.sourceURL)
                : "screenshot"
            editorController?.attach(self)
            editorController?.presentImageImport(
                image: pasted.image,
                sourceURL: pasted.sourceURL,
                suggestedAlt: suggestedAlt,
                targetTextView: self,
                insertionRange: selectedRange()
            )
            return
        }
        super.paste(sender)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        onImageDragHover?(false)
        guard let dropped = extractImage(from: sender.draggingPasteboard, allowWhenStringPresent: true) else {
            return super.performDragOperation(sender)
        }

        let pointInView = convert(sender.draggingLocation, from: nil)
        let dropIndex = characterIndexForInsertion(at: pointInView)
        let safeIndex = min(dropIndex, textStorage?.length ?? 0)
        editorController?.attach(self)
        editorController?.presentImageImport(
            image: dropped.image,
            sourceURL: dropped.sourceURL,
            suggestedAlt: RichMarkdownImageImporter.suggestedAltText(from: dropped.sourceURL),
            targetTextView: self,
            insertionRange: NSRange(location: safeIndex, length: 0)
        )
        return true
    }

    private func canAcceptImageDrop(from sender: any NSDraggingInfo) -> Bool {
        let pasteboard = sender.draggingPasteboard
        if let rawString = pasteboard.string(forType: .string),
           rawString.hasPrefix("newgit-doc-block:") {
            return false
        }
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           urls.contains(where: { RichMarkdownImageImporter.isImageFileURL($0) }) {
            return true
        }
        if pasteboard.availableType(from: [.png, .tiff]) != nil {
            return true
        }
        return false
    }

    private func extractImage(
        from pasteboard: NSPasteboard,
        allowWhenStringPresent: Bool
    ) -> (image: NSImage, sourceURL: URL?)? {
        if let rawString = pasteboard.string(forType: .string),
           rawString.hasPrefix("newgit-doc-block:") {
            return nil
        }

        // Finder-copied or dragged image file URLs always take priority.
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           let imageURL = urls.first(where: { RichMarkdownImageImporter.isImageFileURL($0) }),
           let image = NSImage(contentsOf: imageURL) {
            return (image: image, sourceURL: imageURL)
        }

        // On Cmd+V, don't hijack rich text copied from apps that also include a thumbnail image.
        if !allowWhenStringPresent,
           let text = pasteboard.string(forType: .string),
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return nil
        }

        if let pngData = pasteboard.data(forType: .png),
           let image = NSImage(data: pngData) {
            return (image: image, sourceURL: nil)
        }

        if let tiffData = pasteboard.data(forType: .tiff),
           let image = NSImage(data: tiffData) {
            return (image: image, sourceURL: nil)
        }

        return nil
    }

    func insertImage(alt: String, source: String, projectDirectory: String, at range: NSRange?) {
        guard let storage = textStorage else { return }
        let safeRange: NSRange
        if let range, range.location <= storage.length, NSMaxRange(range) <= storage.length {
            safeRange = range
        } else {
            safeRange = selectedRange()
        }

        let attachment = RichMarkdownCodec.imageAttributedString(
            alt: alt,
            source: source,
            projectDirectory: projectDirectory
        )
        let insertion = NSMutableAttributedString()
        if safeRange.location > 0 {
            let prevChar = (storage.string as NSString).character(at: safeRange.location - 1)
            if prevChar != 0x0A {
                insertion.append(NSAttributedString(string: "\n", attributes: RichMarkdownCodec.baseAttributes(for: "paragraph")))
            }
        }
        insertion.append(attachment)
        insertion.append(NSAttributedString(string: "\n", attributes: RichMarkdownCodec.baseAttributes(for: "paragraph")))

        storage.beginEditing()
        storage.replaceCharacters(in: safeRange, with: insertion)
        storage.endEditing()

        setSelectedRange(NSRange(location: safeRange.location + insertion.length, length: 0))
        didChangeText()
        resetTypingAttributesToCurrentSelection()
        recalculateHeight()
        needsDisplay = true
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted {
            editorController?.attach(self)
            onFocusChange?(true)
        }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned {
            onFocusChange?(false)
        }
        return resigned
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if let container = textContainer {
            let contentWidth = max(40, newSize.width - textContainerInset.width * 2)
            if abs(container.containerSize.width - contentWidth) > 0.5 {
                container.containerSize = NSSize(width: contentWidth, height: CGFloat.greatestFiniteMagnitude)
                recalculateHeight()
            }
        }
    }

    override func layout() {
        super.layout()
        recalculateHeight()
    }

    func recalculateHeight() {
        guard let textContainer, let layoutManager else { return }
        if bounds.width > 20 {
            let contentWidth = max(40, bounds.width - textContainerInset.width * 2)
            if abs(textContainer.containerSize.width - contentWidth) > 0.5 {
                textContainer.containerSize = NSSize(width: contentWidth, height: CGFloat.greatestFiniteMagnitude)
            }
        }
        layoutManager.ensureLayout(for: textContainer)
        let used = layoutManager.usedRect(for: textContainer)
        let extraLineHeight: CGFloat = (string.isEmpty || string.hasSuffix("\n")) ? 22 : 0
        let totalHeight = used.height + textContainerInset.height * 2 + max(10, extraLineHeight)
        onLayoutMetricsChange?(totalHeight)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .command, let chars = event.charactersIgnoringModifiers?.lowercased() {
            switch chars {
            case "b":
                toggleFontTrait(.boldFontMask)
                editorController?.refreshSelectionState(from: self)
                return true
            case "i":
                toggleFontTrait(.italicFontMask)
                editorController?.refreshSelectionState(from: self)
                return true
            case "u":
                toggleUnderlineAttribute()
                editorController?.refreshSelectionState(from: self)
                return true
            default:
                break
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)

        guard let storage = textStorage,
              let layoutManager = layoutManager,
              let textContainer = textContainer else {
            return
        }

        let origin = textContainerOrigin

        if storage.length == 0 {
            if defaultBlockKind == "code" {
                let emptyRect = NSRect(
                    x: origin.x,
                    y: origin.y - 4,
                    width: max(40, bounds.width - origin.x * 2),
                    height: 30
                )
                NSColor.controlBackgroundColor.setFill()
                NSBezierPath(roundedRect: emptyRect, xRadius: 6, yRadius: 6).fill()
            }
            return
        }

        let nsText = storage.string as NSString
        var location = 0
        var codeBlockRect: NSRect? = nil

        func flushCodeBlock() {
            guard let blockRect = codeBlockRect else { return }
            let padded = NSRect(
                x: origin.x,
                y: blockRect.minY - 6,
                width: max(40, bounds.width - origin.x * 2),
                height: blockRect.height + 12
            )
            let path = NSBezierPath(roundedRect: padded, xRadius: 6, yRadius: 6)
            NSColor.controlBackgroundColor.setFill()
            path.fill()
            codeBlockRect = nil
        }

        while location < nsText.length {
            let paragraphRange = nsText.paragraphRange(for: NSRange(location: location, length: 0))
            let kind = (storage.attribute(.markdownBlockKind, at: paragraphRange.location, effectiveRange: nil) as? String) ?? "paragraph"
            let glyphRange = layoutManager.glyphRange(forCharacterRange: paragraphRange, actualCharacterRange: nil)
            var lineRect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
                .offsetBy(dx: origin.x, dy: origin.y)

            if kind == "code" {
                if let pStyle = storage.attribute(.paragraphStyle, at: paragraphRange.location, effectiveRange: nil) as? NSParagraphStyle {
                    let topPad = pStyle.paragraphSpacingBefore
                    let bottomPad = pStyle.paragraphSpacing
                    lineRect.origin.y += topPad
                    lineRect.size.height = max(14, lineRect.size.height - topPad - bottomPad)
                }
                if let existing = codeBlockRect {
                    codeBlockRect = existing.union(lineRect)
                } else {
                    codeBlockRect = lineRect
                }
            } else {
                flushCodeBlock()
                if kind == "quote" {
                    let barRect = NSRect(
                        x: origin.x + 2,
                        y: lineRect.minY + 1,
                        width: 3,
                        height: max(12, lineRect.height - 2)
                    )
                    NSColor.secondaryLabelColor.withAlphaComponent(0.4).setFill()
                    NSBezierPath(roundedRect: barRect, xRadius: 1.5, yRadius: 1.5).fill()
                }
            }

            location = NSMaxRange(paragraphRange)
        }

        flushCodeBlock()
    }

    func normalizeCodeBlockSpacing() {
        guard let storage = textStorage, storage.length > 0 else { return }
        let nsText = storage.string as NSString
        var paragraphs: [(range: NSRange, kind: String)] = []
        var location = 0

        while location < nsText.length {
            let pRange = nsText.paragraphRange(for: NSRange(location: location, length: 0))
            let kind = (storage.attribute(.markdownBlockKind, at: pRange.location, effectiveRange: nil) as? String) ?? "paragraph"
            paragraphs.append((range: pRange, kind: kind))
            location = NSMaxRange(pRange)
        }

        var updates: [(range: NSRange, style: NSParagraphStyle)] = []
        for idx in paragraphs.indices where paragraphs[idx].kind == "code" {
            let isFirstInBlock = idx == 0 || paragraphs[idx - 1].kind != "code"
            let isLastInBlock = idx == paragraphs.count - 1 || paragraphs[idx + 1].kind != "code"
            let desiredBefore: CGFloat = (isFirstInBlock && idx > 0) ? 10 : 0
            let desiredAfter: CGFloat = isLastInBlock ? 16 : 2

            let existing = storage.attribute(.paragraphStyle, at: paragraphs[idx].range.location, effectiveRange: nil) as? NSParagraphStyle
            if let existing,
               abs(existing.paragraphSpacingBefore - desiredBefore) < 0.25,
               abs(existing.paragraphSpacing - desiredAfter) < 0.25 {
                continue
            }

            let updated = (existing?.mutableCopy() as? NSMutableParagraphStyle)
                ?? (RichMarkdownCodec.paragraphStyle(for: "code").mutableCopy() as? NSMutableParagraphStyle)
                ?? NSMutableParagraphStyle()
            updated.paragraphSpacingBefore = desiredBefore
            updated.paragraphSpacing = desiredAfter
            updates.append((range: paragraphs[idx].range, style: updated))
        }

        guard !updates.isEmpty else { return }
        storage.beginEditing()
        for update in updates {
            storage.addAttribute(.paragraphStyle, value: update.style, range: update.range)
        }
        storage.endEditing()
    }

    func resetTypingAttributesToCurrentSelection() {
        guard let storage = textStorage else { return }
        let selected = selectedRange()
        let attrs: [NSAttributedString.Key: Any]
        if storage.length == 0 {
            attrs = RichMarkdownCodec.baseAttributes(for: defaultBlockKind)
        } else if selected.location > 0 && selected.length == 0 {
            attrs = storage.attributes(at: min(selected.location - 1, storage.length - 1), effectiveRange: nil)
        } else if selected.location < storage.length {
            attrs = storage.attributes(at: selected.location, effectiveRange: nil)
        } else {
            attrs = storage.attributes(at: storage.length - 1, effectiveRange: nil)
        }

        var nextTyping = attrs
        nextTyping.removeValue(forKey: .link)
        nextTyping.removeValue(forKey: .markdownLinkTarget)
        nextTyping.removeValue(forKey: .attachment)
        nextTyping.removeValue(forKey: .markdownImageAlt)
        nextTyping.removeValue(forKey: .markdownImageSource)
        typingAttributes = nextTyping
    }

    func applyBlockStyle(_ style: RichMarkdownBlockStyle) {
        guard let storage = textStorage else { return }
        let nsText = storage.string as NSString
        let targetParagraphRange = nsText.length == 0
            ? NSRange(location: 0, length: 0)
            : nsText.paragraphRange(for: selectedRange())

        let targetKind = style.rawKind
        let baseParagraphStyle = RichMarkdownCodec.paragraphStyle(for: targetKind)
        let baseFont = RichMarkdownCodec.font(for: targetKind)
        let baseColor = RichMarkdownCodec.textColor(for: targetKind)

        if targetParagraphRange.length == 0 {
            var attrs = RichMarkdownCodec.baseAttributes(for: targetKind)
            if style == .numbered {
                attrs[.markdownListNumber] = 1
            }
            typingAttributes = attrs
            if style == .bullet {
                insertText("• ", replacementRange: NSRange(location: 0, length: 0))
            } else if style == .numbered {
                insertText("1. ", replacementRange: NSRange(location: 0, length: 0))
            }
            return
        }

        let originalRange = targetParagraphRange
        var location = originalRange.location
        var paragraphIndex = 0
        var edits: [(range: NSRange, oldKind: String, text: String)] = []

        while location < NSMaxRange(originalRange) {
            let pRange = nsText.paragraphRange(for: NSRange(location: location, length: 0))
            let oldKind = (storage.attribute(.markdownBlockKind, at: pRange.location, effectiveRange: nil) as? String) ?? "paragraph"
            edits.append((range: pRange, oldKind: oldKind, text: nsText.substring(with: pRange)))
            location = NSMaxRange(pRange)
        }

        storage.beginEditing()
        // Process in reverse so range offsets remain valid while updating prefixes.
        for (offset, edit) in edits.enumerated().reversed() {
            let pRange = edit.range
            let newPrefix: String
            switch style {
            case .bullet: newPrefix = "• "
            case .numbered: newPrefix = "\(offset + 1). "
            default: newPrefix = ""
            }

            let existingPrefixLength = RichMarkdownCodec.listPrefixLength(in: edit.text, kind: edit.oldKind)
            if existingPrefixLength > 0 || !newPrefix.isEmpty {
                let prefixRange = NSRange(location: pRange.location, length: existingPrefixLength)
                var prefixAttrs = RichMarkdownCodec.baseAttributes(for: targetKind)
                if style == .numbered {
                    prefixAttrs[.markdownListNumber] = offset + 1
                }
                let replacement = NSAttributedString(string: newPrefix, attributes: prefixAttrs)
                storage.replaceCharacters(in: prefixRange, with: replacement)
            }

            let updatedLength = pRange.length - existingPrefixLength + newPrefix.utf16.count
            let updatedRange = NSRange(location: pRange.location, length: updatedLength)

            storage.addAttribute(.markdownBlockKind, value: targetKind, range: updatedRange)
            storage.addAttribute(.paragraphStyle, value: baseParagraphStyle, range: updatedRange)
            if style == .numbered {
                storage.addAttribute(.markdownListNumber, value: offset + 1, range: updatedRange)
            } else {
                storage.removeAttribute(.markdownListNumber, range: updatedRange)
            }

            storage.enumerateAttribute(.font, in: updatedRange, options: []) { value, subRange, _ in
                let isInlineCode = (storage.attribute(.markdownInlineCode, at: subRange.location, effectiveRange: nil) as? Bool) ?? false
                let oldFont = value as? NSFont
                let oldTraits = oldFont.map { NSFontManager.shared.traits(of: $0) } ?? []
                var nextFont = isInlineCode
                    ? NSFont.monospacedSystemFont(ofSize: max(12, baseFont.pointSize - 1), weight: .regular)
                    : baseFont
                if oldTraits.contains(.boldFontMask) && style.headingLevel == nil {
                    nextFont = NSFontManager.shared.convert(nextFont, toHaveTrait: .boldFontMask)
                }
                if oldTraits.contains(.italicFontMask) {
                    nextFont = NSFontManager.shared.convert(nextFont, toHaveTrait: .italicFontMask)
                }
                storage.addAttribute(.font, value: nextFont, range: subRange)
            }

            storage.enumerateAttribute(.markdownLinkTarget, in: updatedRange, options: []) { linkValue, subRange, _ in
                if linkValue == nil {
                    storage.addAttribute(.foregroundColor, value: baseColor, range: subRange)
                }
            }
            paragraphIndex += 1
        }
        storage.endEditing()

        normalizeCodeBlockSpacing()
        didChangeText()
        resetTypingAttributesToCurrentSelection()
        recalculateHeight()
        needsDisplay = true
    }

    func toggleFontTrait(_ trait: NSFontTraitMask) {
        guard let storage = textStorage else { return }
        let range = selectedRange()

        if range.length == 0 {
            let currentFont = (typingAttributes[.font] as? NSFont) ?? RichMarkdownCodec.font(for: "paragraph")
            let traits = NSFontManager.shared.traits(of: currentFont)
            let updatedFont = traits.contains(trait)
                ? NSFontManager.shared.convert(currentFont, toNotHaveTrait: trait)
                : NSFontManager.shared.convert(currentFont, toHaveTrait: trait)
            typingAttributes[.font] = updatedFont
            return
        }

        let currentFont = (storage.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont)
            ?? RichMarkdownCodec.font(for: "paragraph")
        let shouldAdd = !NSFontManager.shared.traits(of: currentFont).contains(trait)

        storage.beginEditing()
        storage.enumerateAttribute(.font, in: range, options: []) { value, subRange, _ in
            let font = (value as? NSFont) ?? RichMarkdownCodec.font(for: "paragraph")
            let updatedFont = shouldAdd
                ? NSFontManager.shared.convert(font, toHaveTrait: trait)
                : NSFontManager.shared.convert(font, toNotHaveTrait: trait)
            storage.addAttribute(.font, value: updatedFont, range: subRange)
        }
        storage.endEditing()
        didChangeText()
    }

    func toggleUnderlineAttribute() {
        guard let storage = textStorage else { return }
        let range = selectedRange()
        if range.length == 0 {
            let current = (typingAttributes[.underlineStyle] as? Int) ?? 0
            typingAttributes[.underlineStyle] = current == 0 ? NSUnderlineStyle.single.rawValue : 0
            return
        }

        let current = (storage.attribute(.underlineStyle, at: range.location, effectiveRange: nil) as? Int) ?? 0
        let newValue = current == 0 ? NSUnderlineStyle.single.rawValue : 0
        storage.beginEditing()
        if newValue == 0 {
            storage.removeAttribute(.underlineStyle, range: range)
        } else {
            storage.addAttribute(.underlineStyle, value: newValue, range: range)
        }
        storage.endEditing()
        didChangeText()
    }

    func toggleInlineCodeAttribute() {
        guard let storage = textStorage else { return }
        let range = selectedRange()
        if range.length == 0 {
            let isCode = (typingAttributes[.markdownInlineCode] as? Bool) ?? false
            if isCode {
                typingAttributes.removeValue(forKey: .markdownInlineCode)
                typingAttributes.removeValue(forKey: .backgroundColor)
                let kind = (typingAttributes[.markdownBlockKind] as? String) ?? "paragraph"
                typingAttributes[.font] = RichMarkdownCodec.font(for: kind)
            } else {
                typingAttributes[.markdownInlineCode] = true
                typingAttributes[.backgroundColor] = NSColor.controlBackgroundColor
                typingAttributes[.font] = RichMarkdownCodec.inlineCodeFont()
            }
            return
        }

        let isCode = (storage.attribute(.markdownInlineCode, at: range.location, effectiveRange: nil) as? Bool) ?? false
        storage.beginEditing()
        if isCode {
            let kind = (storage.attribute(.markdownBlockKind, at: range.location, effectiveRange: nil) as? String) ?? "paragraph"
            storage.removeAttribute(.markdownInlineCode, range: range)
            storage.removeAttribute(.backgroundColor, range: range)
            storage.addAttribute(.font, value: RichMarkdownCodec.font(for: kind), range: range)
        } else {
            storage.addAttribute(.markdownInlineCode, value: true, range: range)
            storage.addAttribute(.backgroundColor, value: NSColor.controlBackgroundColor, range: range)
            storage.addAttribute(.font, value: RichMarkdownCodec.inlineCodeFont(), range: range)
        }
        storage.endEditing()
        didChangeText()
    }

    func insertLink(text: String, target: String, replacingRange: NSRange) {
        guard let storage = textStorage else { return }
        let safeRange: NSRange
        if replacingRange.location <= storage.length,
           NSMaxRange(replacingRange) <= storage.length {
            safeRange = replacingRange
        } else {
            safeRange = selectedRange()
        }

        let baseKind = storage.length > 0 && safeRange.location < storage.length
            ? ((storage.attribute(.markdownBlockKind, at: safeRange.location, effectiveRange: nil) as? String) ?? "paragraph")
            : "paragraph"
        var attrs = RichMarkdownCodec.baseAttributes(for: baseKind)
        attrs[.markdownLinkTarget] = target
        attrs[.link] = URL(string: target) ?? target
        attrs[.foregroundColor] = NSColor.linkColor
        attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue

        let linkAttributed = NSAttributedString(string: text, attributes: attrs)
        storage.beginEditing()
        storage.replaceCharacters(in: safeRange, with: linkAttributed)
        storage.endEditing()
        setSelectedRange(NSRange(location: safeRange.location + text.utf16.count, length: 0))
        didChangeText()
        resetTypingAttributesToCurrentSelection()
    }

    func handleInsertNewline() -> Bool {
        guard let storage = textStorage else { return false }
        let sel = selectedRange()
        let nsText = storage.string as NSString
        guard sel.location <= nsText.length else { return false }

        let pRange = nsText.length == 0
            ? NSRange(location: 0, length: 0)
            : nsText.paragraphRange(for: NSRange(location: sel.location, length: 0))
        let kind = pRange.location < storage.length
            ? ((storage.attribute(.markdownBlockKind, at: pRange.location, effectiveRange: nil) as? String) ?? "paragraph")
            : "paragraph"

        // Pressing Enter in a heading drops cleanly into normal paragraph text.
        if kind.hasPrefix("h") {
            let newline = NSAttributedString(string: "\n", attributes: RichMarkdownCodec.baseAttributes(for: "paragraph"))
            insertText(newline, replacementRange: sel)
            typingAttributes = RichMarkdownCodec.baseAttributes(for: "paragraph")
            editorController?.refreshSelectionState(from: self)
            return true
        }

        if kind == "bullet" || kind == "numbered" {
            let lineText = nsText.substring(with: pRange).trimmingCharacters(in: .newlines)
            let prefixLength = RichMarkdownCodec.listPrefixLength(in: lineText, kind: kind)
            let bodyText = String(lineText.dropFirst(prefixLength)).trimmingCharacters(in: .whitespaces)

            // Pressing Enter on an empty list item exits the list.
            if bodyText.isEmpty {
                let deleteRange = NSRange(location: pRange.location, length: min(prefixLength, pRange.length))
                let replacement = NSAttributedString(string: "", attributes: RichMarkdownCodec.baseAttributes(for: "paragraph"))
                storage.beginEditing()
                storage.replaceCharacters(in: deleteRange, with: replacement)
                let newPRange = (storage.string as NSString).paragraphRange(for: NSRange(location: pRange.location, length: 0))
                storage.addAttributes(RichMarkdownCodec.baseAttributes(for: "paragraph"), range: newPRange)
                storage.removeAttribute(.markdownListNumber, range: newPRange)
                storage.endEditing()
                typingAttributes = RichMarkdownCodec.baseAttributes(for: "paragraph")
                didChangeText()
                editorController?.refreshSelectionState(from: self)
                return true
            }

            let nextNumber: Int
            let nextPrefix: String
            if kind == "bullet" {
                nextNumber = 0
                nextPrefix = "\n• "
            } else {
                let currentNum = (storage.attribute(.markdownListNumber, at: pRange.location, effectiveRange: nil) as? Int) ?? 1
                nextNumber = currentNum + 1
                nextPrefix = "\n\(nextNumber). "
            }

            var attrs = RichMarkdownCodec.baseAttributes(for: kind)
            if kind == "numbered" {
                attrs[.markdownListNumber] = nextNumber
            }
            let insertion = NSAttributedString(string: nextPrefix, attributes: attrs)
            insertText(insertion, replacementRange: sel)
            typingAttributes = attrs
            editorController?.refreshSelectionState(from: self)
            return true
        }

        if kind == "quote" || kind == "code" {
            let attrs = RichMarkdownCodec.baseAttributes(for: kind)
            insertText(NSAttributedString(string: "\n", attributes: attrs), replacementRange: sel)
            typingAttributes = attrs
            return true
        }

        return false
    }

    func handleDeleteBackward() -> Bool {
        guard let storage = textStorage else { return false }
        let sel = selectedRange()
        guard sel.length == 0, sel.location > 0 else { return false }

        let nsText = storage.string as NSString
        let pRange = nsText.paragraphRange(for: NSRange(location: sel.location, length: 0))
        guard pRange.location < storage.length else { return false }

        let kind = (storage.attribute(.markdownBlockKind, at: pRange.location, effectiveRange: nil) as? String) ?? "paragraph"
        guard kind == "bullet" || kind == "numbered" else { return false }

        let lineText = nsText.substring(with: pRange)
        let prefixLen = RichMarkdownCodec.listPrefixLength(in: lineText, kind: kind)
        // Pressing Backspace right after the list marker converts the line back to normal text.
        if prefixLen > 0 && sel.location == pRange.location + prefixLen {
            applyBlockStyle(.body)
            return true
        }
        return false
    }
}

// MARK: - Markdown <-> NSAttributedString Codec

enum RichMarkdownCodec {
    private static let linkOrImageRegex = try? NSRegularExpression(
        pattern: #"(!?)\[([^\]]*)\]\(([^)]+)\)"#,
        options: []
    )

    static func font(for kind: String) -> NSFont {
        switch kind {
        case "h1":
            return NSFont.systemFont(ofSize: 26, weight: .bold)
        case "h2":
            return NSFont.systemFont(ofSize: 18, weight: .bold)
        case "h3":
            return NSFont.systemFont(ofSize: 15, weight: .bold)
        case "h4", "h5", "h6":
            return NSFont.systemFont(ofSize: 13, weight: .semibold)
        case "code":
            return NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        default:
            return NSFont.preferredFont(forTextStyle: .body)
        }
    }

    static func inlineCodeFont() -> NSFont {
        let bodySize = NSFont.preferredFont(forTextStyle: .body).pointSize
        return NSFont.monospacedSystemFont(ofSize: max(12, bodySize - 0.5), weight: .regular)
    }

    static func textColor(for kind: String) -> NSColor {
        kind == "quote" ? .secondaryLabelColor : .labelColor
    }

    static func paragraphStyle(for kind: String) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        switch kind {
        case "h1":
            style.paragraphSpacingBefore = 6
            style.paragraphSpacing = 8
            style.lineSpacing = 2
        case "h2":
            style.paragraphSpacingBefore = 12
            style.paragraphSpacing = 6
            style.lineSpacing = 2
        case "h3":
            style.paragraphSpacingBefore = 10
            style.paragraphSpacing = 4
            style.lineSpacing = 2
        case "h4", "h5", "h6":
            style.paragraphSpacingBefore = 8
            style.paragraphSpacing = 4
            style.lineSpacing = 2
        case "bullet":
            style.firstLineHeadIndent = 6
            style.headIndent = 19
            style.paragraphSpacing = 3
            style.lineSpacing = 2
        case "numbered":
            style.firstLineHeadIndent = 4
            style.headIndent = 22
            style.paragraphSpacing = 3
            style.lineSpacing = 2
        case "quote":
            style.firstLineHeadIndent = 14
            style.headIndent = 14
            style.paragraphSpacing = 6
            style.lineSpacing = 2
        case "code":
            style.firstLineHeadIndent = 10
            style.headIndent = 10
            style.tailIndent = -10
            style.paragraphSpacing = 0
            style.lineSpacing = 2
        default:
            style.paragraphSpacing = 8
            style.lineSpacing = 3
        }
        return style
    }

    static func baseAttributes(for kind: String) -> [NSAttributedString.Key: Any] {
        [
            .font: font(for: kind),
            .foregroundColor: textColor(for: kind),
            .paragraphStyle: paragraphStyle(for: kind),
            .markdownBlockKind: kind
        ]
    }

    static func listPrefixLength(in line: String, kind: String) -> Int {
        if kind == "bullet" {
            if line.hasPrefix("• ") { return 2 }
            return 0
        }
        if kind == "numbered" {
            guard let dotIndex = line.firstIndex(of: ".") else { return 0 }
            let digits = line[..<dotIndex]
            guard !digits.isEmpty, digits.allSatisfy(\.isNumber) else { return 0 }
            let afterDot = line.index(after: dotIndex)
            guard afterDot < line.endIndex, line[afterDot] == " " else { return 0 }
            return line.distance(from: line.startIndex, to: line.index(after: afterDot))
        }
        return 0
    }

    // MARK: Markdown -> NSAttributedString

    static func attributedString(from markdown: String, projectDirectory: String) -> NSAttributedString {
        let output = NSMutableAttributedString()
        let lines = markdown.components(separatedBy: .newlines)
        var isInCodeBlock = false
        var codeLines: [String] = []
        var paragraphLines: [String] = []

        func appendNewlineIfNeeded() {
            if output.length > 0 {
                output.append(NSAttributedString(string: "\n"))
            }
        }

        func flushParagraph() {
            guard !paragraphLines.isEmpty else { return }
            let joined = paragraphLines.joined(separator: "\n")
            appendNewlineIfNeeded()
            output.append(renderInline(joined, kind: "paragraph", projectDirectory: projectDirectory))
            paragraphLines.removeAll()
        }

        func flushCodeBlock() {
            appendNewlineIfNeeded()
            let codeText = codeLines.joined(separator: "\n")
            output.append(NSAttributedString(string: codeText, attributes: baseAttributes(for: "code")))
            codeLines.removeAll()
        }

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") {
                if isInCodeBlock {
                    flushCodeBlock()
                    isInCodeBlock = false
                } else {
                    flushParagraph()
                    isInCodeBlock = true
                }
                continue
            }

            if isInCodeBlock {
                codeLines.append(rawLine)
                continue
            }

            if trimmed.isEmpty {
                flushParagraph()
                continue
            }

            if let image = parseImageLine(trimmed) {
                flushParagraph()
                appendNewlineIfNeeded()
                output.append(imageAttributedString(alt: image.alt, source: image.source, projectDirectory: projectDirectory))
                continue
            }

            if let heading = parseHeadingLine(trimmed) {
                flushParagraph()
                appendNewlineIfNeeded()
                output.append(renderInline(heading.text, kind: "h\(heading.level)", projectDirectory: projectDirectory))
                continue
            }

            if let bullet = parseBulletLine(trimmed) {
                flushParagraph()
                appendNewlineIfNeeded()
                let line = NSMutableAttributedString(string: "• ", attributes: baseAttributes(for: "bullet"))
                line.append(renderInline(bullet, kind: "bullet", projectDirectory: projectDirectory))
                output.append(line)
                continue
            }

            if let numbered = parseNumberedLine(trimmed) {
                flushParagraph()
                appendNewlineIfNeeded()
                var prefixAttrs = baseAttributes(for: "numbered")
                prefixAttrs[.markdownListNumber] = numbered.number
                let line = NSMutableAttributedString(string: "\(numbered.number). ", attributes: prefixAttrs)
                let body = renderInline(numbered.text, kind: "numbered", projectDirectory: projectDirectory)
                let mutableBody = NSMutableAttributedString(attributedString: body)
                mutableBody.addAttribute(.markdownListNumber, value: numbered.number, range: NSRange(location: 0, length: mutableBody.length))
                line.append(mutableBody)
                output.append(line)
                continue
            }

            if trimmed.hasPrefix("> ") {
                flushParagraph()
                appendNewlineIfNeeded()
                output.append(renderInline(String(trimmed.dropFirst(2)), kind: "quote", projectDirectory: projectDirectory))
                continue
            }

            paragraphLines.append(rawLine)
        }

        if isInCodeBlock {
            flushCodeBlock()
        }
        flushParagraph()

        return output
    }

    private static func renderInline(
        _ text: String,
        kind: String,
        projectDirectory: String,
        bold: Bool = false,
        italic: Bool = false,
        underline: Bool = false
    ) -> NSAttributedString {
        let result = NSMutableAttributedString()
        var index = text.startIndex
        var buffer = ""

        func makeCurrentAttributes() -> [NSAttributedString.Key: Any] {
            var attrs = baseAttributes(for: kind)
            var currentFont = font(for: kind)
            if bold {
                currentFont = NSFontManager.shared.convert(currentFont, toHaveTrait: .boldFontMask)
            }
            if italic {
                currentFont = NSFontManager.shared.convert(currentFont, toHaveTrait: .italicFontMask)
            }
            attrs[.font] = currentFont
            if underline {
                attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
            }
            return attrs
        }

        func flushBuffer() {
            guard !buffer.isEmpty else { return }
            result.append(NSAttributedString(string: buffer, attributes: makeCurrentAttributes()))
            buffer.removeAll()
        }

        while index < text.endIndex {
            // 1. Inline code `...`
            if text[index] == "`" {
                let start = text.index(after: index)
                if let end = text[start...].firstIndex(of: "`") {
                    flushBuffer()
                    let codeText = String(text[start..<end])
                    var attrs = makeCurrentAttributes()
                    attrs[.font] = inlineCodeFont()
                    attrs[.markdownInlineCode] = true
                    attrs[.backgroundColor] = NSColor.controlBackgroundColor
                    result.append(NSAttributedString(string: codeText, attributes: attrs))
                    index = text.index(after: end)
                    continue
                }
            }

            // 2. Underline <u>...</u>
            if text[index...].hasPrefix("<u>") {
                let start = text.index(index, offsetBy: 3)
                if let endRange = text.range(of: "</u>", options: .caseInsensitive, range: start..<text.endIndex) {
                    flushBuffer()
                    let inner = String(text[start..<endRange.lowerBound])
                    result.append(renderInline(inner, kind: kind, projectDirectory: projectDirectory, bold: bold, italic: italic, underline: true))
                    index = endRange.upperBound
                    continue
                }
            }

            // 3. Bold **...** or __...__
            if text[index...].hasPrefix("**") || text[index...].hasPrefix("__") {
                let marker = String(text[index..<text.index(index, offsetBy: 2)])
                let start = text.index(index, offsetBy: 2)
                if let endRange = text.range(of: marker, range: start..<text.endIndex) {
                    flushBuffer()
                    let inner = String(text[start..<endRange.lowerBound])
                    result.append(renderInline(inner, kind: kind, projectDirectory: projectDirectory, bold: true, italic: italic, underline: underline))
                    index = endRange.upperBound
                    continue
                }
            }

            // 4. Italic *...* or _..._
            if text[index] == "*" || text[index] == "_" {
                let marker = text[index]
                let start = text.index(after: index)
                if start < text.endIndex, text[start] != " ",
                   let end = text[start...].firstIndex(of: marker),
                   end > start {
                    flushBuffer()
                    let inner = String(text[start..<end])
                    result.append(renderInline(inner, kind: kind, projectDirectory: projectDirectory, bold: bold, italic: true, underline: underline))
                    index = text.index(after: end)
                    continue
                }
            }

            // 5. Link [label](target) or inline image ![alt](source)
            if (text[index] == "[" || text[index...].hasPrefix("![")),
               let regex = linkOrImageRegex {
                let nsRange = NSRange(index..<text.endIndex, in: text)
                if let match = regex.firstMatch(in: text, options: [.anchored], range: nsRange),
                   let fullRange = Range(match.range, in: text),
                   let bangRange = Range(match.range(at: 1), in: text),
                   let labelRange = Range(match.range(at: 2), in: text),
                   let targetRange = Range(match.range(at: 3), in: text) {
                    flushBuffer()
                    let isImage = !text[bangRange].isEmpty
                    let label = String(text[labelRange])
                    let target = String(text[targetRange])

                    if isImage {
                        result.append(imageAttributedString(alt: label, source: target, projectDirectory: projectDirectory))
                    } else {
                        var attrs = makeCurrentAttributes()
                        attrs[.markdownLinkTarget] = target
                        attrs[.link] = URL(string: target) ?? target
                        attrs[.foregroundColor] = NSColor.linkColor
                        attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
                        result.append(NSAttributedString(string: label, attributes: attrs))
                    }
                    index = fullRange.upperBound
                    continue
                }
            }

            buffer.append(text[index])
            index = text.index(after: index)
        }

        flushBuffer()
        return result
    }

    static func imageAttributedString(alt: String, source: String, projectDirectory: String) -> NSAttributedString {
        let attachment = NSTextAttachment()
        let imageURL: URL?
        if let url = URL(string: source), url.scheme == "http" || url.scheme == "https" {
            imageURL = url
        } else {
            imageURL = URL(fileURLWithPath: projectDirectory).appendingPathComponent(source)
        }

        if let imageURL, imageURL.isFileURL, let image = NSImage(contentsOf: imageURL) {
            let maxWidth: CGFloat = 620
            let size = image.size
            if size.width > maxWidth && size.width > 0 {
                let scale = maxWidth / size.width
                attachment.bounds = CGRect(x: 0, y: 0, width: maxWidth, height: size.height * scale)
            }
            attachment.image = image
        } else {
            let placeholder = renderImagePlaceholder(label: alt.isEmpty ? source : alt)
            attachment.image = placeholder
            attachment.bounds = CGRect(origin: .zero, size: placeholder.size)
        }

        let attr = NSMutableAttributedString(attachment: attachment)
        let fullRange = NSRange(location: 0, length: attr.length)
        attr.addAttribute(.markdownImageAlt, value: alt, range: fullRange)
        attr.addAttribute(.markdownImageSource, value: source, range: fullRange)
        attr.addAttribute(.paragraphStyle, value: paragraphStyle(for: "paragraph"), range: fullRange)
        attr.addAttribute(.markdownBlockKind, value: "paragraph", range: fullRange)
        return attr
    }

    private static func renderImagePlaceholder(label: String) -> NSImage {
        let text = "Image: \(label)"
        let font = NSFont.preferredFont(forTextStyle: .callout)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        let textSize = (text as NSString).size(withAttributes: attrs)
        let size = NSSize(width: max(140, textSize.width + 24), height: textSize.height + 16)
        let image = NSImage(size: size)
        image.lockFocus()
        let rect = NSRect(origin: .zero, size: size)
        NSColor.controlBackgroundColor.setFill()
        NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill()
        NSColor.separatorColor.setStroke()
        NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6).stroke()
        (text as NSString).draw(at: NSPoint(x: 12, y: 8), withAttributes: attrs)
        image.unlockFocus()
        return image
    }

    // MARK: NSAttributedString -> Markdown

    static func markdown(from attributed: NSAttributedString) -> String {
        guard attributed.length > 0 else { return "" }

        let nsText = attributed.string as NSString
        var blocks: [(kind: String, markdown: String)] = []
        var location = 0

        while location < nsText.length {
            let pRange = nsText.paragraphRange(for: NSRange(location: location, length: 0))
            let kind = (attributed.attribute(.markdownBlockKind, at: pRange.location, effectiveRange: nil) as? String) ?? "paragraph"

            var contentRange = pRange
            while contentRange.length > 0 {
                let lastChar = nsText.character(at: NSMaxRange(contentRange) - 1)
                if lastChar == 0x0A || lastChar == 0x0D {
                    contentRange.length -= 1
                } else {
                    break
                }
            }

            if contentRange.length == 0 {
                blocks.append((kind: kind, markdown: ""))
                location = NSMaxRange(pRange)
                continue
            }

            let sub = attributed.attributedSubstring(from: contentRange)
            let lineMarkdown: String

            if kind == "code" {
                lineMarkdown = sub.string
            } else {
                let rawText = sub.string
                let prefixLen = listPrefixLength(in: rawText, kind: kind)
                let bodySub = prefixLen > 0
                    ? sub.attributedSubstring(from: NSRange(location: prefixLen, length: sub.length - prefixLen))
                    : sub
                let isHeading = kind.hasPrefix("h")
                let serializedBody = serializeInline(bodySub, isHeading: isHeading)

                switch kind {
                case "h1": lineMarkdown = "# \(serializedBody)"
                case "h2": lineMarkdown = "## \(serializedBody)"
                case "h3": lineMarkdown = "### \(serializedBody)"
                case "h4": lineMarkdown = "#### \(serializedBody)"
                case "h5": lineMarkdown = "##### \(serializedBody)"
                case "h6": lineMarkdown = "###### \(serializedBody)"
                case "bullet": lineMarkdown = "- \(serializedBody)"
                case "numbered":
                    let number = (attributed.attribute(.markdownListNumber, at: pRange.location, effectiveRange: nil) as? Int) ?? 1
                    lineMarkdown = "\(number). \(serializedBody)"
                case "quote": lineMarkdown = "> \(serializedBody)"
                default: lineMarkdown = serializedBody
                }
            }

            blocks.append((kind: kind, markdown: lineMarkdown))
            location = NSMaxRange(pRange)
        }

        // Join blocks into clean Markdown (grouping contiguous code/list/quote lines).
        var outputParts: [String] = []
        var index = 0
        while index < blocks.count {
            let block = blocks[index]

            if block.kind == "code" {
                var codeGroup: [String] = []
                while index < blocks.count && blocks[index].kind == "code" {
                    codeGroup.append(blocks[index].markdown)
                    index += 1
                }
                outputParts.append("```\n\(codeGroup.joined(separator: "\n"))\n```")
                continue
            }

            if block.markdown.isEmpty {
                index += 1
                continue
            }

            if block.kind == "bullet" || block.kind == "numbered" || block.kind == "quote" {
                let groupKind = block.kind
                var groupLines: [String] = []
                var listCounter = 1
                while index < blocks.count && blocks[index].kind == groupKind && !blocks[index].markdown.isEmpty {
                    if groupKind == "numbered" {
                        let stripped = stripLeadingNumber(from: blocks[index].markdown)
                        groupLines.append("\(listCounter). \(stripped)")
                        listCounter += 1
                    } else {
                        groupLines.append(blocks[index].markdown)
                    }
                    index += 1
                }
                outputParts.append(groupLines.joined(separator: "\n"))
                continue
            }

            outputParts.append(block.markdown)
            index += 1
        }

        return outputParts.joined(separator: "\n\n")
    }

    private static func serializeInline(_ attributed: NSAttributedString, isHeading: Bool = false) -> String {
        var result = ""
        let fullRange = NSRange(location: 0, length: attributed.length)

        attributed.enumerateAttributes(in: fullRange, options: []) { attrs, range, _ in
            if let source = attrs[.markdownImageSource] as? String {
                let alt = (attrs[.markdownImageAlt] as? String) ?? ""
                result += "![\(alt)](\(source))"
                return
            }

            let text = (attributed.string as NSString).substring(with: range)
            if text.isEmpty { return }

            if let target = attrs[.markdownLinkTarget] as? String {
                result += "[\(text)](\(target))"
                return
            }

            if (attrs[.markdownInlineCode] as? Bool) == true {
                result += "`\(text)`"
                return
            }

            var wrapped = text
            let isUnderline = ((attrs[.underlineStyle] as? Int) ?? 0) != 0
            let font = attrs[.font] as? NSFont
            let traits = font.map { NSFontManager.shared.traits(of: $0) } ?? []
            let isBold = !isHeading && traits.contains(.boldFontMask)
            let isItalic = traits.contains(.italicFontMask)

            // Preserve leading/trailing whitespace outside emphasis markers.
            let leading = String(wrapped.prefix(while: { $0.isWhitespace }))
            let trimmedStart = wrapped.dropFirst(leading.count)
            let trailing = String(trimmedStart.reversed().prefix(while: { $0.isWhitespace }).reversed())
            let coreEnd = trimmedStart.index(trimmedStart.endIndex, offsetBy: -trailing.count)
            var core = String(trimmedStart[..<coreEnd])

            if !core.isEmpty {
                if isUnderline {
                    core = "<u>\(core)</u>"
                }
                if isItalic {
                    core = "*\(core)*"
                }
                if isBold {
                    core = "**\(core)**"
                }
                wrapped = leading + core + trailing
            }

            result += wrapped
        }

        return result
    }

    private static func stripLeadingNumber(from line: String) -> String {
        guard let dot = line.firstIndex(of: ".") else { return line }
        let afterDot = line.index(after: dot)
        guard afterDot < line.endIndex, line[afterDot] == " " else { return line }
        return String(line[line.index(after: afterDot)...])
    }

    // MARK: Block Line Matchers

    private static func parseHeadingLine(_ line: String) -> (level: Int, text: String)? {
        let markerCount = line.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(markerCount) else { return nil }
        let markerEnd = line.index(line.startIndex, offsetBy: markerCount)
        guard markerEnd < line.endIndex, line[markerEnd] == " " else { return nil }
        return (level: markerCount, text: String(line[line.index(after: markerEnd)...]))
    }

    private static func parseBulletLine(_ line: String) -> String? {
        if line.hasPrefix("- ") || line.hasPrefix("* ") {
            return String(line.dropFirst(2))
        }
        return nil
    }

    private static func parseNumberedLine(_ line: String) -> (number: Int, text: String)? {
        guard let dot = line.firstIndex(of: ".") else { return nil }
        let numberText = line[..<dot]
        guard let number = Int(numberText),
              line.index(after: dot) < line.endIndex,
              line[line.index(after: dot)] == " " else {
            return nil
        }
        return (number: number, text: String(line[line.index(dot, offsetBy: 2)...]))
    }

    private static func parseImageLine(_ line: String) -> (alt: String, source: String)? {
        guard line.hasPrefix("![") , let altEnd = line.range(of: "]("), line.hasSuffix(")") else { return nil }
        let altStart = line.index(line.startIndex, offsetBy: 2)
        let sourceStart = altEnd.upperBound
        let sourceEnd = line.index(before: line.endIndex)
        return (alt: String(line[altStart..<altEnd.lowerBound]), source: String(line[sourceStart..<sourceEnd]))
    }
}
