//
//  ProjectModels.swift
//  Newgit
//

import Foundation

enum ProjectSidebarSelection: Hashable {
    case files
    case pullRequests
    case issues
    case releases
    case insights
    case blame
    case ignoredFiles
    case readme
    case documentationOverview
    case documentationSection(Int)
}

enum ProjectPrimaryTab: String, CaseIterable, Identifiable {
    case files
    case insights
    case issues
    case pullRequests
    case ignoredFiles
    case blame
    case readme
    case releases

    var id: String { rawValue }

    var title: String {
        switch self {
        case .files: return "Files"
        case .pullRequests: return "Pull Requests"
        case .issues: return "Issues"
        case .releases: return "Releases"
        case .insights: return "Insights"
        case .blame: return "Blame"
        case .ignoredFiles: return "Ignored Files"
        case .readme: return "README"
        }
    }

    var systemImage: String {
        switch self {
        case .files: return "folder"
        case .pullRequests: return "arrow.triangle.pull"
        case .issues: return "exclamationmark.circle"
        case .releases: return "tag"
        case .insights: return "lightbulb"
        case .blame: return "clock.arrow.circlepath"
        case .ignoredFiles: return "eye.slash"
        case .readme: return "doc.text"
        }
    }

    var selection: ProjectSidebarSelection {
        switch self {
        case .files: return .files
        case .issues: return .issues
        case .pullRequests: return .pullRequests
        case .insights: return .insights
        case .blame: return .blame
        case .ignoredFiles: return .ignoredFiles
        case .readme: return .readme
        case .releases: return .releases
        }
    }
}

struct ProjectReleaseSummary: Identifiable, Decodable, Equatable {
    let tagName: String
    let name: String?
    let isDraft: Bool
    let isPrerelease: Bool
    let isLatest: Bool?
    let publishedAt: String?
    let createdAt: String?

    var id: String { tagName }

    var displayName: String {
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return name
        }
        return tagName
    }

    var displayDateString: String? {
        publishedAt ?? createdAt
    }
}

struct ProjectReleaseAsset: Identifiable, Decodable, Equatable {
    let name: String
    let size: Int64?
    let downloadCount: Int?
    let url: String?

    var id: String { name }
}

struct ProjectReleaseDetail: Decodable, Equatable {
    let tagName: String
    let name: String?
    let body: String?
    let isDraft: Bool
    let isPrerelease: Bool
    let publishedAt: String?
    let url: String?
    let assets: [ProjectReleaseAsset]?
}
