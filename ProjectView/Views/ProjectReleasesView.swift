//
//  ProjectReleasesView.swift
//  Newgit
//

import SwiftUI
import AppKit

struct ProjectReleasesView: View {
    let projectDirectory: String

    @State private var releases: [ProjectReleaseSummary] = []
    @State private var selectedTag: String? = nil
    @State private var selectedDetail: ProjectReleaseDetail? = nil
    @State private var isLoadingList: Bool = false
    @State private var isLoadingDetail: Bool = false
    @State private var isPublishingDraft: Bool = false
    @State private var errorMessage: String? = nil
    @State private var detailErrorMessage: String? = nil
    @State private var publishErrorMessage: String? = nil
    @State private var showingNewReleaseSheet: Bool = false

    private var selectedRelease: ProjectReleaseSummary? {
        guard let selectedTag else { return nil }
        return releases.first(where: { $0.tagName == selectedTag })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if isLoadingList {
                ProgressView("Loading releases...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage {
                ContentUnavailableView {
                    Label("Unable to Load Releases", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Retry") {
                        fetchReleases()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if releases.isEmpty {
                ContentUnavailableView {
                    Label("No Releases", systemImage: "tag")
                } description: {
                    Text("This repository doesn't have any GitHub releases yet.")
                } actions: {
                    Button {
                        showingNewReleaseSheet = true
                    } label: {
                        Label("New Release", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    releaseList
                        .frame(minWidth: 240, idealWidth: 280, maxWidth: 320)

                    Divider()

                    releaseDetailPane
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .navigationTitle("Releases")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    fetchReleases()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Refresh releases")
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingNewReleaseSheet = true
                } label: {
                    Image(systemName: "plus")
                }
                .help("Create a new release")
            }
        }
        .onAppear {
            fetchReleases()
        }
        .onChange(of: selectedTag) { _, newTag in
            if let newTag {
                fetchReleaseDetail(for: newTag)
            } else {
                selectedDetail = nil
                detailErrorMessage = nil
            }
        }
        .sheet(isPresented: $showingNewReleaseSheet, onDismiss: {
            fetchReleases()
        }) {
            ReleaseView(projectDirectory: projectDirectory)
        }
        .alert("Could Not Publish Release", isPresented: Binding(
            get: { publishErrorMessage != nil },
            set: { if !$0 { publishErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(publishErrorMessage ?? "")
        }
    }

    private var releaseList: some View {
        List(releases, id: \.tagName) { release in
            Button {
                selectedTag = release.tagName
            } label: {
                VStack(alignment: .leading) {
                    HStack(spacing: 6) {
                        Text(release.displayName)
                            .font(.callout)
                            .fontWeight(.medium)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            
                        Spacer()
                        if release.isDraft {
                            badge("Draft", color: .orange)
                        } else if release.isPrerelease {
                            badge("Pre-release", color: .purple)
                        } else if release.isLatest == true {
                            badge("Latest", color: .green)
                        }
                        if selectedTag == release.tagName {
                            Image(systemName: "checkmark")
                                .foregroundStyle(.secondary)
                        }
                    }
                    HStack(spacing: 6) {
                        Text(release.tagName)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                        if let formatted = formattedDate(release.displayDateString) {
                            Text("·")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(formatted)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .listStyle(.plain)
    }

    @ViewBuilder
    private var releaseDetailPane: some View {
        if let release = selectedRelease {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text(release.displayName)
                                    .font(.title2)
                                    .bold()
                                if release.isDraft {
                                    badge("Draft", color: .orange)
                                } else if release.isPrerelease {
                                    badge("Pre-release", color: .purple)
                                } else if release.isLatest == true {
                                    badge("Latest", color: .green)
                                }
                            }
                            HStack(spacing: 8) {
                                Label(release.tagName, systemImage: "tag")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                if let formatted = formattedDate(release.displayDateString) {
                                    Text(release.isDraft ? "Created \(formatted)" : "Published \(formatted)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }

                        Spacer()

                        if release.isDraft {
                            Button {
                                publishDraft(tag: release.tagName)
                            } label: {
                                if isPublishingDraft {
                                    HStack(spacing: 6) {
                                        ProgressView()
                                            .controlSize(.small)
                                        Text("Publishing…")
                                    }
                                } else {
                                    Label("Publish Release", systemImage: "paperplane")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(isPublishingDraft)
                        }

                        if let urlString = selectedDetail?.url, let url = URL(string: urlString) {
                            Button {
                                NSWorkspace.shared.open(url)
                            } label: {
                                Label("Open on GitHub", systemImage: "arrow.up.right.square")
                            }
                        }
                    }

                    Divider()

                    if isLoadingDetail {
                        ProgressView("Loading release notes...")
                            .padding(.vertical, 12)
                    } else if let detailErrorMessage {
                        Text(detailErrorMessage)
                            .font(.callout)
                            .foregroundStyle(.red)
                    } else if let detail = selectedDetail {
                        let body = detail.body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        if body.isEmpty {
                            Text("No release notes provided.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        } else {
                            ReadmePreview(
                                markdown: body,
                                projectDirectory: projectDirectory,
                                wrapsInScrollView: false
                            )
                        }

                        if let assets = detail.assets, !assets.isEmpty {
                            Divider()
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Assets (\(assets.count))")
                                    .font(.headline)
                                ForEach(assets) { asset in
                                    HStack(spacing: 8) {
                                        Image(systemName: "doc.zipper")
                                            .foregroundStyle(.secondary)
                                        Text(asset.name)
                                            .font(.callout)
                                            .lineLimit(1)
                                        Spacer()
                                        if let size = asset.size {
                                            Text(formattedBytes(size))
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        if let downloads = asset.downloadCount {
                                            Text("\(downloads) dl")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        if let urlString = asset.url, let url = URL(string: urlString) {
                                            Button {
                                                NSWorkspace.shared.open(url)
                                            } label: {
                                                Image(systemName: "arrow.down.circle")
                                            }
                                            .buttonStyle(.borderless)
                                            .help("Open asset URL")
                                        }
                                    }
                                    .padding(.vertical, 4)
                                    .padding(.horizontal, 8)
                                    .background(
                                        Color(nsColor: .controlBackgroundColor),
                                        in: RoundedRectangle(cornerRadius: 6)
                                    )
                                }
                            }
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            Text("Select a release")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2)
            .fontWeight(.semibold)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.16), in: Capsule())
            .foregroundStyle(color)
    }

    private func publishDraft(tag: String) {
        isPublishingDraft = true
        publishErrorMessage = nil
        let cwd = projectDirectory
        DispatchQueue.global(qos: .userInitiated).async {
            let result = runGHCommand(["release", "edit", tag, "--draft=false"], currentDirectory: cwd)
            DispatchQueue.main.async {
                isPublishingDraft = false
                if result.status == 0 {
                    fetchReleases()
                } else {
                    let trimmed = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
                    publishErrorMessage = trimmed.isEmpty ? "Could not publish draft release \(tag)." : trimmed
                }
            }
        }
    }

    private func fetchReleases() {
        isLoadingList = true
        errorMessage = nil
        let cwd = projectDirectory
        DispatchQueue.global(qos: .userInitiated).async {
            let args = [
                "release", "list",
                "--json", "tagName,name,isDraft,isPrerelease,isLatest,publishedAt,createdAt",
                "--limit", "30"
            ]
            let result = runGHCommand(args, currentDirectory: cwd)
            DispatchQueue.main.async {
                isLoadingList = false
                guard result.status == 0 else {
                    let trimmed = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
                    errorMessage = trimmed.isEmpty ? "Could not load releases." : trimmed
                    releases = []
                    selectedTag = nil
                    return
                }
                guard let jsonString = extractJSONPayload(from: result.output, opening: "[", closing: "]"),
                      let data = jsonString.data(using: .utf8) else {
                    errorMessage = "Could not decode release list."
                    return
                }
                do {
                    let decoded = try JSONDecoder().decode([ProjectReleaseSummary].self, from: data)
                    releases = decoded
                    if let current = selectedTag, decoded.contains(where: { $0.tagName == current }) {
                        fetchReleaseDetail(for: current)
                    } else {
                        selectedTag = decoded.first?.tagName
                    }
                } catch {
                    errorMessage = "Failed to parse releases: \(error.localizedDescription)"
                    releases = []
                    selectedTag = nil
                }
            }
        }
    }

    private func fetchReleaseDetail(for tag: String) {
        isLoadingDetail = true
        detailErrorMessage = nil
        selectedDetail = nil
        let cwd = projectDirectory
        DispatchQueue.global(qos: .userInitiated).async {
            let args = [
                "release", "view", tag,
                "--json", "tagName,name,body,isDraft,isPrerelease,publishedAt,url,assets"
            ]
            let result = runGHCommand(args, currentDirectory: cwd)
            DispatchQueue.main.async {
                guard selectedTag == tag else { return }
                isLoadingDetail = false
                guard result.status == 0 else {
                    let trimmed = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
                    detailErrorMessage = trimmed.isEmpty ? "Could not load release details." : trimmed
                    return
                }
                guard let jsonString = extractJSONPayload(from: result.output, opening: "{", closing: "}"),
                      let data = jsonString.data(using: .utf8) else {
                    detailErrorMessage = "Could not decode release details."
                    return
                }
                do {
                    selectedDetail = try JSONDecoder().decode(ProjectReleaseDetail.self, from: data)
                } catch {
                    detailErrorMessage = "Failed to parse release details: \(error.localizedDescription)"
                }
            }
        }
    }

    private func extractJSONPayload(from output: String, opening: Character, closing: Character) -> String? {
        guard let start = output.firstIndex(of: opening),
              let end = output.lastIndex(of: closing),
              start <= end else {
            return nil
        }
        return String(output[start...end])
    }

    private func formattedDate(_ isoString: String?) -> String? {
        guard let isoString, !isoString.isEmpty else { return nil }
        let formatter = ISO8601DateFormatter()
        let date = formatter.date(from: isoString) ?? {
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return fractional.date(from: isoString)
        }()
        guard let date else { return nil }
        let display = DateFormatter()
        display.dateStyle = .medium
        display.timeStyle = .none
        return display.string(from: date)
    }

    private func formattedBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}
