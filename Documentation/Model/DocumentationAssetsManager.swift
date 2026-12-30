//
//  DocumentationAssetsManager.swift
//  Newgit
//

import Foundation

enum DocumentationAssetsManager {
    struct DeduplicationResult {
        let trashedCount: Int
        let rewrittenContent: String?
        let skippedExternalFiles: [String]
        let errors: [String]
    }

    private static let skippedDirectories: Set<String> = [
        ".git", ".build", "DerivedData", "node_modules", "build", "Packages"
    ]
    private static let documentExtensions: Set<String> = [
        "md", "markdown", "newgit"
    ]
    private static let maxScanFileBytes = 2_000_000

    static func scan(
        projectDirectory: String,
        folderRelativePath: String,
        liveDocumentationContent: String? = nil,
        targetDocumentFileName: String = DocumentationView.documentationFileName
    ) -> [DocumentationAssetItem] {
        let rootURL = URL(fileURLWithPath: projectDirectory)
        let folderURL = rootURL.appendingPathComponent(folderRelativePath, isDirectory: true)
        let fm = FileManager.default

        guard let entries = try? fm.contentsOfDirectory(
            at: folderURL,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey, .isHiddenKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let corpora = collectDocumentCorpora(
            in: rootURL,
            liveDocumentationContent: liveDocumentationContent,
            targetDocumentFileName: targetDocumentFileName
        )

        struct RawAsset {
            let url: URL
            let fileName: String
            let relativePath: String
            let byteCount: Int64
            let modifiedAt: Double
            let isImage: Bool
            let referencedBy: [String]
        }

        let isDefaultDocsFolder = folderRelativePath == RichMarkdownImageImporter.defaultFolderName
        var rawAssets: [RawAsset] = []
        for fileURL in entries {
            let fileName = fileURL.lastPathComponent
            if isDefaultDocsFolder && fileName == DocumentationHashManifest.fileName {
                continue
            }
            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]),
                  values.isRegularFile == true else {
                continue
            }

            let encodedName = fileName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? fileName
            let relPath = folderRelativePath.isEmpty ? fileName : "\(folderRelativePath)/\(fileName)"
            let encodedRelPath = relPath.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? relPath
            let byteCount = Int64(values.fileSize ?? 0)
            let modifiedAt = values.contentModificationDate?.timeIntervalSince1970 ?? 0
            let isImage = RichMarkdownImageImporter.isImageFileURL(fileURL)

            var matchedDocs: [String] = []
            for corpus in corpora {
                let text = corpus.content
                if content(text, references: fileName) ||
                    (encodedName != fileName && content(text, references: encodedName)) ||
                    content(text, references: relPath) ||
                    (encodedRelPath != relPath && content(text, references: encodedRelPath)) {
                    matchedDocs.append(corpus.displayName)
                }
            }

            rawAssets.append(
                RawAsset(
                    url: fileURL,
                    fileName: fileName,
                    relativePath: relPath,
                    byteCount: byteCount,
                    modifiedAt: modifiedAt,
                    isImage: isImage,
                    referencedBy: matchedDocs
                )
            )
        }

        var manifest = DocumentationHashManifest.load(from: projectDirectory)
        var didMutateManifest = false
        let indicesBySize = Dictionary(grouping: rawAssets.indices) { rawAssets[$0].byteCount }
        var hashesByIndex: [Int: String] = [:]
        var indicesByHash: [String: [Int]] = [:]
        var presentKeys = Set<String>()

        for idx in rawAssets.indices {
            let raw = rawAssets[idx]
            let key = raw.relativePath
            presentKeys.insert(key)
            let sharesSize = (indicesBySize[raw.byteCount]?.count ?? 0) > 1
            guard raw.isImage || sharesSize else {
                continue
            }
            if let result = DocumentationHashManifest.cachedOrComputedHash(
                for: raw.url,
                relativeKey: key,
                byteCount: raw.byteCount,
                modifiedAt: raw.modifiedAt,
                manifest: &manifest
            ) {
                hashesByIndex[idx] = result.hash
                if result.didMutate {
                    didMutateManifest = true
                }
                if sharesSize {
                    indicesByHash[result.hash, default: []].append(idx)
                }
            }
        }

        // Prune stale manifest entries for direct children of the scanned folder.
        let folderPrefix = folderRelativePath.isEmpty ? "" : "\(folderRelativePath)/"
        for key in Array(manifest.images.keys) {
            let matchesFolder: Bool
            if folderPrefix.isEmpty {
                matchesFolder = !key.contains("/")
            } else {
                matchesFolder = key.hasPrefix(folderPrefix) && !key.dropFirst(folderPrefix.count).contains("/")
            }
            if matchesFolder && !presentKeys.contains(key) {
                manifest.images.removeValue(forKey: key)
                didMutateManifest = true
            }
        }

        if didMutateManifest {
            DocumentationHashManifest.save(manifest, in: projectDirectory)
        }

        let docFileName = targetDocumentFileName
        var duplicateOfByIndex: [Int: String] = [:]

        for (_, group) in indicesByHash where group.count > 1 {
            let sortedGroup = group.sorted { lhsIdx, rhsIdx in
                let lhs = rawAssets[lhsIdx]
                let rhs = rawAssets[rhsIdx]
                if lhs.referencedBy.count != rhs.referencedBy.count {
                    return lhs.referencedBy.count > rhs.referencedBy.count
                }
                let lhsExternal = lhs.referencedBy.contains { $0 != docFileName }
                let rhsExternal = rhs.referencedBy.contains { $0 != docFileName }
                if lhsExternal != rhsExternal {
                    return lhsExternal && !rhsExternal
                }
                if lhs.fileName.count != rhs.fileName.count {
                    return lhs.fileName.count < rhs.fileName.count
                }
                return lhs.fileName.localizedCaseInsensitiveCompare(rhs.fileName) == .orderedAscending
            }
            let canonical = rawAssets[sortedGroup[0]]
            for duplicateIdx in sortedGroup.dropFirst() {
                duplicateOfByIndex[duplicateIdx] = canonical.fileName
            }
        }

        let items = rawAssets.indices.map { idx -> DocumentationAssetItem in
            let raw = rawAssets[idx]
            return DocumentationAssetItem(
                url: raw.url,
                fileName: raw.fileName,
                relativePath: raw.relativePath,
                byteCount: raw.byteCount,
                isImage: raw.isImage,
                referencedBy: raw.referencedBy,
                contentHash: hashesByIndex[idx],
                duplicateOf: duplicateOfByIndex[idx]
            )
        }

        return items.sorted { lhs, rhs in
            if lhs.isUnused != rhs.isUnused {
                return lhs.isUnused && !rhs.isUnused
            }
            if lhs.isDuplicate != rhs.isDuplicate {
                return lhs.isDuplicate && !rhs.isDuplicate
            }
            return lhs.fileName.localizedCaseInsensitiveCompare(rhs.fileName) == .orderedAscending
        }
    }

    static func moveToTrash(
        _ items: [DocumentationAssetItem],
        projectDirectory: String? = nil
    ) -> (trashedCount: Int, errors: [String]) {
        var trashed = 0
        var trashedURLs: [URL] = []
        var errors: [String] = []
        let fm = FileManager.default
        for item in items {
            do {
                try fm.trashItem(at: item.url, resultingItemURL: nil)
                trashed += 1
                trashedURLs.append(item.url)
            } catch {
                errors.append("\(item.fileName): \(error.localizedDescription)")
            }
        }
        if let projectDirectory, !trashedURLs.isEmpty {
            DocumentationHashManifest.remove(fileURLs: trashedURLs, in: projectDirectory)
        }
        return (trashedCount: trashed, errors: errors)
    }

    static func deduplicateAndTrash(
        duplicates: [DocumentationAssetItem],
        allItems: [DocumentationAssetItem],
        liveDocumentationContent: String,
        projectDirectory: String? = nil,
        targetDocumentFileName: String = DocumentationView.documentationFileName
    ) -> DeduplicationResult {
        var canonicalByHash: [String: DocumentationAssetItem] = [:]
        for item in allItems where !item.isDuplicate {
            if let hash = item.contentHash {
                canonicalByHash[hash] = item
            }
        }

        let docFileName = targetDocumentFileName
        let fm = FileManager.default
        var updatedContent = liveDocumentationContent
        var didRewrite = false
        var trashedCount = 0
        var trashedURLs: [URL] = []
        var skippedExternalFiles: [String] = []
        var errors: [String] = []

        for item in duplicates {
            guard item.isDuplicate,
                  let hash = item.contentHash,
                  let canonical = canonicalByHash[hash] else {
                continue
            }

            if item.hasExternalReferences {
                skippedExternalFiles.append(item.fileName)
                continue
            }

            var candidateContent = updatedContent
            var itemRewrote = false
            if item.referencedBy.contains(docFileName) {
                let rewritten = replaceAssetReferences(
                    in: candidateContent,
                    from: item,
                    to: canonical
                )
                if rewritten != candidateContent {
                    candidateContent = rewritten
                    itemRewrote = true
                }
            }

            do {
                try fm.trashItem(at: item.url, resultingItemURL: nil)
                trashedCount += 1
                trashedURLs.append(item.url)
                if itemRewrote {
                    updatedContent = candidateContent
                    didRewrite = true
                }
            } catch {
                errors.append("\(item.fileName): \(error.localizedDescription)")
            }
        }

        if let projectDirectory, !trashedURLs.isEmpty {
            DocumentationHashManifest.remove(fileURLs: trashedURLs, in: projectDirectory)
        }

        return DeduplicationResult(
            trashedCount: trashedCount,
            rewrittenContent: didRewrite ? updatedContent : nil,
            skippedExternalFiles: skippedExternalFiles,
            errors: errors
        )
    }

    private static func content(_ text: String, references needle: String) -> Bool {
        guard !needle.isEmpty else { return false }
        let escaped = NSRegularExpression.escapedPattern(for: needle)
        let pattern = "(?<![A-Za-z0-9._-])\(escaped)(?![A-Za-z0-9._-])"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return text.range(of: needle, options: .caseInsensitive) != nil
        }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, options: [], range: nsRange) != nil
    }

    private static func replaceAssetReferences(
        in content: String,
        from duplicate: DocumentationAssetItem,
        to canonical: DocumentationAssetItem
    ) -> String {
        let encodedOldRel = duplicate.relativePath.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? duplicate.relativePath
        let encodedNewRel = canonical.relativePath.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? canonical.relativePath
        let encodedOldName = duplicate.fileName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? duplicate.fileName
        let encodedNewName = canonical.fileName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? canonical.fileName

        var pairs: [(old: String, new: String)] = [
            (encodedOldRel, encodedNewRel),
            (duplicate.relativePath, canonical.relativePath),
            (encodedOldName, encodedNewName),
            (duplicate.fileName, canonical.fileName)
        ]

        var seen = Set<String>()
        pairs = pairs.filter { pair in
            guard pair.old != pair.new else { return false }
            return seen.insert(pair.old.lowercased()).inserted
        }.sorted { $0.old.count > $1.old.count }

        var result = content
        for pair in pairs {
            let escaped = NSRegularExpression.escapedPattern(for: pair.old)
            let pattern = "(?<![A-Za-z0-9._-])\(escaped)(?![A-Za-z0-9._-])"
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                continue
            }
            let nsRange = NSRange(result.startIndex..<result.endIndex, in: result)
            let template = NSRegularExpression.escapedTemplate(for: pair.new)
            result = regex.stringByReplacingMatches(in: result, options: [], range: nsRange, withTemplate: template)
        }
        return result
    }

    private static func collectDocumentCorpora(
        in rootURL: URL,
        liveDocumentationContent: String?,
        targetDocumentFileName: String = DocumentationView.documentationFileName
    ) -> [(displayName: String, content: String)] {
        var corpora: [(displayName: String, content: String)] = []
        let docFileName = targetDocumentFileName
        let standardizedRoot = rootURL.standardizedFileURL.path

        if let liveDocumentationContent {
            corpora.append((displayName: docFileName, content: liveDocumentationContent))
        }

        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return corpora
        }

        while let url = enumerator.nextObject() as? URL {
            let name = url.lastPathComponent
            if let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .fileSizeKey]) {
                if values.isDirectory == true {
                    if skippedDirectories.contains(name) {
                        enumerator.skipDescendants()
                    }
                    continue
                }
                guard values.isRegularFile == true else { continue }
                if let size = values.fileSize, size > maxScanFileBytes { continue }
            }

            let ext = url.pathExtension.lowercased()
            guard documentExtensions.contains(ext),
                  name != DocumentationHashManifest.fileName else { continue }

            let stdPath = url.standardizedFileURL.path
            let displayName = stdPath.hasPrefix(standardizedRoot + "/")
                ? String(stdPath.dropFirst(standardizedRoot.count + 1))
                : name

            if liveDocumentationContent != nil && displayName == docFileName {
                continue
            }

            if let text = try? String(contentsOf: url, encoding: .utf8) {
                corpora.append((displayName: displayName, content: text))
            }
        }

        return corpora
    }
}
