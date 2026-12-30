//
//  ProjectInsightsView.swift
//  Newgit
//

import SwiftUI
import AppKit

struct ProjectInsightsView: View {
    let projectDirectory: String

    @State private var repoStatus: RepoStatusSnapshot? = nil
    @State private var isLoading: Bool = false
    @State private var isPerformingAction: Bool = false
    @State private var alertTitle: String = ""
    @State private var alertMessage: String = ""
    @State private var showAlert: Bool = false

    var body: some View {
        Group {
            if let repoStatus {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        statusHeader(for: repoStatus)

                        if repoStatus.insights.isEmpty {
                            ContentUnavailableView(
                                "All Clear",
                                systemImage: "checkmark.circle",
                                description: Text("No actionable insights for this repository right now.")
                            )
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 32)
                        } else {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(repoStatus.insights) { insight in
                                    insightRow(for: insight, status: repoStatus)
                                }
                            }
                        }
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if isLoading {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Checking repo insights...")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView {
                    Label("No Insights Available", systemImage: "lightbulb")
                } description: {
                    Text("Unable to load repository status.")
                } actions: {
                    Button("Retry") {
                        loadRepoStatus()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("Insights")
        .toolbar {
            ToolbarItem(placement: .automatic) {
                if isLoading || isPerformingAction {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Button {
                        loadRepoStatus()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("Refresh repo insights")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                if let pr = repoStatus?.associatedPullRequest,
                   let url = URL(string: pr.url),
                   !pr.url.isEmpty {
                    Button("Open PR #\(pr.number)") {
                        NSWorkspace.shared.open(url)
                    }
                    .help("Open pull request #\(pr.number)")
                }
            }
        }
        .alert(alertTitle, isPresented: $showAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage)
        }
        .onAppear {
            loadRepoStatus()
        }
        .onChange(of: projectDirectory) { _, _ in
            loadRepoStatus()
        }
    }

    private func statusHeader(for status: RepoStatusSnapshot) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(status.primarySummary)
                    .font(.headline)
                Text(statusMetadata(for: status))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.secondary.opacity(0.16), lineWidth: 1)
        )
    }

    private func insightRow(for insight: RepoInsight, status: RepoStatusSnapshot) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: iconName(for: insight.severity))
                .foregroundStyle(color(for: insight.severity))
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 2) {
                Text(insight.title)
                    .font(.subheadline)
                    .bold()
                Text(insight.detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 12)

            if shouldShowPullButton(for: insight, status: status) {
                Button("Pull") {
                    performPull()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(isPerformingAction)
            } else if shouldShowPushButton(for: insight, status: status) {
                Button("Push Now") {
                    pushCurrentBranch(branch: status.currentBranch)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(isPerformingAction)
            }
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }

    private func statusMetadata(for status: RepoStatusSnapshot) -> String {
        var parts: [String] = ["Branch: \(status.currentBranch)"]
        if let upstream = status.upstreamBranch {
            parts.append("Upstream: \(upstream)")
        } else if !status.isDetachedHead {
            parts.append("Upstream: none")
        }
        if status.changedFileCount > 0 {
            parts.append("Changes: \(status.changedFileCount)")
        }
        if status.stashCount > 0 {
            parts.append("Stashes: \(status.stashCount)")
        }
        return parts.joined(separator: " • ")
    }

    private func iconName(for severity: RepoInsight.Severity) -> String {
        switch severity {
        case .info: return "lightbulb"
        case .warning: return "exclamationmark.triangle"
        case .critical: return "xmark.octagon"
        }
    }

    private func color(for severity: RepoInsight.Severity) -> Color {
        switch severity {
        case .info: return .blue
        case .warning: return .orange
        case .critical: return .red
        }
    }

    private func shouldShowPullButton(for insight: RepoInsight, status: RepoStatusSnapshot) -> Bool {
        insight.title == "Remote has new commits" && status.behindCount > 0
    }

    private func shouldShowPushButton(for insight: RepoInsight, status: RepoStatusSnapshot) -> Bool {
        if status.hasConflicts || status.behindCount > 0 || status.isDetachedHead {
            return false
        }
        if insight.title == "Ready to publish" && status.aheadCount > 0 {
            return true
        }
        return insight.title == "Branch is local only" || insight.title == "Branch is not tracking remote"
    }

    private func loadRepoStatus() {
        isLoading = true
        let directory = projectDirectory
        DispatchQueue.global(qos: .userInitiated).async {
            let snapshot = RepoStatusEngine.load(projectDirectory: directory)
            DispatchQueue.main.async {
                guard self.projectDirectory == directory else { return }
                self.repoStatus = snapshot
                self.isLoading = false
            }
        }
    }

    private func performPull() {
        isPerformingAction = true
        let directory = projectDirectory
        DispatchQueue.global(qos: .userInitiated).async {
            let escapedDirectory = shellEscape(directory)
            let res = runCommand("cd \(escapedDirectory) && git pull --no-rebase")
            let snapshot = RepoStatusEngine.load(projectDirectory: directory)
            DispatchQueue.main.async {
                guard self.projectDirectory == directory else { return }
                self.repoStatus = snapshot
                self.isPerformingAction = false
                let msg = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
                if res.status == 0 {
                    self.alertTitle = "Pull completed"
                    self.alertMessage = msg.isEmpty ? "Pulled changes successfully." : msg
                } else {
                    self.alertTitle = "Pull failed"
                    self.alertMessage = msg.isEmpty ? "git pull returned an error." : msg
                }
                self.showAlert = true
            }
        }
    }

    private func pushCurrentBranch(branch rawBranch: String) {
        let branch = rawBranch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !branch.isEmpty else {
            alertTitle = "Push failed"
            alertMessage = "Newgit couldn't tell which branch is currently checked out."
            showAlert = true
            return
        }

        isPerformingAction = true
        let directory = projectDirectory
        DispatchQueue.global(qos: .userInitiated).async {
            let escapedDirectory = shellEscape(directory)
            let upstreamCheck = runCommand("cd \(escapedDirectory) && git rev-parse --abbrev-ref --symbolic-full-name @{u} 2>/dev/null")
            let pushCmd: String
            if upstreamCheck.status == 0 {
                pushCmd = "cd \(escapedDirectory) && git push"
            } else {
                pushCmd = "cd \(escapedDirectory) && git push --set-upstream origin \(shellEscape(branch))"
            }
            let res = runCommand(pushCmd)
            let snapshot = RepoStatusEngine.load(projectDirectory: directory)
            DispatchQueue.main.async {
                guard self.projectDirectory == directory else { return }
                self.repoStatus = snapshot
                self.isPerformingAction = false
                let output = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
                if res.status == 0 {
                    self.alertTitle = "Published to GitHub"
                    self.alertMessage = output.isEmpty
                        ? "\(branch) was pushed successfully."
                        : "\(branch) was pushed successfully.\n\n\(output)"
                } else {
                    self.alertTitle = "Push failed"
                    self.alertMessage = output.isEmpty
                        ? "Newgit couldn't push \(branch) right now."
                        : output
                }
                self.showAlert = true
            }
        }
    }

    private func shellEscape(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
