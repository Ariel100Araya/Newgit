//
//  PushView.swift
//  Newgit
//
//  Created by Ariel Araya-Madrigal on 12/7/25.
//

import SwiftUI
import SwiftData
import ConfettiSwiftUI
#if os(macOS)
import AppKit
#endif

struct PushView: View {
    @State private var commandInput: String = ""
    @State private var changeDirCommand: String = ""
    @State private var pushTitle: String = ""
    @State private var showDescription: Bool = false
    @State private var pushDescription: String = ""
    @State var projectDirectory: String
    // Callback invoked on successful push so parent can refresh repository state
    var onSuccess: (() -> Void)? = nil
    @State private var showCommandOutput: Bool = false
    // Error UI state: only used to surface failures
    @State private var showErrorAlert: Bool = false
    @State private var errorSummary: String = ""
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State var showSuccessView: Bool = false
    @State private var commandOutput: String = ""
    @State private var isProcessing: Bool = false
    @State private var trigger: Int = 0
    var body: some View {
        VStack (alignment: .leading) {
            // MARK: if succeded, have a 5 second success view
            if showSuccessView {
                VStack {
                    Image(systemName: "checkmark.circle")
                        .imageScale(.large)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.green)
                        .font(.largeTitle)
                        .padding()
                        .confettiCannon(trigger: $trigger)
                    Text("It’s on it’s way!")
                        .padding()
                        .font(.system(.title2, weight: .bold))
                }
                .padding()
            } else {
                Text("Enter a push title")
                    .padding([.leading, .top, .trailing])
                    .font(.title2)
                    .bold()
                HStack {
                    TextField("Enter a push title", text: $pushTitle)
                        .padding(.trailing)
                        .onSubmit {
                            performPush()
                            trigger += 1
                        }
                    
                    if #available(macOS 26.0, *) {
                        Button(action: {
                            performPush()
                            trigger += 1
                        }) {
                            Text(isProcessing ? "Working..." : "Push")
                        }
                        .glassEffect()
                        .buttonStyle(.borderedProminent)
                        .disabled(isProcessing)
                        .padding()
                    } else {
                        // Fallback on earlier versions
                        Button(action: {
                            performPush()
                            trigger += 1
                        }) {
                            Text(isProcessing ? "Working..." : "Push")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isProcessing)
                        .padding()
                    }
                }
                .padding([.leading, .trailing])

                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Add description", isOn: $showDescription.animation(.easeInOut(duration: 0.2)))
                        .font(.subheadline)

                    if showDescription {
                        TextEditor(text: $pushDescription)
                            .font(.body)
                            .scrollContentBackground(.hidden)
                            .frame(maxWidth: .infinity, minHeight: 80, maxHeight: 160)
                            .padding(4)
                            .background(Color(.textBackgroundColor))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color.gray.opacity(0.25))
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(alignment: .topLeading) {
                                if pushDescription.isEmpty {
                                    Text("Optional commit description...")
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 6)
                                        .allowsHitTesting(false)
                                }
                            }
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .padding([.leading, .bottom, .trailing])
            }

            // Show command output only when an error occurred and user wants details
            if showCommandOutput {
                VStack(alignment: .leading) {
                    HStack {
                        Text("Command output")
                            .font(.headline)
                        Spacer()
                        Button("Copy") {
                            #if os(macOS)
                            let pb = NSPasteboard.general
                            pb.clearContents()
                            pb.setString(commandOutput, forType: .string)
                            #endif
                        }
                        .padding(.horizontal, 4)
                    }
                    .padding([.top, .horizontal])

                    ScrollView {
                        Text(commandOutput)
                            .font(.system(.body, design: .monospaced))
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minHeight: 180, maxHeight: 360)
                    .background(Color(.windowBackgroundColor))
                    .cornerRadius(8)
                    .padding([.leading, .bottom, .trailing])
                }
            }

        }
        // Error alert shows a short summary and an option to view details (which reveals the console)
        .alert(isPresented: $showErrorAlert) {
            Alert(title: Text("Push Failed"),
                  message: Text(errorSummary),
                  primaryButton: .default(Text("OK")),
                  secondaryButton: .default(Text("View Details"), action: {
                    showCommandOutput = true
                  }))
        }
        
     }

     // MARK: - Helpers
     private func shellEscape(_ s: String) -> String {
         return "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
     }

     private func parseLocalAndRemoteCounts(from output: String) -> (localOnly: Int, remoteOnly: Int)? {
         let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
         let parts = trimmed.components(separatedBy: CharacterSet.whitespacesAndNewlines).filter { !$0.isEmpty }
         if parts.count >= 2, let localOnly = Int(parts[0]), let remoteOnly = Int(parts[1]) {
             return (localOnly, remoteOnly)
         }
         return nil
     }

     private func currentBranchName(in escapedDirectory: String) -> (name: String?, output: String, status: Int32) {
         let branchCmd = "cd \(escapedDirectory) && git rev-parse --abbrev-ref HEAD"
         let branchRes = runCommand(branchCmd)
         let combined = "$ \(branchCmd)\n" + branchRes.output + "\nexit=\(branchRes.status)\n\n"
         let name = branchRes.status == 0
             ? branchRes.output.trimmingCharacters(in: .whitespacesAndNewlines)
             : nil
         return (name, combined, branchRes.status)
     }

     private func checkIfPullNeeded(in escapedDirectory: String) -> (needsPull: Bool, output: String, status: Int32) {
         var combined = ""

         let upstreamCmd = "cd \(escapedDirectory) && git rev-parse --abbrev-ref --symbolic-full-name @{u} 2>/dev/null"
         let upstreamRes = runCommand(upstreamCmd)
         combined += "$ \(upstreamCmd)\n" + upstreamRes.output + "\nexit=\(upstreamRes.status)\n\n"
         if upstreamRes.status != 0 {
             return (false, combined, 0)
         }

         let fetchCmd = "cd \(escapedDirectory) && git fetch"
         let fetchRes = runCommand(fetchCmd)
         combined += "$ \(fetchCmd)\n" + fetchRes.output + "\nexit=\(fetchRes.status)\n\n"
         if fetchRes.status != 0 {
             return (false, combined, fetchRes.status)
         }

         let compareCmd = "cd \(escapedDirectory) && git rev-list --count --left-right HEAD...@{u} 2>/dev/null"
         let compareRes = runCommand(compareCmd)
         combined += "$ \(compareCmd)\n" + compareRes.output + "\nexit=\(compareRes.status)\n\n"
         guard compareRes.status == 0 else {
             return (false, combined, compareRes.status)
         }

         let counts = parseLocalAndRemoteCounts(from: compareRes.output) ?? (localOnly: 0, remoteOnly: 0)
         let needsPull = counts.remoteOnly > 0
         if needsPull {
             combined += "Remote is ahead by \(counts.remoteOnly) commit(s). Pull is required before pushing.\n\n"
         }
         return (needsPull, combined, 0)
     }

     private struct CommitCandidate {
         let status: String
         let path: String

         var isDeletion: Bool {
             status.contains("D")
         }
     }

     private func parsePorcelainStatus(_ output: String) -> [CommitCandidate] {
         let records = output.split(separator: "\0", omittingEmptySubsequences: true).map(String.init)
         var candidates: [CommitCandidate] = []
         var index = 0

         while index < records.count {
             let record = records[index]
             guard record.count >= 4 else {
                 index += 1
                 continue
             }

             let status = String(record.prefix(2))
             let pathStart = record.index(record.startIndex, offsetBy: 3)
             let firstPath = String(record[pathStart...])

             if status.contains("R") || status.contains("C") {
                 if index + 1 < records.count {
                     candidates.append(CommitCandidate(status: status, path: records[index + 1]))
                     index += 2
                 } else {
                     candidates.append(CommitCandidate(status: status, path: firstPath))
                     index += 1
                 }
             } else {
                 candidates.append(CommitCandidate(status: status, path: firstPath))
                 index += 1
             }
         }

         var seen = Set<String>()
         return candidates.filter { candidate in
             guard !candidate.path.isEmpty, !seen.contains(candidate.path) else { return false }
             seen.insert(candidate.path)
             return true
         }
     }

     private func pathMatchesGitIgnore(_ path: String, in escapedDirectory: String) -> Bool {
         let ignoredCmd = "cd \(escapedDirectory) && git check-ignore --quiet --no-index -- \(shellEscape(path))"
         return runCommand(ignoredCmd).status == 0
     }

     private func stageCommitCandidates(in escapedDirectory: String) -> (output: String, status: Int32) {
         var combined = ""
         let statusCmd = "cd \(escapedDirectory) && git status --porcelain -z"
         let statusRes = runCommand(statusCmd)
         combined += "$ \(statusCmd)\n" + statusRes.output.replacingOccurrences(of: "\0", with: "\n") + "\nexit=\(statusRes.status)\n\n"
         guard statusRes.status == 0 else {
             return (combined, statusRes.status)
         }

         let candidates = parsePorcelainStatus(statusRes.output)
         var stagedCount = 0
         var skippedIgnoredPaths: [String] = []

         for candidate in candidates {
             if pathMatchesGitIgnore(candidate.path, in: escapedDirectory) {
                 skippedIgnoredPaths.append(candidate.path)
                 let resetCmd = "cd \(escapedDirectory) && git reset -q -- \(shellEscape(candidate.path))"
                 let resetRes = runCommand(resetCmd)
                 combined += "$ \(resetCmd)\n" + resetRes.output + "\nexit=\(resetRes.status)\n\n"
                 continue
             }

             let addFlag = candidate.isDeletion ? "--all" : "--"
             let addCmd = "cd \(escapedDirectory) && git add \(addFlag) \(shellEscape(candidate.path))"
             let addRes = runCommand(addCmd)
             combined += "$ \(addCmd)\n" + addRes.output + "\nexit=\(addRes.status)\n\n"
             if addRes.status != 0 {
                 return (combined, addRes.status)
             }
             stagedCount += 1
         }

         if !skippedIgnoredPaths.isEmpty {
             combined += "Skipped ignored path\(skippedIgnoredPaths.count == 1 ? "" : "s"):\n"
             combined += skippedIgnoredPaths.map { "- \($0)" }.joined(separator: "\n")
             combined += "\n\n"
         }

         if stagedCount == 0 {
             combined += "No non-ignored working tree changes were staged.\n\n"
         }

         return (combined, 0)
     }

     private func performPush() {
         guard !isProcessing else { return }
         isProcessing = true
         commandOutput = "Starting..."

         let titleToCommit = pushTitle
         let descriptionToCommit = showDescription
             ? pushDescription.trimmingCharacters(in: .whitespacesAndNewlines)
             : ""

         // Run git commands on a background queue to avoid blocking the UI
         DispatchQueue.global(qos: .userInitiated).async {
             let dir = shellEscape(projectDirectory)
             let msg = shellEscape(titleToCommit)

             var combined = ""

             // Stage only paths that do not match .gitignore rules. This also keeps
             // already-tracked ignored paths out of the next commit.
             let addRes = stageCommitCandidates(in: dir)
             combined += addRes.output
             if addRes.status != 0 {
                 // Provide a short error summary and offer details
                 let short = addRes.output.split(separator: "\n").first.map(String.init) ?? "git add failed"
                 DispatchQueue.main.async {
                     self.commandOutput = combined
                     // show console because something went wrong
                     self.showCommandOutput = true
                     self.errorSummary = "git add failed: \(short)"
                     self.showErrorAlert = true
                     self.isProcessing = false
                     self.showSuccessView = false
                 }
                 return
             }

             // git commit (append body paragraph with a second -m flag when provided)
             let commitCmd: String
             if descriptionToCommit.isEmpty {
                 commitCmd = "cd \(dir) && git commit -m \(msg)"
             } else {
                 let body = shellEscape(descriptionToCommit)
                 commitCmd = "cd \(dir) && git commit -m \(msg) -m \(body)"
             }
             let commitRes = runCommand(commitCmd)
             combined += "$ \(commitCmd)\n" + commitRes.output + "\nexit=\(commitRes.status)\n\n"

             // If commit failed (non-zero) we may still want to push —
             // common case: "nothing to commit" means there were no new local changes but there may be local commits that need pushing.
             var shouldAttemptPushDespiteCommitFailure = false
             if commitRes.status != 0 {
                 let lower = commitRes.output.lowercased()
                 if lower.contains("nothing to commit") || lower.contains("no changes added to commit") || lower.contains("nothing added to commit") || lower.contains("nothing to commit, working tree clean") {
                     shouldAttemptPushDespiteCommitFailure = true
                 }
                 if !shouldAttemptPushDespiteCommitFailure {
                     let short = commitRes.output.split(separator: "\n").first.map(String.init) ?? "git commit failed"
                     DispatchQueue.main.async {
                         self.commandOutput = combined
                         // show console because something went wrong
                         self.showCommandOutput = true
                         self.errorSummary = "git commit failed: \(short)"
                         self.showErrorAlert = true
                         self.isProcessing = false
                         self.showSuccessView = false
                     }
                     return
                 }
             }

         let pullCheck = checkIfPullNeeded(in: dir)
         combined += pullCheck.output
         if pullCheck.status != 0 {
             let short = pullCheck.output.split(separator: "\n").last.map(String.init) ?? "Could not verify remote branch state"
             DispatchQueue.main.async {
                     self.commandOutput = combined
                     self.showCommandOutput = true
                     self.errorSummary = "Pre-push check failed: \(short)"
                     self.showErrorAlert = true
                     self.isProcessing = false
                     self.showSuccessView = false
                 }
                 return
             }
             if pullCheck.needsPull {
                 DispatchQueue.main.async {
                     self.commandOutput = combined
                     self.showCommandOutput = true
                     self.errorSummary = "Remote has new commits. Pull before pushing this branch."
                     self.showErrorAlert = true
                     self.isProcessing = false
                     self.showSuccessView = false
                 }
                 return
             }

             let upstreamCheckCmd = "cd \(dir) && git rev-parse --abbrev-ref --symbolic-full-name @{u} 2>/dev/null"
             let upstreamCheckRes = runCommand(upstreamCheckCmd)
             combined += "$ \(upstreamCheckCmd)\n" + upstreamCheckRes.output + "\nexit=\(upstreamCheckRes.status)\n\n"

             let pushCmd: String
             if upstreamCheckRes.status == 0 {
                 pushCmd = "cd \(dir) && git push"
             } else {
                 let branchInfo = currentBranchName(in: dir)
                 combined += branchInfo.output
                 guard branchInfo.status == 0, let branchName = branchInfo.name, !branchName.isEmpty else {
                     DispatchQueue.main.async {
                         self.commandOutput = combined
                         self.showCommandOutput = true
                         self.errorSummary = "Push failed: could not determine the current branch name."
                         self.showErrorAlert = true
                         self.isProcessing = false
                         self.showSuccessView = false
                     }
                     return
                 }
                 pushCmd = "cd \(dir) && git push --set-upstream origin \(shellEscape(branchName))"
             }

             // git push
             let pushRes = runCommand(pushCmd)
             combined += "$ \(pushCmd)\n" + pushRes.output + "\nexit=\(pushRes.status)\n\n"

             // Consider success if push succeeded. If commit succeeded and push succeeded -> success.
             // If commit failed with 'nothing to commit' but push succeeded, it's still a success.
             let success = (pushRes.status == 0)

             DispatchQueue.main.async {
                 self.commandOutput = combined
                 self.isProcessing = false
                 if success {
                    // ensure console is hidden on success so UI remains compact
                    self.showCommandOutput = false
                     self.showSuccessView = true
                     // Notify parent to refresh repository state
                     self.onSuccess?()
                     // show for 5 seconds then dismiss
                     DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                         self.showSuccessView = false
                         self.dismiss()
                     }
                 } else {
                     // Show an error alert with a short summary and allow viewing full details
                     let short = pushRes.output.split(separator: "\n").first.map(String.init) ?? "git push failed (exit=\(pushRes.status))"
                     self.errorSummary = "git push failed: \(short)"
                    // show console because something went wrong
                     self.showCommandOutput = true
                     self.showErrorAlert = true
                     // Keep showing command output for details
                     self.showSuccessView = false
                 }
             }
         }
     }
 }
