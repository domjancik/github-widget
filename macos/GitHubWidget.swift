import AppKit
import Darwin
import Foundation

private func githubWidgetSignalHandler(_ signalNumber: Int32) {
    GitHubWidgetLogger.logFatalSignal(signalNumber)
    Darwin.signal(signalNumber, SIG_DFL)
    Darwin.raise(signalNumber)
}

private enum DefaultsKey {
    static let displayMode = "githubWidget.displayMode"
    static let standardWindow = "githubWidget.standardWindow"
    static let fontScale = "githubWidget.fontScale"
    static let sortMode = "githubWidget.sortMode"
    static let backgroundOpacity = "githubWidget.backgroundOpacity"
    static let pinnedPullRequestIDs = "githubWidget.pinnedPullRequestIDs"
    static let positionCorner = "githubWidget.positionCorner"
    static let positionOffsetX = "githubWidget.positionOffsetX"
    static let positionOffsetY = "githubWidget.positionOffsetY"
    static let positionScreen = "githubWidget.positionScreen"
    static let expandedWidth = "githubWidget.expandedWidth"
    static let compactWidth = "githubWidget.compactWidth"
    static let expandedHeight = "githubWidget.expandedHeight"
    static let compactHeight = "githubWidget.compactHeight"
    static let pollIntervalSeconds = "githubWidget.pollIntervalSeconds"
    static let commandTimeoutSeconds = "githubWidget.commandTimeoutSeconds"
    static let searchLimit = "githubWidget.searchLimit"
}

private final class GitHubWidgetLogger {
    static let shared = GitHubWidgetLogger()

    static var logURL: URL {
        shared.logURL
    }

    private let lock = NSLock()
    private let logURL: URL
    private let rotatedLogURL: URL
    private static let maxLogBytes: UInt64 = 5 * 1024 * 1024

    private init() {
        let logsRoot: URL
        if let override = ProcessInfo.processInfo.environment["GITHUB_WIDGET_LOG_DIR"], !override.isEmpty {
            logsRoot = URL(fileURLWithPath: override, isDirectory: true)
        } else {
            logsRoot = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library")
                .appendingPathComponent("Logs")
                .appendingPathComponent("GitHub Widget")
        }
        try? FileManager.default.createDirectory(at: logsRoot, withIntermediateDirectories: true)
        logURL = logsRoot.appendingPathComponent("github-widget.log")
        rotatedLogURL = logsRoot.appendingPathComponent("github-widget.log.1")
        if !FileManager.default.fileExists(atPath: logURL.path) {
            FileManager.default.createFile(atPath: logURL.path, contents: nil)
        }
    }

    static func installCrashHandlers() {
        _ = shared
        NSSetUncaughtExceptionHandler { exception in
            GitHubWidgetLogger.error(
                "Uncaught NSException: \(exception.name.rawValue): \(exception.reason ?? "no reason")\n\(exception.callStackSymbols.joined(separator: "\n"))"
            )
        }

        for signalNumber in [SIGABRT, SIGILL, SIGTRAP, SIGSEGV, SIGFPE, SIGBUS, SIGPIPE] {
            Darwin.signal(signalNumber, githubWidgetSignalHandler)
        }

        info("App started. log=\(logURL.path)")
    }

    static func logFatalSignal(_ signalNumber: Int32) {
        error("Fatal signal \(signalNumber)\n\(Thread.callStackSymbols.joined(separator: "\n"))")
    }

    static func info(_ message: String) {
        shared.write(level: "INFO", message: message)
    }

    static func error(_ message: String) {
        shared.write(level: "ERROR", message: message)
    }

    static func commandFailure(arguments: [String], result: CommandResult) {
        let stderrLine = firstLogLine(result.stderr)
        let stdoutLine = firstLogLine(result.stdout)
        error(
            "Command failed: \(sanitizedCommand(arguments)) exit=\(result.exitCode) timedOut=\(result.timedOut) stderr=\"\(stderrLine)\" stdout=\"\(stdoutLine)\""
        )
    }

    static func decodeFailure(_ context: String, error: Error, stdout: String) {
        Self.error("\(context): \(error) stdoutBytes=\(stdout.utf8.count)")
    }

    private func write(level: String, message: String) {
        let line = "\(Self.timestamp()) [\(level)] \(message)\n"
        guard let data = line.data(using: .utf8) else {
            return
        }

        lock.lock()
        defer { lock.unlock() }

        do {
            rotateIfNeeded(appendingBytes: UInt64(data.count))
            let handle = try FileHandle(forWritingTo: logURL)
            handle.seekToEndOfFile()
            handle.write(data)
            handle.closeFile()
        } catch {
            NSLog("GitHub Widget log write failed: \(error.localizedDescription)")
        }
    }

    private func rotateIfNeeded(appendingBytes bytes: UInt64) {
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: logURL.path) {
            fileManager.createFile(atPath: logURL.path, contents: nil)
            return
        }

        guard let attributes = try? fileManager.attributesOfItem(atPath: logURL.path),
              let size = attributes[.size] as? NSNumber,
              size.uint64Value + bytes > Self.maxLogBytes else {
            return
        }

        do {
            if fileManager.fileExists(atPath: rotatedLogURL.path) {
                try fileManager.removeItem(at: rotatedLogURL)
            }
            try fileManager.moveItem(at: logURL, to: rotatedLogURL)
            fileManager.createFile(atPath: logURL.path, contents: nil)
        } catch {
            NSLog("GitHub Widget log rotation failed: \(error.localizedDescription)")
        }
    }

    private static func timestamp() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: Date())
    }

    private static func firstLogLine(_ value: String) -> String {
        value
            .split(separator: "\n")
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }?
            .prefix(260)
            .description ?? ""
    }

    private static func sanitizedCommand(_ arguments: [String]) -> String {
        (["gh"] + arguments.map(sanitizedArgument)).joined(separator: " ")
    }

    private static func sanitizedArgument(_ argument: String) -> String {
        guard argument.hasPrefix("http://") || argument.hasPrefix("https://") else {
            return argument
        }

        guard let components = URLComponents(string: argument) else {
            return "<url>"
        }

        let parts = components.path.split(separator: "/")
        if let pullIndex = parts.firstIndex(of: "pull"), parts.indices.contains(parts.index(after: pullIndex)) {
            return "<pull/\(parts[parts.index(after: pullIndex)])>"
        }
        return "<url>"
    }
}


private enum DisplayMode: String, CaseIterable {
    case expanded
    case compact
    case minimal

    var size: NSSize {
        switch self {
        case .expanded:
            return NSSize(width: defaultWidth, height: defaultHeight)
        case .compact:
            return NSSize(width: defaultWidth, height: defaultHeight)
        case .minimal:
            return NSSize(width: defaultWidth, height: defaultHeight)
        }
    }

    var defaultWidth: CGFloat {
        switch self {
        case .expanded:
            return 430
        case .compact:
            return 350
        case .minimal:
            return 148
        }
    }

    var minimumWidth: CGFloat {
        switch self {
        case .expanded:
            return 360
        case .compact:
            return 280
        case .minimal:
            return defaultWidth
        }
    }

    var defaultHeight: CGFloat {
        switch self {
        case .expanded:
            return 280
        case .compact:
            return 118
        case .minimal:
            return 38
        }
    }

    var minimumHeight: CGFloat {
        switch self {
        case .expanded:
            return 170
        case .compact:
            return 82
        case .minimal:
            return defaultHeight
        }
    }

    var isVerticallyResizable: Bool {
        switch self {
        case .expanded, .compact:
            return true
        case .minimal:
            return false
        }
    }

    var widthDefaultsKey: String? {
        switch self {
        case .expanded:
            return DefaultsKey.expandedWidth
        case .compact:
            return DefaultsKey.compactWidth
        case .minimal:
            return nil
        }
    }

    var heightDefaultsKey: String? {
        switch self {
        case .expanded:
            return DefaultsKey.expandedHeight
        case .compact:
            return DefaultsKey.compactHeight
        case .minimal:
            return nil
        }
    }

    var visibleRowLimit: Int {
        switch self {
        case .expanded:
            return Int.max
        case .compact:
            return Int.max
        case .minimal:
            return 0
        }
    }

    var menuTitle: String {
        switch self {
        case .expanded:
            return "Expanded View"
        case .compact:
            return "Compact View"
        case .minimal:
            return "Minimal View"
        }
    }
}

private enum SortMode: String, CaseIterable {
    case activity
    case severity

    var menuTitle: String {
        switch self {
        case .activity:
            return "Sort by Last Activity"
        case .severity:
            return "Sort by Status Severity"
        }
    }
}

private enum PullRequestOrdering {
    static func sorted(
        _ pullRequests: [PullRequestSummary],
        sortMode: SortMode,
        pinnedIDs: Set<String>
    ) -> [PullRequestSummary] {
        let normallySorted = GitHubPRNormalizer.sorted(pullRequests, by: sortMode)
        guard !pinnedIDs.isEmpty else {
            return normallySorted
        }

        return normallySorted.enumerated().sorted { left, right in
            let leftPinned = pinnedIDs.contains(left.element.stableID)
            let rightPinned = pinnedIDs.contains(right.element.stableID)
            if leftPinned != rightPinned {
                return leftPinned
            }
            return left.offset < right.offset
        }.map(\.element)
    }
}

private enum PinStore {
    static func prunedPins(_ pinnedIDs: Set<String>, keeping openIDs: Set<String>) -> Set<String> {
        pinnedIDs.intersection(openIDs)
    }
}

private enum AppState: String, Codable {
    case loading
    case ready
    case partial
    case empty
    case ghMissing
    case authRequired
    case networkUnavailable
    case rateLimited
    case invalidOutput
    case commandFailed

    var label: String {
        switch self {
        case .loading:
            return "Loading"
        case .ready:
            return "Ready"
        case .partial:
            return "Partial"
        case .empty:
            return "Empty"
        case .ghMissing:
            return "No gh"
        case .authRequired:
            return "Auth"
        case .networkUnavailable:
            return "Network"
        case .rateLimited:
            return "Rate limited"
        case .invalidOutput:
            return "Invalid"
        case .commandFailed:
            return "Error"
        }
    }

    var isError: Bool {
        switch self {
        case .ghMissing, .authRequired, .networkUnavailable, .rateLimited, .invalidOutput, .commandFailed:
            return true
        case .loading, .ready, .partial, .empty:
            return false
        }
    }
}

private enum ApprovalStatus: String, Codable, Equatable {
    case approved
    case changesRequested
    case reviewRequired
    case reviewRequested
    case notRequired
    case unknown

    var label: String {
        switch self {
        case .approved:
            return "Approved"
        case .changesRequested:
            return "Changes"
        case .reviewRequired:
            return "Review"
        case .reviewRequested:
            return "Requested"
        case .notRequired:
            return "No review"
        case .unknown:
            return "Unknown"
        }
    }

    var severity: Int {
        switch self {
        case .changesRequested:
            return 100
        case .reviewRequired:
            return 70
        case .reviewRequested:
            return 65
        case .unknown:
            return 35
        case .notRequired:
            return 10
        case .approved:
            return 0
        }
    }
}

private enum CheckState: String, Codable, Equatable {
    case passing
    case failing
    case pending
    case missing
    case unknown

    var label: String {
        switch self {
        case .passing:
            return "Passing"
        case .failing:
            return "Failing"
        case .pending:
            return "Pending"
        case .missing:
            return "No checks"
        case .unknown:
            return "Unknown"
        }
    }

    var severity: Int {
        switch self {
        case .failing:
            return 90
        case .pending:
            return 75
        case .unknown:
            return 40
        case .missing:
            return 20
        case .passing:
            return 0
        }
    }
}

private struct CheckSummary: Codable, Equatable {
    let state: CheckState
    let passing: Int
    let pending: Int
    let failing: Int
}

private struct WorkflowCheck: Codable, Equatable {
    let name: String
    let workflow: String?
    let bucket: String
    let url: URL?
}

private struct PullRequestSummary: Codable, Equatable {
    let stableID: String
    let repository: String
    let number: Int
    let title: String
    let url: URL
    let authorLogin: String?
    let isDraft: Bool
    let updatedAt: Date
    let approval: ApprovalStatus
    let checks: CheckSummary
    let workflowChecks: [WorkflowCheck]
    let notableChecks: [WorkflowCheck]

    private enum CodingKeys: String, CodingKey {
        case stableID
        case repository
        case number
        case title
        case url
        case authorLogin
        case isDraft
        case updatedAt
        case approval
        case checks
        case workflowChecks
        case notableChecks
    }

    init(
        stableID: String,
        repository: String,
        number: Int,
        title: String,
        url: URL,
        authorLogin: String?,
        isDraft: Bool,
        updatedAt: Date,
        approval: ApprovalStatus,
        checks: CheckSummary,
        workflowChecks: [WorkflowCheck],
        notableChecks: [WorkflowCheck]
    ) {
        self.stableID = stableID
        self.repository = repository
        self.number = number
        self.title = title
        self.url = url
        self.authorLogin = authorLogin
        self.isDraft = isDraft
        self.updatedAt = updatedAt
        self.approval = approval
        self.checks = checks
        self.workflowChecks = workflowChecks
        self.notableChecks = notableChecks
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        stableID = try container.decode(String.self, forKey: .stableID)
        repository = try container.decode(String.self, forKey: .repository)
        number = try container.decode(Int.self, forKey: .number)
        title = try container.decode(String.self, forKey: .title)
        url = try container.decode(URL.self, forKey: .url)
        authorLogin = try container.decodeIfPresent(String.self, forKey: .authorLogin)
        isDraft = try container.decode(Bool.self, forKey: .isDraft)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        approval = try container.decode(ApprovalStatus.self, forKey: .approval)
        checks = try container.decode(CheckSummary.self, forKey: .checks)
        notableChecks = try container.decodeIfPresent([WorkflowCheck].self, forKey: .notableChecks) ?? []
        workflowChecks = try container.decodeIfPresent([WorkflowCheck].self, forKey: .workflowChecks) ?? []
    }
}

private struct PullRequestSnapshot: Codable, Equatable {
    var state: AppState
    var account: String?
    var host: String?
    var updatedAt: Date?
    var pullRequests: [PullRequestSummary]
    var diagnostic: String?
    var isStale: Bool

    init(
        state: AppState,
        account: String? = nil,
        host: String? = nil,
        updatedAt: Date? = nil,
        pullRequests: [PullRequestSummary] = [],
        diagnostic: String? = nil,
        isStale: Bool = false
    ) {
        self.state = state
        self.account = account
        self.host = host
        self.updatedAt = updatedAt
        self.pullRequests = pullRequests
        self.diagnostic = diagnostic
        self.isStale = isStale
    }

    private enum CodingKeys: String, CodingKey {
        case state
        case account
        case host
        case updatedAt
        case pullRequests
        case diagnostic
        case isStale
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        state = try container.decode(AppState.self, forKey: .state)
        account = try container.decodeIfPresent(String.self, forKey: .account)
        host = try container.decodeIfPresent(String.self, forKey: .host)
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
        pullRequests = try container.decodeIfPresent([PullRequestSummary].self, forKey: .pullRequests) ?? []
        diagnostic = try container.decodeIfPresent(String.self, forKey: .diagnostic)
        isStale = try container.decodeIfPresent(Bool.self, forKey: .isStale) ?? false
    }
}

private struct GitHubRepository: Decodable {
    let name: String?
    let nameWithOwner: String?
}

private struct GitHubUser: Decodable {
    let login: String?
}

private struct GitHubPRSearchRow: Decodable {
    let number: Int?
    let title: String?
    let url: URL?
    let repository: GitHubRepository?
    let author: GitHubUser?
    let isDraft: Bool?
    let updatedAt: Date?
    let createdAt: Date?

    private enum CodingKeys: String, CodingKey {
        case number
        case title
        case url
        case repository
        case author
        case isDraft
        case updatedAt
        case createdAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        number = try container.decodeIfPresent(Int.self, forKey: .number)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        url = container.decodeLossyURL(forKey: .url)
        repository = try container.decodeIfPresent(GitHubRepository.self, forKey: .repository)
        author = try container.decodeIfPresent(GitHubUser.self, forKey: .author)
        isDraft = try container.decodeIfPresent(Bool.self, forKey: .isDraft)
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
    }
}

private struct GitHubReview: Decodable {
    let author: GitHubUser?
    let state: String?
    let submittedAt: Date?
}

private struct GitHubReviewRequest: Decodable {
    let login: String?
}

private struct GitHubPRDetail: Decodable {
    let reviewDecision: String?
    let latestReviews: [GitHubReview]?
    let reviewRequests: [GitHubReviewRequest]?
    let mergeStateStatus: String?
    let mergeable: String?
    let statusCheckRollup: [GitHubStatusCheckRollupRow]?
    let updatedAt: Date?
    let url: URL?

    private enum CodingKeys: String, CodingKey {
        case reviewDecision
        case latestReviews
        case reviewRequests
        case mergeStateStatus
        case mergeable
        case statusCheckRollup
        case updatedAt
        case url
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        reviewDecision = try container.decodeIfPresent(String.self, forKey: .reviewDecision)
        latestReviews = try container.decodeIfPresent([GitHubReview].self, forKey: .latestReviews)
        reviewRequests = try container.decodeIfPresent([GitHubReviewRequest].self, forKey: .reviewRequests)
        mergeStateStatus = try container.decodeIfPresent(String.self, forKey: .mergeStateStatus)
        mergeable = try container.decodeIfPresent(String.self, forKey: .mergeable)
        statusCheckRollup = try container.decodeIfPresent([GitHubStatusCheckRollupRow].self, forKey: .statusCheckRollup)
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
        url = container.decodeLossyURL(forKey: .url)
    }
}

private struct GitHubStatusCheckRollupRow: Decodable {
    let typeName: String?
    let completedAt: Date?
    let conclusion: String?
    let context: String?
    let detailsUrl: URL?
    let name: String?
    let startedAt: Date?
    let state: String?
    let status: String?
    let targetUrl: URL?
    let workflowName: String?

    private enum CodingKeys: String, CodingKey {
        case typeName = "__typename"
        case completedAt
        case conclusion
        case context
        case detailsUrl
        case name
        case startedAt
        case state
        case status
        case targetUrl
        case workflowName
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        typeName = try container.decodeIfPresent(String.self, forKey: .typeName)
        completedAt = try container.decodeIfPresent(Date.self, forKey: .completedAt)
        conclusion = try container.decodeIfPresent(String.self, forKey: .conclusion)
        context = try container.decodeIfPresent(String.self, forKey: .context)
        detailsUrl = container.decodeLossyURL(forKey: .detailsUrl)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        startedAt = try container.decodeIfPresent(Date.self, forKey: .startedAt)
        state = try container.decodeIfPresent(String.self, forKey: .state)
        status = try container.decodeIfPresent(String.self, forKey: .status)
        targetUrl = container.decodeLossyURL(forKey: .targetUrl)
        workflowName = try container.decodeIfPresent(String.self, forKey: .workflowName)
    }
}

private struct GitHubCheckRow: Decodable {
    let bucket: String?
    let completedAt: Date?
    let description: String?
    let event: String?
    let link: URL?
    let name: String?
    let startedAt: Date?
    let state: String?
    let workflow: String?

    private enum CodingKeys: String, CodingKey {
        case bucket
        case completedAt
        case description
        case event
        case link
        case name
        case startedAt
        case state
        case workflow
    }

    init(
        bucket: String?,
        completedAt: Date?,
        description: String?,
        event: String?,
        link: URL?,
        name: String?,
        startedAt: Date?,
        state: String?,
        workflow: String?
    ) {
        self.bucket = bucket
        self.completedAt = completedAt
        self.description = description
        self.event = event
        self.link = link
        self.name = name
        self.startedAt = startedAt
        self.state = state
        self.workflow = workflow
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        bucket = try container.decodeIfPresent(String.self, forKey: .bucket)
        completedAt = try container.decodeIfPresent(Date.self, forKey: .completedAt)
        description = try container.decodeIfPresent(String.self, forKey: .description)
        event = try container.decodeIfPresent(String.self, forKey: .event)
        link = container.decodeLossyURL(forKey: .link)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        startedAt = try container.decodeIfPresent(Date.self, forKey: .startedAt)
        state = try container.decodeIfPresent(String.self, forKey: .state)
        workflow = try container.decodeIfPresent(String.self, forKey: .workflow)
    }
}

private extension KeyedDecodingContainer {
    func decodeLossyURL(forKey key: Key) -> URL? {
        if let url = try? decodeIfPresent(URL.self, forKey: key) {
            return url
        }
        guard let rawValue = try? decodeIfPresent(String.self, forKey: key) else {
            return nil
        }
        let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else {
            return nil
        }
        return URL(string: value)
    }
}

private enum GitHubWidgetJSON {
    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)

            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = fractional.date(from: value) {
                return date
            }

            let standard = ISO8601DateFormatter()
            standard.formatOptions = [.withInternetDateTime]
            if let date = standard.date(from: value) {
                return date
            }

            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid ISO8601 date: \(value)"
            )
        }
        return decoder
    }
}

private enum FixtureLoader {
    static func data(named filename: String) throws -> Data {
        for url in candidateURLs(named: filename) {
            if FileManager.default.fileExists(atPath: url.path) {
                return try Data(contentsOf: url)
            }
        }
        throw CocoaError(.fileNoSuchFile)
    }

    static func normalizedSnapshot() throws -> PullRequestSnapshot {
        try GitHubWidgetJSON.decoder().decode(
            PullRequestSnapshot.self,
            from: data(named: "normalized-prs.sample.json")
        )
    }

    private static func candidateURLs(named filename: String) -> [URL] {
        var urls: [URL] = []
        if let resourceURL = Bundle.main.resourceURL {
            urls.append(resourceURL.appendingPathComponent("fixtures").appendingPathComponent(filename))
        }
        urls.append(URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("fixtures")
            .appendingPathComponent(filename))
        urls.append(URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures")
            .appendingPathComponent(filename))
        return urls
    }
}

private enum GitHubPRNormalizer {
    static func normalize(
        searchRows: [GitHubPRSearchRow],
        detailsByURL: [String: GitHubPRDetail],
        failedHydrationURLs: Set<String>
    ) -> [PullRequestSummary] {
        searchRows.compactMap { row in
            guard let number = row.number, let url = row.url else {
                return nil
            }

            let urlKey = url.absoluteString
            let repository = row.repository?.nameWithOwner ?? row.repository?.name ?? "unknown/repository"
            let detail = detailsByURL[urlKey]
            let checks = checkRows(from: detail?.statusCheckRollup)
            let checksFailed = failedHydrationURLs.contains(urlKey) && checks == nil
            let updatedAt = detail?.updatedAt ?? row.updatedAt ?? row.createdAt ?? Date.distantPast

            return PullRequestSummary(
                stableID: "\(repository)#\(number)",
                repository: repository,
                number: number,
                title: row.title?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? "Untitled pull request",
                url: url,
                authorLogin: row.author?.login,
                isDraft: row.isDraft ?? false,
                updatedAt: updatedAt,
                approval: approvalStatus(from: detail, hydrationFailed: failedHydrationURLs.contains(urlKey) && detail == nil),
                checks: checkSummary(from: checks, hydrationFailed: checksFailed),
                workflowChecks: workflowChecks(from: checks),
                notableChecks: notableChecks(from: checks)
            )
        }
    }

    static func approvalStatus(from detail: GitHubPRDetail?, hydrationFailed: Bool = false) -> ApprovalStatus {
        guard !hydrationFailed, let detail else {
            return .unknown
        }

        // GitHub's aggregate reviewDecision is canonical when present. A PR can
        // be approved while stale reviewRequests remain in the payload.
        switch detail.reviewDecision?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "APPROVED":
            return .approved
        case "CHANGES_REQUESTED":
            return .changesRequested
        case "REVIEW_REQUIRED":
            return .reviewRequired
        case nil, "":
            break
        default:
            return .unknown
        }

        if detail.latestReviews?.contains(where: { ($0.state ?? "").uppercased() == "CHANGES_REQUESTED" }) == true {
            return .changesRequested
        }

        if detail.latestReviews?.contains(where: { ($0.state ?? "").uppercased() == "APPROVED" }) == true {
            return .approved
        }

        if detail.reviewRequests?.isEmpty == false {
            return .reviewRequested
        }

        return .notRequired
    }

    static func checkSummary(from checks: [GitHubCheckRow]?, hydrationFailed: Bool = false) -> CheckSummary {
        guard !hydrationFailed else {
            return CheckSummary(state: .unknown, passing: 0, pending: 0, failing: 0)
        }
        guard let checks, !checks.isEmpty else {
            return CheckSummary(state: .missing, passing: 0, pending: 0, failing: 0)
        }

        var passing = 0
        var pending = 0
        var failing = 0
        var unknown = 0

        for check in checks {
            switch normalizedBucket(check.bucket) {
            case .passing:
                passing += 1
            case .pending:
                pending += 1
            case .failing:
                failing += 1
            case .missing:
                unknown += 1
            case .unknown:
                unknown += 1
            }
        }

        if failing > 0 {
            return CheckSummary(state: .failing, passing: passing, pending: pending, failing: failing)
        }
        if pending > 0 {
            return CheckSummary(state: .pending, passing: passing, pending: pending, failing: failing)
        }
        if passing > 0 && unknown == 0 {
            return CheckSummary(state: .passing, passing: passing, pending: pending, failing: failing)
        }
        return CheckSummary(state: .unknown, passing: passing, pending: pending, failing: failing)
    }

    static func notableChecks(from checks: [GitHubCheckRow]?) -> [WorkflowCheck] {
        guard let checks else {
            return []
        }

        return checks
            .filter { check in
                let state = normalizedBucket(check.bucket)
                return state == .failing || state == .pending
            }
            .sorted { left, right in
                normalizedBucket(left.bucket).severity > normalizedBucket(right.bucket).severity
            }
            .prefix(3)
            .map { check in
                WorkflowCheck(
                    name: check.name?.nilIfEmpty ?? "Unnamed check",
                    workflow: check.workflow?.nilIfEmpty,
                    bucket: check.bucket?.nilIfEmpty ?? "unknown",
                    url: check.link
                )
            }
    }

    static func workflowChecks(from checks: [GitHubCheckRow]?) -> [WorkflowCheck] {
        guard let checks else {
            return []
        }

        return checks.map { check in
            WorkflowCheck(
                name: check.name?.nilIfEmpty ?? "Unnamed check",
                workflow: check.workflow?.nilIfEmpty,
                bucket: check.bucket?.nilIfEmpty ?? "unknown",
                url: check.link
            )
        }
    }

    static func checkRows(from rollup: [GitHubStatusCheckRollupRow]?) -> [GitHubCheckRow]? {
        guard let rollup, !rollup.isEmpty else {
            return nil
        }

        return rollup.map { row in
            GitHubCheckRow(
                bucket: bucket(from: row),
                completedAt: row.completedAt,
                description: nil,
                event: nil,
                link: row.detailsUrl ?? row.targetUrl,
                name: row.name?.nilIfEmpty ?? row.context?.nilIfEmpty,
                startedAt: row.startedAt,
                state: row.state?.nilIfEmpty ?? row.status?.nilIfEmpty ?? row.conclusion?.nilIfEmpty,
                workflow: row.workflowName?.nilIfEmpty
            )
        }
    }

    static func sorted(_ pullRequests: [PullRequestSummary], by sortMode: SortMode) -> [PullRequestSummary] {
        switch sortMode {
        case .activity:
            return pullRequests.sorted {
                if $0.updatedAt == $1.updatedAt {
                    return $0.stableID < $1.stableID
                }
                return $0.updatedAt > $1.updatedAt
            }
        case .severity:
            return pullRequests.sorted {
                let leftSeverity = severityScore(for: $0)
                let rightSeverity = severityScore(for: $1)
                if leftSeverity == rightSeverity {
                    return $0.updatedAt > $1.updatedAt
                }
                return leftSeverity > rightSeverity
            }
        }
    }

    static func severityScore(for pullRequest: PullRequestSummary) -> Int {
        max(pullRequest.approval.severity, pullRequest.checks.state.severity)
    }

    static func aggregate(_ pullRequests: [PullRequestSummary]) -> AggregateCounts {
        AggregateCounts(
            total: pullRequests.count,
            failing: pullRequests.filter { $0.checks.state == .failing }.count,
            pending: pullRequests.filter { $0.checks.state == .pending }.count,
            needsReview: pullRequests.filter {
                $0.approval == .reviewRequired || $0.approval == .reviewRequested || $0.approval == .changesRequested
            }.count,
            ready: pullRequests.filter {
                ($0.approval == .approved || $0.approval == .notRequired) && $0.checks.state == .passing
            }.count
        )
    }

    private static func normalizedBucket(_ bucket: String?) -> CheckState {
        switch bucket?.lowercased() {
        case "fail", "cancel":
            return .failing
        case "pending":
            return .pending
        case "pass", "skipping":
            return .passing
        case nil:
            return .unknown
        default:
            return .unknown
        }
    }

    private static func bucket(from row: GitHubStatusCheckRollupRow) -> String {
        let conclusion = row.conclusion?.uppercased()
        let state = row.state?.uppercased()
        let status = row.status?.uppercased()

        switch conclusion {
        case "SUCCESS":
            return "pass"
        case "SKIPPED", "NEUTRAL":
            return "skipping"
        case "FAILURE", "ACTION_REQUIRED", "STARTUP_FAILURE", "STALE", "TIMED_OUT":
            return "fail"
        case "CANCELLED":
            return "cancel"
        default:
            break
        }

        switch state {
        case "SUCCESS":
            return "pass"
        case "FAILURE", "ERROR":
            return "fail"
        case "PENDING", "EXPECTED":
            return "pending"
        default:
            break
        }

        switch status {
        case "COMPLETED":
            return "pass"
        case "IN_PROGRESS", "QUEUED", "REQUESTED", "WAITING", "PENDING":
            return "pending"
        default:
            return "unknown"
        }
    }
}

private struct AggregateCounts {
    let total: Int
    let failing: Int
    let pending: Int
    let needsReview: Int
    let ready: Int
}

private struct CommandResult {
    let exitCode: Int32
    let stdout: String
    let stderr: String
    let timedOut: Bool
}

private final class ProcessOutputBuffer {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        guard !chunk.isEmpty else {
            return
        }
        lock.lock()
        data.append(chunk)
        lock.unlock()
    }

    func string() -> String {
        lock.lock()
        let snapshot = data
        lock.unlock()
        return String(data: snapshot, encoding: .utf8) ?? ""
    }
}

private struct GitHubCLIResolution {
    let executableURL: URL?
    let checkedPaths: [String]
}

private enum GitHubCLIResolver {
    static let defaultLocations = [
        "/opt/homebrew/bin/gh",
        "/usr/local/bin/gh",
    ]

    static func resolve(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        standardLocations: [String] = defaultLocations,
        fileManager: FileManager = .default
    ) -> GitHubCLIResolution {
        let candidates = candidatePaths(
            pathValue: environment["PATH"],
            standardLocations: standardLocations
        )

        for path in candidates where isExecutableFile(at: path, fileManager: fileManager) {
            return GitHubCLIResolution(
                executableURL: URL(fileURLWithPath: path),
                checkedPaths: candidates
            )
        }

        return GitHubCLIResolution(executableURL: nil, checkedPaths: candidates)
    }

    static func candidatePaths(pathValue: String?, standardLocations: [String] = defaultLocations) -> [String] {
        var seen = Set<String>()
        var candidates: [String] = []

        func append(_ path: String) {
            let expanded = (path as NSString).expandingTildeInPath
            guard !expanded.isEmpty, !seen.contains(expanded) else {
                return
            }
            seen.insert(expanded)
            candidates.append(expanded)
        }

        for location in standardLocations {
            append(location)
        }

        for directory in (pathValue ?? "").split(separator: ":", omittingEmptySubsequences: true) {
            let ghPath = URL(fileURLWithPath: String(directory))
                .appendingPathComponent("gh")
                .standardizedFileURL
                .path
            append(ghPath)
        }

        return candidates
    }

    private static func isExecutableFile(at path: String, fileManager: FileManager) -> Bool {
        var isDirectory = ObjCBool(false)
        guard fileManager.fileExists(atPath: path, isDirectory: &isDirectory),
              !isDirectory.boolValue else {
            return false
        }
        return fileManager.isExecutableFile(atPath: path)
    }
}

private final class GitHubPRPoller {
    var onSnapshot: ((PullRequestSnapshot) -> Void)?

    private let queue = DispatchQueue(label: "local.github-widget.poller")
    private var timer: DispatchSourceTimer?
    private var isRefreshing = false
    private var lastSuccessfulSnapshot: PullRequestSnapshot?

    private let pollInterval: TimeInterval
    private let commandTimeout: TimeInterval
    private let searchLimit: Int

    init(defaults: UserDefaults = .standard) {
        let configuredPollInterval = defaults.double(forKey: DefaultsKey.pollIntervalSeconds)
        let configuredTimeout = defaults.double(forKey: DefaultsKey.commandTimeoutSeconds)
        let configuredLimit = defaults.integer(forKey: DefaultsKey.searchLimit)
        pollInterval = configuredPollInterval > 0 ? configuredPollInterval : 60
        commandTimeout = configuredTimeout > 0 ? configuredTimeout : 10
        searchLimit = configuredLimit > 0 ? configuredLimit : 30
    }

    func start() {
        if ProcessInfo.processInfo.environment["GITHUB_WIDGET_FIXTURE"] == "1" {
            publish(loadFixtureSnapshot())
            return
        }

        refresh()

        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + pollInterval, repeating: pollInterval)
        timer.setEventHandler { [weak self] in
            self?.refreshOnQueue()
        }
        self.timer = timer
        timer.resume()
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }

    func refresh() {
        queue.async { [weak self] in
            self?.refreshOnQueue()
        }
    }

    private func refreshOnQueue() {
        guard !isRefreshing else {
            return
        }
        isRefreshing = true
        defer { isRefreshing = false }

        let snapshot = fetchLiveSnapshot()
        if snapshot.state == .ready || snapshot.state == .partial || snapshot.state == .empty {
            lastSuccessfulSnapshot = snapshot
        }
        publish(snapshot)
    }

    private func fetchLiveSnapshot() -> PullRequestSnapshot {
        let search = runGH(arguments: [
            "search", "prs",
            "--author", "@me",
            "--state", "open",
            "--archived=false",
            "--sort", "updated",
            "--order", "desc",
            "--limit", "\(searchLimit)",
            "--json", "number,title,url,repository,author,isDraft,updatedAt,createdAt,labels"
        ])

        guard search.exitCode == 0, !search.timedOut else {
            return failureSnapshot(from: search)
        }

        let rows: [GitHubPRSearchRow]
        do {
            rows = try GitHubWidgetJSON.decoder().decode([GitHubPRSearchRow].self, from: Data(search.stdout.utf8))
        } catch {
            GitHubWidgetLogger.decodeFailure("Decode gh search prs response", error: error, stdout: search.stdout)
            return failureSnapshot(state: .invalidOutput, diagnostic: "Could not decode gh search output.")
        }

        if rows.isEmpty {
            return PullRequestSnapshot(state: .empty, updatedAt: Date(), pullRequests: [])
        }

        var detailsByURL: [String: GitHubPRDetail] = [:]
        var failedHydrationURLs = Set<String>()

        for row in rows {
            guard let url = row.url?.absoluteString else {
                continue
            }

            let detail = runGH(arguments: [
                "pr", "view", url,
                "--json", "reviewDecision,latestReviews,reviewRequests,statusCheckRollup,mergeStateStatus,mergeable,updatedAt,url"
            ])
            if detail.exitCode == 0, !detail.timedOut {
                do {
                    let parsed = try GitHubWidgetJSON.decoder().decode(GitHubPRDetail.self, from: Data(detail.stdout.utf8))
                    detailsByURL[url] = parsed
                } catch {
                    GitHubWidgetLogger.decodeFailure("Decode gh pr view response", error: error, stdout: detail.stdout)
                    failedHydrationURLs.insert(url)
                }
            } else {
                failedHydrationURLs.insert(url)
            }
        }

        let pullRequests = GitHubPRNormalizer.normalize(
            searchRows: rows,
            detailsByURL: detailsByURL,
            failedHydrationURLs: failedHydrationURLs
        )

        guard !pullRequests.isEmpty else {
            return failureSnapshot(state: .invalidOutput, diagnostic: "gh search returned no usable pull request rows.")
        }

        let first = pullRequests.first
        return PullRequestSnapshot(
            state: failedHydrationURLs.isEmpty ? .ready : .partial,
            account: first?.authorLogin,
            host: first?.url.host,
            updatedAt: Date(),
            pullRequests: pullRequests,
            diagnostic: failedHydrationURLs.isEmpty ? nil : "Some PR details or checks could not be refreshed.",
            isStale: false
        )
    }

    private func runGH(arguments: [String]) -> CommandResult {
        let resolution = GitHubCLIResolver.resolve()
        guard let executableURL = resolution.executableURL else {
            let checked = resolution.checkedPaths.isEmpty
                ? "no PATH directories"
                : resolution.checkedPaths.joined(separator: ", ")
            let result = CommandResult(
                exitCode: 127,
                stdout: "",
                stderr: "GitHub CLI not found. Checked executable paths: \(checked)",
                timedOut: false
            )
            GitHubWidgetLogger.commandFailure(arguments: arguments, result: result)
            return result
        }

        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        let stdoutBuffer = ProcessOutputBuffer()
        let stderrBuffer = ProcessOutputBuffer()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
            stdoutBuffer.append(handle.availableData)
        }
        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            stderrBuffer.append(handle.availableData)
        }

        do {
            try process.run()
        } catch {
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            let result = CommandResult(
                exitCode: 127,
                stdout: "",
                stderr: "Could not run gh: \(error.localizedDescription)",
                timedOut: false
            )
            GitHubWidgetLogger.commandFailure(arguments: arguments, result: result)
            return result
        }

        let deadline = Date().addingTimeInterval(commandTimeout)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }

        var timedOut = false
        if process.isRunning {
            timedOut = true
            process.terminate()
            let terminateDeadline = Date().addingTimeInterval(1)
            while process.isRunning && Date() < terminateDeadline {
                Thread.sleep(forTimeInterval: 0.05)
            }
            if process.isRunning {
                kill(process.processIdentifier, SIGKILL)
            }
        }
        process.waitUntilExit()

        stdoutPipe.fileHandleForReading.readabilityHandler = nil
        stderrPipe.fileHandleForReading.readabilityHandler = nil
        stdoutBuffer.append(stdoutPipe.fileHandleForReading.availableData)
        stderrBuffer.append(stderrPipe.fileHandleForReading.availableData)

        let result = CommandResult(
            exitCode: timedOut ? 124 : process.terminationStatus,
            stdout: stdoutBuffer.string(),
            stderr: stderrBuffer.string(),
            timedOut: timedOut
        )
        if result.exitCode != 0 || result.timedOut {
            GitHubWidgetLogger.commandFailure(arguments: arguments, result: result)
        }
        return result
    }

    private func failureSnapshot(from result: CommandResult) -> PullRequestSnapshot {
        let state = classifyError(stdout: result.stdout, stderr: result.stderr, timedOut: result.timedOut)
        let diagnostic = summarizeError(stdout: result.stdout, stderr: result.stderr, timedOut: result.timedOut)
        return failureSnapshot(state: state, diagnostic: diagnostic)
    }

    private func failureSnapshot(state: AppState, diagnostic: String) -> PullRequestSnapshot {
        GitHubWidgetLogger.error("Snapshot failure: state=\(state.rawValue) diagnostic=\"\(diagnostic)\"")
        if var previous = lastSuccessfulSnapshot {
            previous.state = state
            previous.diagnostic = diagnostic
            previous.isStale = isStale(updatedAt: previous.updatedAt)
            return previous
        }
        return PullRequestSnapshot(state: state, updatedAt: Date(), diagnostic: diagnostic, isStale: false)
    }

    private func loadFixtureSnapshot() -> PullRequestSnapshot {
        do {
            var snapshot = try FixtureLoader.normalizedSnapshot()
            snapshot.isStale = isStale(updatedAt: snapshot.updatedAt)
            return snapshot
        } catch {
            GitHubWidgetLogger.error("Fixture load failed: \(error.localizedDescription)")
            return PullRequestSnapshot(
                state: .invalidOutput,
                updatedAt: Date(),
                diagnostic: "Could not load normalized fixture: \(error.localizedDescription)"
            )
        }
    }

    private func publish(_ snapshot: PullRequestSnapshot) {
        DispatchQueue.main.async { [onSnapshot] in
            onSnapshot?(snapshot)
        }
    }

    private func isStale(updatedAt: Date?) -> Bool {
        guard let updatedAt else {
            return false
        }
        return Date().timeIntervalSince(updatedAt) > 300
    }

    private func classifyError(stdout: String, stderr: String, timedOut: Bool) -> AppState {
        let message = "\(stdout)\n\(stderr)".lowercased()

        if timedOut || message.contains("timed out") || message.contains("timeout") {
            return .networkUnavailable
        }
        if message.contains("not logged into") || message.contains("http 401") || message.contains("bad credentials") {
            return .authRequired
        }
        if message.contains("rate limit") {
            return .rateLimited
        }
        if message.contains("could not resolve host") || message.contains("network") {
            return .networkUnavailable
        }
        if message.contains("github cli not found") ||
            message.contains("no such file") ||
            message.contains("could not run gh") ||
            message.contains("env: gh") {
            return .ghMissing
        }
        return .commandFailed
    }

    private func summarizeError(stdout: String, stderr: String, timedOut: Bool) -> String {
        if timedOut {
            return "GitHub CLI command timed out."
        }
        let lines = "\(stderr)\n\(stdout)"
            .split(separator: "\n")
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        return lines.first ?? "GitHub CLI command failed."
    }
}

private final class WidgetPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private enum AnchorCorner: String {
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight
}

private enum WindowPositioning {
    static let defaultMargin: CGFloat = 18

    static func restoredOrigin(
        size: NSSize,
        screenFrame: NSRect,
        corner: AnchorCorner?,
        offsetX rawOffsetX: CGFloat?,
        offsetY rawOffsetY: CGFloat?
    ) -> NSPoint {
        guard let corner else {
            return clampedOrigin(
                NSPoint(
                    x: screenFrame.maxX - size.width - defaultMargin,
                    y: screenFrame.maxY - size.height - defaultMargin
                ),
                size: size,
                screenFrame: screenFrame
            )
        }

        let offsetX = max(0, rawOffsetX ?? 0)
        let offsetY = max(0, rawOffsetY ?? 0)
        let origin: NSPoint

        switch corner {
        case .topLeft:
            origin = NSPoint(x: screenFrame.minX + offsetX, y: screenFrame.maxY - offsetY - size.height)
        case .topRight:
            origin = NSPoint(x: screenFrame.maxX - offsetX - size.width, y: screenFrame.maxY - offsetY - size.height)
        case .bottomLeft:
            origin = NSPoint(x: screenFrame.minX + offsetX, y: screenFrame.minY + offsetY)
        case .bottomRight:
            origin = NSPoint(x: screenFrame.maxX - offsetX - size.width, y: screenFrame.minY + offsetY)
        }

        return clampedOrigin(origin, size: size, screenFrame: screenFrame)
    }

    static func nearestCorner(for frame: NSRect, screenFrame: NSRect) -> AnchorCorner {
        let distances: [(AnchorCorner, CGFloat)] = [
            (.topLeft, hypot(frame.minX - screenFrame.minX, screenFrame.maxY - frame.maxY)),
            (.topRight, hypot(screenFrame.maxX - frame.maxX, screenFrame.maxY - frame.maxY)),
            (.bottomLeft, hypot(frame.minX - screenFrame.minX, frame.minY - screenFrame.minY)),
            (.bottomRight, hypot(screenFrame.maxX - frame.maxX, frame.minY - screenFrame.minY)),
        ]
        return distances.min(by: { $0.1 < $1.1 })?.0 ?? .topRight
    }

    static func offsets(for frame: NSRect, screenFrame: NSRect, corner: AnchorCorner) -> (x: CGFloat, y: CGFloat) {
        switch corner {
        case .topLeft:
            return (max(0, frame.minX - screenFrame.minX), max(0, screenFrame.maxY - frame.maxY))
        case .topRight:
            return (max(0, screenFrame.maxX - frame.maxX), max(0, screenFrame.maxY - frame.maxY))
        case .bottomLeft:
            return (max(0, frame.minX - screenFrame.minX), max(0, frame.minY - screenFrame.minY))
        case .bottomRight:
            return (max(0, screenFrame.maxX - frame.maxX), max(0, frame.minY - screenFrame.minY))
        }
    }

    static func clampedOrigin(_ origin: NSPoint, size: NSSize, screenFrame: NSRect) -> NSPoint {
        NSPoint(
            x: clamp(origin.x, min: screenFrame.minX, max: screenFrame.maxX - size.width),
            y: clamp(origin.y, min: screenFrame.minY, max: screenFrame.maxY - size.height)
        )
    }

    static func intersectionArea(_ lhs: NSRect, _ rhs: NSRect) -> CGFloat {
        let intersection = lhs.intersection(rhs)
        guard !intersection.isNull, intersection.width > 0, intersection.height > 0 else {
            return 0
        }
        return intersection.width * intersection.height
    }

    static func distanceSquared(from point: NSPoint, to rect: NSRect) -> CGFloat {
        let dx: CGFloat
        if point.x < rect.minX {
            dx = rect.minX - point.x
        } else if point.x > rect.maxX {
            dx = point.x - rect.maxX
        } else {
            dx = 0
        }

        let dy: CGFloat
        if point.y < rect.minY {
            dy = rect.minY - point.y
        } else if point.y > rect.maxY {
            dy = point.y - rect.maxY
        } else {
            dy = 0
        }

        return dx * dx + dy * dy
    }

    private static func clamp(_ value: CGFloat, min minimum: CGFloat, max maximum: CGFloat) -> CGFloat {
        guard maximum >= minimum else {
            return minimum
        }
        return Swift.min(Swift.max(value, minimum), maximum)
    }
}

private final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let defaults = UserDefaults.standard
    private let widgetView = GitHubPRView()
    private let poller = GitHubPRPoller()

    private var panel: NSWindow?
    private var standardWindow = UserDefaults.standard.bool(forKey: DefaultsKey.standardWindow)
    private var currentSnapshot = PullRequestSnapshot(state: .loading, updatedAt: Date())
    private var displayMode: DisplayMode
    private var sortMode: SortMode
    private var backgroundOpacity: CGFloat
    private var pinnedPullRequestIDs: Set<String>

    override init() {
        displayMode = DisplayMode(rawValue: UserDefaults.standard.string(forKey: DefaultsKey.displayMode) ?? "") ?? .expanded
        sortMode = SortMode(rawValue: UserDefaults.standard.string(forKey: DefaultsKey.sortMode) ?? "") ?? .activity

        backgroundOpacity = CGFloat(Self.loadBackgroundOpacity())
        pinnedPullRequestIDs = Set(UserDefaults.standard.stringArray(forKey: DefaultsKey.pinnedPullRequestIDs) ?? [])

        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        GitHubWidgetLogger.info("Application did finish launching.")
        NSApplication.shared.setActivationPolicy(standardWindow ? .regular : .accessory)
        createPanel()

        poller.onSnapshot = { [weak self] snapshot in
            guard let self else {
                return
            }
            self.currentSnapshot = snapshot
            self.prunePinnedPullRequestsIfNeeded(for: snapshot)
            self.renderSnapshot()
        }
        poller.start()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    func applicationWillTerminate(_ notification: Notification) {
        GitHubWidgetLogger.info("Application will terminate.")
        persistModeSize()
        persistPosition()
        poller.stop()
    }

    private func createPanel() {
        let screenFrame = preferredScreenFrame()
        var initialSize = size(for: displayMode, screenFrame: screenFrame)
        widgetView.displayMode = displayMode
        widgetView.standardWindow = standardWindow
        let savedFontScale = defaults.double(forKey: DefaultsKey.fontScale)
        widgetView.fontScale = savedFontScale > 0 ? min(2, max(0.8, savedFontScale)) : 1
        initialSize.width = max(initialSize.width, displayMode.minimumWidth * widgetView.fontScale)
        initialSize.height = max(initialSize.height, displayMode.minimumHeight * widgetView.fontScale)
        widgetView.backgroundOpacity = backgroundOpacity
        widgetView.pinnedPullRequestIDs = pinnedPullRequestIDs
        widgetView.snapshot = sortedSnapshot()
        widgetView.onOpenPullRequest = { [weak self] pullRequest in
            self?.open(pullRequest)
        }
        widgetView.onTogglePullRequestPin = { [weak self] pullRequest in
            self?.togglePin(for: pullRequest)
        }
        widgetView.onDragFrame = { [weak self] frame, mouseLocation in
            self?.setPanelFrame(frame, mouseLocation: mouseLocation)
        }
        widgetView.onResizeFrame = { [weak self] frame, mouseLocation in
            self?.resizePanelFrame(frame, mouseLocation: mouseLocation)
        }
        widgetView.onEndDrag = { [weak self] in
            self?.persistPosition()
        }
        widgetView.onEndResize = { [weak self] in
            self?.persistModeSize()
            self?.persistPosition()
        }
        widgetView.contextMenuProvider = { [weak self] in
            self?.makeContextMenu()
        }

        let panel: NSWindow = standardWindow ? NSWindow(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        ) : WidgetPanel(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isReleasedWhenClosed = false
        panel.title = "GitHub Widget"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        if let floatingPanel = panel as? NSPanel {
            floatingPanel.hidesOnDeactivate = false
            floatingPanel.worksWhenModal = true
        }
        panel.level = standardWindow ? .normal : configuredWindowLevel()
        panel.collectionBehavior = standardWindow ? [.fullScreenPrimary] : [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.delegate = self
        panel.contentMinSize = NSSize(width: displayMode.minimumWidth * widgetView.fontScale, height: displayMode.minimumHeight * widgetView.fontScale)
        widgetView.frame = NSRect(origin: .zero, size: initialSize)
        widgetView.autoresizingMask = [.width, .height]
        panel.contentView = widgetView
        if standardWindow {
            if !panel.setFrameUsingName("GitHubWidgetStandardWindow") { panel.center() }
            panel.setFrameAutosaveName("GitHubWidgetStandardWindow")
        } else {
            panel.setFrame(restoredFrame(for: initialSize, screenFrame: screenFrame), display: true)
        }
        panel.orderFrontRegardless()
        panel.makeKey()
        self.panel = panel
    }

    private func configuredWindowLevel() -> NSWindow.Level {
        switch ProcessInfo.processInfo.environment["GITHUB_WIDGET_WINDOW_LEVEL"] {
        case "floating":
            return .floating
        case "screenSaver":
            return .screenSaver
        default:
            return .statusBar
        }
    }

    private func renderSnapshot() {
        widgetView.displayMode = displayMode
        widgetView.backgroundOpacity = backgroundOpacity
        widgetView.pinnedPullRequestIDs = pinnedPullRequestIDs
        widgetView.snapshot = sortedSnapshot()
    }

    private func sortedSnapshot() -> PullRequestSnapshot {
        var snapshot = currentSnapshot
        snapshot.pullRequests = PullRequestOrdering.sorted(
            snapshot.pullRequests,
            sortMode: sortMode,
            pinnedIDs: pinnedPullRequestIDs
        )
        return snapshot
    }

    private func makeContextMenu() -> NSMenu {
        let menu = NSMenu(title: "GitHub Widget")
        let windowMode = NSMenuItem(title: "Standard Window", action: #selector(toggleWindowMode), keyEquivalent: "")
        windowMode.target = self
        windowMode.state = standardWindow ? .on : .off
        menu.addItem(windowMode)
        let fontSize = NSMenuItem(title: "Font Size", action: nil, keyEquivalent: "")
        let fontMenu = NSMenu(title: "Font Size")
        for percent in [80, 90, 100, 110, 125, 150, 175, 200] {
            let item = NSMenuItem(title: "\(percent)%", action: #selector(setFontSize(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = Double(percent) / 100
            item.state = abs(widgetView.fontScale - CGFloat(percent) / 100) < 0.001 ? .on : .off
            fontMenu.addItem(item)
        }
        fontSize.submenu = fontMenu
        menu.addItem(fontSize)
        menu.addItem(.separator())

        let refresh = NSMenuItem(title: "Refresh", action: #selector(refreshNow), keyEquivalent: "r")
        refresh.target = self
        menu.addItem(refresh)
        menu.addItem(.separator())

        for mode in DisplayMode.allCases {
            let item = NSMenuItem(title: mode.menuTitle, action: #selector(setDisplayModeFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = mode == displayMode ? .on : .off
            menu.addItem(item)
        }

        menu.addItem(.separator())

        for mode in SortMode.allCases {
            let item = NSMenuItem(title: mode.menuTitle, action: #selector(setSortModeFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = mode == sortMode ? .on : .off
            menu.addItem(item)
        }

        let transparency = NSMenuItem(title: "Transparency", action: nil, keyEquivalent: "")
        let transparencyMenu = NSMenu(title: "Transparency")
        for option in Self.opacityOptions() {
            let item = NSMenuItem(title: option.title, action: #selector(setTransparencyFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = option.value
            item.state = abs(Double(backgroundOpacity) - option.value) < 0.01 ? .on : .off
            transparencyMenu.addItem(item)
        }
        transparency.submenu = transparencyMenu
        menu.addItem(transparency)

        menu.addItem(.separator())

        let selectedPullRequest = widgetView.selectedPullRequest()
        let isSelectedPinned = selectedPullRequest.map { pinnedPullRequestIDs.contains($0.stableID) } ?? false
        let pin = NSMenuItem(title: isSelectedPinned ? "Unpin PR" : "Pin PR", action: #selector(toggleSelectedPullRequestPin), keyEquivalent: "p")
        pin.target = self
        pin.state = isSelectedPinned ? .on : .off
        pin.isEnabled = selectedPullRequest != nil
        menu.addItem(pin)

        let open = NSMenuItem(title: "Open PR in Browser", action: #selector(openSelectedPullRequest), keyEquivalent: "o")
        open.target = self
        open.isEnabled = selectedPullRequest != nil
        menu.addItem(open)

        let diagnostics = NSMenuItem(title: "Reveal Diagnostics", action: #selector(revealDiagnostics), keyEquivalent: "")
        diagnostics.target = self
        menu.addItem(diagnostics)

        let revealLog = NSMenuItem(title: "Reveal Log File", action: #selector(revealLogFile), keyEquivalent: "")
        revealLog.target = self
        menu.addItem(revealLog)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit GitHub Widget", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        return menu
    }

    @objc private func refreshNow() {
        currentSnapshot.state = .loading
        renderSnapshot()
        poller.refresh()
    }

    @objc private func setFontSize(_ sender: NSMenuItem) {
        guard let scale = sender.representedObject as? Double else { return }
        defaults.set(scale, forKey: DefaultsKey.fontScale)
        widgetView.fontScale = CGFloat(scale)
        guard let panel else { return }
        panel.contentMinSize = NSSize(width: displayMode.minimumWidth * scale, height: displayMode.minimumHeight * scale)
        let contentSize = panel.contentLayoutRect.size
        panel.setContentSize(NSSize(width: max(contentSize.width, panel.contentMinSize.width), height: max(contentSize.height, panel.contentMinSize.height)))
        if !standardWindow { persistModeSize(); persistPosition() }
    }

    @objc private func toggleWindowMode() {
        persistModeSize()
        if !standardWindow { persistPosition() }
        panel?.delegate = nil
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel?.close()
        standardWindow.toggle()
        defaults.set(standardWindow, forKey: DefaultsKey.standardWindow)
        NSApplication.shared.setActivationPolicy(standardWindow ? .regular : .accessory)
        createPanel()
        if standardWindow { NSApplication.shared.activate(ignoringOtherApps: true) }
    }

    func windowWillClose(_ notification: Notification) {
        if standardWindow { NSApplication.shared.terminate(nil) }
    }

    @objc private func toggleSelectedPullRequestPin() {
        guard let pullRequest = widgetView.selectedPullRequest() else {
            return
        }
        togglePin(for: pullRequest)
    }

    private func togglePin(for pullRequest: PullRequestSummary) {
        if pinnedPullRequestIDs.contains(pullRequest.stableID) {
            pinnedPullRequestIDs.remove(pullRequest.stableID)
        } else {
            pinnedPullRequestIDs.insert(pullRequest.stableID)
        }
        persistPinnedPullRequestIDs()
        renderSnapshot()
        widgetView.selectPullRequest(stableID: pullRequest.stableID)
    }

    private func persistPinnedPullRequestIDs() {
        defaults.set(Array(pinnedPullRequestIDs).sorted(), forKey: DefaultsKey.pinnedPullRequestIDs)
        defaults.synchronize()
    }

    private func prunePinnedPullRequestsIfNeeded(for snapshot: PullRequestSnapshot) {
        guard snapshot.state == .ready || snapshot.state == .partial || snapshot.state == .empty else {
            return
        }
        let openIDs = Set(snapshot.pullRequests.map(\.stableID))
        let pruned = PinStore.prunedPins(pinnedPullRequestIDs, keeping: openIDs)
        guard pruned != pinnedPullRequestIDs else {
            return
        }
        pinnedPullRequestIDs = pruned
        persistPinnedPullRequestIDs()
    }

    @objc private func setDisplayModeFromMenu(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let mode = DisplayMode(rawValue: rawValue),
              let panel else {
            return
        }

        persistModeSize()
        displayMode = mode
        defaults.set(mode.rawValue, forKey: DefaultsKey.displayMode)
        panel.contentMinSize = NSSize(width: mode.minimumWidth * widgetView.fontScale, height: mode.minimumHeight * widgetView.fontScale)

        if standardWindow {
            renderSnapshot()
            return
        }

        let oldFrame = panel.frame
        let corner = nearestCorner(for: oldFrame)
        let screenFrame = screen(for: oldFrame)?.visibleFrame ?? preferredScreenFrame()
        let size = size(for: mode, screenFrame: screenFrame)
        let frame = clamped(frame(for: size, anchoredTo: corner, preserving: oldFrame))
        widgetView.frame = NSRect(origin: .zero, size: size)
        panel.setFrame(frame, display: true, animate: false)
        persistPosition()
        renderSnapshot()
    }

    @objc private func setSortModeFromMenu(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let mode = SortMode(rawValue: rawValue) else {
            return
        }
        sortMode = mode
        defaults.set(mode.rawValue, forKey: DefaultsKey.sortMode)
        renderSnapshot()
    }

    @objc private func setTransparencyFromMenu(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? Double else {
            return
        }
        backgroundOpacity = CGFloat(value)
        defaults.set(value, forKey: DefaultsKey.backgroundOpacity)
        renderSnapshot()
    }

    private static func opacityOptions() -> [(title: String, value: Double)] {
        [
            ("Solid", 1.00),
            ("Subtle", 0.85),
            ("Balanced", 0.70),
            ("Light", 0.55),
            ("Ghost", 0.40),
        ]
    }

    private static func loadBackgroundOpacity() -> Double {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: DefaultsKey.backgroundOpacity) != nil else {
            return 0.86
        }

        return clampDouble(defaults.double(forKey: DefaultsKey.backgroundOpacity), min: 0.25, max: 1.0)
    }

    private static func clampDouble(_ value: Double, min minimum: Double, max maximum: Double) -> Double {
        guard maximum >= minimum else {
            return minimum
        }
        return Swift.min(Swift.max(value, minimum), maximum)
    }

    @objc private func openSelectedPullRequest() {
        guard let pullRequest = widgetView.selectedPullRequest() else {
            return
        }
        open(pullRequest)
    }

    @objc private func revealDiagnostics() {
        NSApplication.shared.activate(ignoringOtherApps: true)

        let snapshot = sortedSnapshot()
        let updated = snapshot.updatedAt.map { RelativeDateTimeFormatter().localizedString(for: $0, relativeTo: Date()) } ?? "never"
        let diagnostic = snapshot.diagnostic ?? "No diagnostics."
        let message = """
        State: \(snapshot.state.label)
        Updated: \(updated)
        PRs: \(snapshot.pullRequests.count)
        Log: \(GitHubWidgetLogger.logURL.path)

        \(diagnostic)
        """

        let alert = NSAlert()
        alert.messageText = "GitHub Widget Diagnostics"
        alert.informativeText = message
        alert.alertStyle = snapshot.state.isError ? .warning : .informational
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    @objc private func revealLogFile() {
        NSWorkspace.shared.activateFileViewerSelecting([GitHubWidgetLogger.logURL])
    }

    @objc private func quit() {
        NSApplication.shared.terminate(nil)
    }

    @objc private func screenParametersChanged() {
        guard !standardWindow else { return }
        guard let panel else {
            return
        }
        let screenFrame = screen(for: panel.frame)?.visibleFrame ?? preferredScreenFrame()
        let frame = clamped(constrainedFrame(panel.frame, for: displayMode, screenFrame: screenFrame))
        widgetView.frame = NSRect(origin: .zero, size: frame.size)
        panel.setFrame(frame, display: true, animate: false)
        persistModeSize()
        persistPosition()
    }

    private func open(_ pullRequest: PullRequestSummary) {
        NSWorkspace.shared.open(pullRequest.url)
    }

    private func setPanelFrame(_ frame: NSRect, mouseLocation: NSPoint) {
        guard let panel else {
            return
        }
        panel.setFrame(clamped(frame, mouseLocation: mouseLocation), display: true, animate: false)
    }

    private func resizePanelFrame(_ requestedFrame: NSRect, mouseLocation: NSPoint) {
        guard let panel else {
            return
        }

        let screenFrame = dragTargetScreen(for: requestedFrame, mouseLocation: mouseLocation)?.visibleFrame
            ?? screen(for: requestedFrame)?.visibleFrame
            ?? preferredScreenFrame()
        let constrained = constrainedFrame(requestedFrame, for: displayMode, screenFrame: screenFrame)
        let frame = clamped(constrained, mouseLocation: mouseLocation)
        panel.setFrame(frame, display: true, animate: false)
        widgetView.frame = NSRect(origin: .zero, size: frame.size)
        widgetView.needsDisplay = true
    }

    private func restoredFrame(for size: NSSize, screenFrame visible: NSRect? = nil) -> NSRect {
        let visible = visible ?? preferredScreenFrame()
        return NSRect(origin: restoredOrigin(size: size, screenFrame: visible), size: size)
    }

    private func preferredScreenFrame() -> NSRect {
        restoredScreen()?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSScreen.screens.first?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private func size(for mode: DisplayMode, screenFrame: NSRect) -> NSSize {
        if mode == .minimal {
            return NSSize(width: mode.defaultWidth * widgetView.fontScale, height: mode.defaultHeight * widgetView.fontScale)
        }
        return NSSize(
            width: savedWidth(for: mode, screenFrame: screenFrame),
            height: savedHeight(for: mode, screenFrame: screenFrame)
        )
    }

    private func savedWidth(for mode: DisplayMode, screenFrame: NSRect) -> CGFloat {
        guard let key = mode.widthDefaultsKey,
              defaults.object(forKey: key) != nil else {
            return constrainedWidth(mode.defaultWidth, for: mode, screenFrame: screenFrame)
        }
        return constrainedWidth(CGFloat(defaults.double(forKey: key)), for: mode, screenFrame: screenFrame)
    }

    private func savedHeight(for mode: DisplayMode, screenFrame: NSRect) -> CGFloat {
        guard let key = mode.heightDefaultsKey,
              defaults.object(forKey: key) != nil else {
            return constrainedHeight(mode.defaultHeight, for: mode, screenFrame: screenFrame)
        }
        return constrainedHeight(CGFloat(defaults.double(forKey: key)), for: mode, screenFrame: screenFrame)
    }

    private func constrainedWidth(_ width: CGFloat, for mode: DisplayMode, screenFrame: NSRect) -> CGFloat {
        guard mode.isVerticallyResizable else {
            return mode.defaultWidth
        }
        let screenMaximum = max(mode.minimumWidth, screenFrame.width - 24)
        return clampCGFloat(width, min: mode.minimumWidth * widgetView.fontScale, max: screenMaximum)
    }

    private func constrainedHeight(_ height: CGFloat, for mode: DisplayMode, screenFrame: NSRect) -> CGFloat {
        guard mode.isVerticallyResizable else {
            return mode.defaultHeight
        }
        let screenMaximum = max(mode.minimumHeight, screenFrame.height - 24)
        return clampCGFloat(height, min: mode.minimumHeight * widgetView.fontScale, max: screenMaximum)
    }

    private func clampCGFloat(_ value: CGFloat, min minimum: CGFloat, max maximum: CGFloat) -> CGFloat {
        guard maximum >= minimum else {
            return minimum
        }
        return Swift.min(Swift.max(value, minimum), maximum)
    }

    private func constrainedFrame(_ frame: NSRect, for mode: DisplayMode, screenFrame: NSRect) -> NSRect {
        guard mode.isVerticallyResizable else {
            let size = NSSize(width: mode.defaultWidth, height: mode.defaultHeight)
            return NSRect(origin: frame.origin, size: size)
        }

        let width = constrainedWidth(frame.width, for: mode, screenFrame: screenFrame)
        let height = constrainedHeight(frame.height, for: mode, screenFrame: screenFrame)
        return NSRect(
            x: frame.minX,
            y: frame.maxY - height,
            width: width,
            height: height
        )
    }

    private func persistModeSize() {
        guard !standardWindow else { return }
        guard let panel else {
            return
        }
        let screenFrame = screen(for: panel.frame)?.visibleFrame ?? preferredScreenFrame()
        if let key = displayMode.widthDefaultsKey {
            let width = constrainedWidth(panel.frame.width, for: displayMode, screenFrame: screenFrame)
            defaults.set(Double(width), forKey: key)
        }
        if let key = displayMode.heightDefaultsKey {
            let height = constrainedHeight(panel.frame.height, for: displayMode, screenFrame: screenFrame)
            defaults.set(Double(height), forKey: key)
        }
        defaults.synchronize()
    }

    private func restoredOrigin(size: NSSize, screenFrame visible: NSRect) -> NSPoint {
        let corner = defaults.string(forKey: DefaultsKey.positionCorner).flatMap(AnchorCorner.init(rawValue:))
        let offsetX = defaults.object(forKey: DefaultsKey.positionOffsetX).map { _ in CGFloat(defaults.double(forKey: DefaultsKey.positionOffsetX)) }
        let offsetY = defaults.object(forKey: DefaultsKey.positionOffsetY).map { _ in CGFloat(defaults.double(forKey: DefaultsKey.positionOffsetY)) }
        return WindowPositioning.restoredOrigin(
            size: size,
            screenFrame: visible,
            corner: corner,
            offsetX: offsetX,
            offsetY: offsetY
        )
    }

    private func frame(for size: NSSize, anchoredTo corner: AnchorCorner, preserving oldFrame: NSRect) -> NSRect {
        switch corner {
        case .topLeft:
            return NSRect(x: oldFrame.minX, y: oldFrame.maxY - size.height, width: size.width, height: size.height)
        case .topRight:
            return NSRect(x: oldFrame.maxX - size.width, y: oldFrame.maxY - size.height, width: size.width, height: size.height)
        case .bottomLeft:
            return NSRect(x: oldFrame.minX, y: oldFrame.minY, width: size.width, height: size.height)
        case .bottomRight:
            return NSRect(x: oldFrame.maxX - size.width, y: oldFrame.minY, width: size.width, height: size.height)
        }
    }

    private func persistPosition() {
        guard !standardWindow else { return }
        guard let panel else {
            return
        }

        let candidateFrame = panel.frame
        guard let screen = screen(for: candidateFrame) ?? NSScreen.main ?? NSScreen.screens.first else {
            return
        }
        let visible = screen.visibleFrame
        let frame = NSRect(
            origin: WindowPositioning.clampedOrigin(candidateFrame.origin, size: candidateFrame.size, screenFrame: visible),
            size: candidateFrame.size
        )
        if frame.origin != candidateFrame.origin {
            panel.setFrameOrigin(frame.origin)
        }
        let corner = WindowPositioning.nearestCorner(for: frame, screenFrame: visible)
        let offsets = WindowPositioning.offsets(for: frame, screenFrame: visible, corner: corner)

        if let screenID = screenIdentifier(screen) {
            defaults.set(screenID, forKey: DefaultsKey.positionScreen)
        }
        defaults.set(corner.rawValue, forKey: DefaultsKey.positionCorner)
        defaults.set(Double(offsets.x), forKey: DefaultsKey.positionOffsetX)
        defaults.set(Double(offsets.y), forKey: DefaultsKey.positionOffsetY)
        defaults.synchronize()
    }

    private func nearestCorner(for frame: NSRect) -> AnchorCorner {
        let visible = screen(for: frame)?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSScreen.screens.first?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return WindowPositioning.nearestCorner(for: frame, screenFrame: visible)
    }

    private func clamped(_ frame: NSRect) -> NSRect {
        let visible = screen(for: frame)?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSScreen.screens.first?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSRect(origin: WindowPositioning.clampedOrigin(frame.origin, size: frame.size, screenFrame: visible), size: frame.size)
    }

    private func clamped(_ frame: NSRect, mouseLocation: NSPoint) -> NSRect {
        let visible = dragTargetScreen(for: frame, mouseLocation: mouseLocation)?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSScreen.screens.first?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSRect(origin: WindowPositioning.clampedOrigin(frame.origin, size: frame.size, screenFrame: visible), size: frame.size)
    }

    private func dragTargetScreen(for frame: NSRect, mouseLocation: NSPoint) -> NSScreen? {
        let screens = NSScreen.screens
        if let screen = screens.first(where: { $0.visibleFrame.contains(mouseLocation) })
            ?? screens.first(where: { $0.frame.contains(mouseLocation) }) {
            return screen
        }
        return screen(for: frame)
    }

    private func restoredScreen() -> NSScreen? {
        guard let savedID = defaults.string(forKey: DefaultsKey.positionScreen) else {
            return nil
        }
        return NSScreen.screens.first { screenIdentifier($0) == savedID }
    }

    private func screen(for frame: NSRect) -> NSScreen? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else {
            return nil
        }

        let bestIntersecting = screens
            .map { screen in (screen, WindowPositioning.intersectionArea(frame, screen.visibleFrame)) }
            .max { $0.1 < $1.1 }

        if let bestIntersecting, bestIntersecting.1 > 0 {
            return bestIntersecting.0
        }

        let center = NSPoint(x: frame.midX, y: frame.midY)
        return screens.min {
            WindowPositioning.distanceSquared(from: center, to: $0.visibleFrame) < WindowPositioning.distanceSquared(from: center, to: $1.visibleFrame)
        }
    }

    private func screenIdentifier(_ screen: NSScreen) -> String? {
        if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            return number.stringValue
        }
        if #available(macOS 10.15, *) {
            return screen.localizedName
        }
        return nil
    }

}

private final class GitHubPRView: NSView {
    var snapshot = PullRequestSnapshot(state: .loading, updatedAt: Date()) {
        didSet {
            if let selectedIndex, selectedIndex >= displayedPullRequests.count {
                self.selectedIndex = nil
            }
            clampListScrollOffset()
            needsDisplay = true
        }
    }

    var displayMode = DisplayMode.expanded {
        didSet {
            clampListScrollOffset()
            needsDisplay = true
            updateTrackingAreas()
        }
    }

    var backgroundOpacity: CGFloat = 0.86 {
        didSet { needsDisplay = true }
    }

    var fontScale: CGFloat = 1 {
        didSet { updateScaledBounds() }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateScaledBounds()
    }

    private func updateScaledBounds() {
        let scale = min(2, max(0.8, fontScale))
        // Keep drawing and hit testing in the same logical coordinates.
        setBoundsSize(NSSize(width: frame.width / scale, height: frame.height / scale))
        clampListScrollOffset()
        updateTrackingAreas()
        needsDisplay = true
    }

    var pinnedPullRequestIDs: Set<String> = [] {
        didSet { needsDisplay = true }
    }

    var onOpenPullRequest: ((PullRequestSummary) -> Void)?
    var standardWindow = false
    var onTogglePullRequestPin: ((PullRequestSummary) -> Void)?
    var onDragFrame: ((NSRect, NSPoint) -> Void)?
    var onResizeFrame: ((NSRect, NSPoint) -> Void)?
    var onEndDrag: (() -> Void)?
    var onEndResize: (() -> Void)?
    var contextMenuProvider: (() -> NSMenu?)?

    private var trackingArea: NSTrackingArea?
    private var selectedIndex: Int?
    private var hoveredIndex: Int?
    private var isResizeHandleHovered = false
    private var isPinToggleHovered = false
    private var dragStartMouse: NSPoint?
    private var dragStartFrame: NSRect?
    private var resizeStartMouse: NSPoint?
    private var resizeStartFrame: NSRect?
    private var resizeKeepsRightEdge = false
    private var listScrollOffset: CGFloat = 0
    private var listViewportRect = NSRect.zero
    private var listContentHeight: CGFloat = 0

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    private var displayedPullRequests: [PullRequestSummary] {
        Array(snapshot.pullRequests.prefix(displayMode.visibleRowLimit))
    }

    func selectedPullRequest() -> PullRequestSummary? {
        guard let selectedIndex, displayedPullRequests.indices.contains(selectedIndex) else {
            return nil
        }
        return displayedPullRequests[selectedIndex]
    }

    func selectPullRequest(stableID: String) {
        selectedIndex = displayedPullRequests.firstIndex { $0.stableID == stableID }
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        trackingArea = area
        addTrackingArea(area)
    }

    override func draw(_ dirtyRect: NSRect) {
        drawBackground()

        switch displayMode {
        case .expanded:
            drawExpanded()
        case .compact:
            drawCompact()
        case .minimal:
            drawMinimal()
        }
        drawResizeHandle()
    }

    override func mouseDown(with event: NSEvent) {
        guard event.type == .leftMouseDown else {
            super.mouseDown(with: event)
            return
        }

        let point = convert(event.locationInWindow, from: nil)
        if resizeHandleRect().contains(point), let window {
            selectedIndex = nil
            resizeStartMouse = NSEvent.mouseLocation
            resizeStartFrame = window.frame
            resizeKeepsRightEdge = point.x < bounds.midX
            needsDisplay = true
            return
        }

        if let pinIndex = pinToggleIndex(at: point) {
            selectedIndex = pinIndex
            if event.clickCount == 1 {
                onTogglePullRequestPin?(displayedPullRequests[pinIndex])
            }
            dragStartMouse = nil
            dragStartFrame = nil
            needsDisplay = true
            return
        }

        selectedIndex = rowIndex(at: point)
        dragStartMouse = standardWindow ? nil : NSEvent.mouseLocation
        dragStartFrame = standardWindow ? nil : window?.frame

        if event.clickCount >= 2, let pullRequest = selectedPullRequest() {
            onOpenPullRequest?(pullRequest)
            dragStartMouse = nil
            dragStartFrame = nil
        }

        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        if let resizeStartMouse, let resizeStartFrame {
            let currentPoint = NSEvent.mouseLocation
            let deltaY = currentPoint.y - resizeStartMouse.y
            let deltaX = currentPoint.x - resizeStartMouse.x
            let nextHeight = resizeStartFrame.height - deltaY
            let nextWidth = resizeKeepsRightEdge
                ? resizeStartFrame.width - deltaX
                : resizeStartFrame.width + deltaX
            let nextFrame = NSRect(
                x: resizeKeepsRightEdge ? resizeStartFrame.maxX - nextWidth : resizeStartFrame.minX,
                y: resizeStartFrame.maxY - nextHeight,
                width: nextWidth,
                height: nextHeight
            )
            onResizeFrame?(nextFrame, currentPoint)
            return
        }

        guard let dragStartMouse, let dragStartFrame else {
            super.mouseDragged(with: event)
            return
        }

        let currentPoint = NSEvent.mouseLocation
        var nextFrame = dragStartFrame
        nextFrame.origin.x += currentPoint.x - dragStartMouse.x
        nextFrame.origin.y += currentPoint.y - dragStartMouse.y
        onDragFrame?(nextFrame, currentPoint)
    }

    override func mouseUp(with event: NSEvent) {
        if resizeStartMouse != nil {
            onEndResize?()
        }
        if dragStartMouse != nil {
            onEndDrag?()
        }
        resizeStartMouse = nil
        resizeStartFrame = nil
        resizeKeepsRightEdge = false
        dragStartMouse = nil
        dragStartFrame = nil
    }

    override func scrollWheel(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let maxOffset = maxListScrollOffset()
        guard listViewportRect.contains(point), maxOffset > 0 else {
            super.scrollWheel(with: event)
            return
        }

        let rawDelta = event.scrollingDeltaY != 0 ? event.scrollingDeltaY : event.deltaY * 12
        listScrollOffset = clamp(listScrollOffset - rawDelta, min: 0, max: maxOffset)
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let nextResizeHandleHovered = resizeHandleRect().contains(point)
        let nextPinToggleHovered = !nextResizeHandleHovered && pinToggleIndex(at: point) != nil
        let nextHoveredIndex = nextResizeHandleHovered ? nil : rowIndex(at: point)
        if isResizeHandleHovered != nextResizeHandleHovered || isPinToggleHovered != nextPinToggleHovered || hoveredIndex != nextHoveredIndex {
            isResizeHandleHovered = nextResizeHandleHovered
            isPinToggleHovered = nextPinToggleHovered
            hoveredIndex = nextHoveredIndex
            if nextResizeHandleHovered {
                NSCursor.resizeUpDown.set()
            } else if nextPinToggleHovered {
                NSCursor.pointingHand.set()
            } else {
                NSCursor.arrow.set()
            }
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        isResizeHandleHovered = false
        isPinToggleHovered = false
        hoveredIndex = nil
        NSCursor.arrow.set()
        needsDisplay = true
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        selectedIndex = rowIndex(at: point) ?? selectedIndex
        needsDisplay = true
        return contextMenuProvider?()
    }

    private func drawBackground() {
        let rect = bounds.insetBy(dx: 1, dy: 1)
        NSColor(calibratedWhite: 0.09, alpha: backgroundOpacity).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8).fill()
        NSColor(calibratedWhite: 1, alpha: 0.12).setStroke()
        let border = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)
        border.lineWidth = 1
        border.stroke()
    }

    private func drawResizeHandle() {
        guard !standardWindow, displayMode.isVerticallyResizable else {
            return
        }

        let handleWidth: CGFloat = displayMode == .compact ? 28 : 36
        let handleHeight: CGFloat = 3
        let rect = NSRect(
            x: bounds.midX - handleWidth / 2,
            y: bounds.maxY - 7,
            width: handleWidth,
            height: handleHeight
        )
        let alpha: CGFloat = isResizeHandleHovered || resizeStartMouse != nil ? 0.42 : 0.22
        NSColor(calibratedWhite: 1, alpha: alpha).setFill()
        NSBezierPath(roundedRect: rect, xRadius: handleHeight / 2, yRadius: handleHeight / 2).fill()
    }

    private func drawExpanded() {
        let content = bounds.insetBy(dx: 12, dy: 10)
        drawHeader(in: NSRect(x: content.minX, y: content.minY, width: content.width, height: 42), compact: false)

        let viewport = NSRect(x: content.minX, y: 56, width: content.width, height: bounds.height - 76)
        updateListMetrics(viewport: viewport)
        drawClipped(to: viewport) {
            let rows = rowRects()
            for (index, rect) in rows.enumerated() where rect.intersects(viewport) {
                drawRow(displayedPullRequests[index], in: rect, index: index, compact: false)
            }
        }
        drawScrollIndicator(in: viewport)

        if displayedPullRequests.isEmpty {
            drawEmptyState(in: NSRect(x: content.minX, y: 66, width: content.width, height: 160))
        }
    }

    private func drawCompact() {
        let content = bounds.insetBy(dx: 10, dy: 8)
        drawHeader(in: NSRect(x: content.minX, y: content.minY, width: content.width, height: 26), compact: true)

        let viewport = NSRect(x: content.minX, y: 36, width: content.width, height: bounds.height - 54)
        updateListMetrics(viewport: viewport)
        drawClipped(to: viewport) {
            let rows = rowRects()
            for (index, rect) in rows.enumerated() where rect.intersects(viewport) {
                drawRow(displayedPullRequests[index], in: rect, index: index, compact: true)
            }
        }
        drawScrollIndicator(in: viewport)

        if displayedPullRequests.isEmpty {
            drawEmptyState(in: NSRect(x: content.minX, y: 40, width: content.width, height: 60))
        }
    }

    private func drawMinimal() {
        let aggregate = GitHubPRNormalizer.aggregate(snapshot.pullRequests)
        let label: String
        if snapshot.state == .loading {
            label = "Loading"
        } else if snapshot.state.isError && aggregate.total == 0 {
            label = snapshot.state.label
        } else if aggregate.total == 0 {
            label = "No PRs"
        } else if aggregate.failing > 0 {
            label = "\(aggregate.total) PRs, \(aggregate.failing) failing"
        } else if aggregate.pending > 0 {
            label = "\(aggregate.total) PRs, \(aggregate.pending) pending"
        } else if aggregate.needsReview > 0 {
            label = "\(aggregate.total) PRs, review"
        } else {
            label = "\(aggregate.total) PRs ready"
        }

        let color = snapshot.state.isError ? palette(.redText) : NSColor(calibratedWhite: 1, alpha: 0.90)
        drawText(
            label,
            in: bounds.insetBy(dx: 10, dy: 9),
            font: .systemFont(ofSize: 12, weight: .semibold),
            color: color,
            alignment: .center
        )
    }

    private func drawHeader(in rect: NSRect, compact: Bool) {
        let aggregate = GitHubPRNormalizer.aggregate(snapshot.pullRequests)
        let title = snapshot.account.map { "\($0) PRs" } ?? "GitHub PRs"
        let subtitle: String
        if compact {
            subtitle = "\(aggregate.total) open  \(aggregate.failing) failing  \(aggregate.pending) pending"
        } else {
            let host = snapshot.host ?? "github.com"
            subtitle = "\(host)  \(aggregate.total) open  \(aggregate.failing) failing  \(aggregate.pending) pending  \(aggregate.needsReview) review"
        }

        drawText(
            title,
            in: NSRect(x: rect.minX, y: rect.minY, width: rect.width - 92, height: compact ? 14 : 18),
            font: .systemFont(ofSize: compact ? 11 : 13, weight: .semibold),
            color: NSColor(calibratedWhite: 1, alpha: 0.92),
            alignment: .left
        )
        drawText(
            subtitle,
            in: NSRect(x: rect.minX, y: rect.minY + (compact ? 13 : 20), width: rect.width, height: 14),
            font: .systemFont(ofSize: compact ? 9 : 10, weight: .regular),
            color: NSColor(calibratedWhite: 1, alpha: 0.52),
            alignment: .left
        )

        let chipRect = NSRect(x: rect.maxX - 86, y: rect.minY + 1, width: 86, height: 18)
        drawChip(snapshot.isStale ? "Stale" : snapshot.state.label, in: chipRect, tone: tone(for: snapshot.state))
    }

    private func drawRow(_ pullRequest: PullRequestSummary, in rect: NSRect, index: Int, compact: Bool) {
        if selectedIndex == index || hoveredIndex == index {
            let alpha: CGFloat = selectedIndex == index ? 0.14 : 0.08
            NSColor(calibratedWhite: 1, alpha: alpha).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill()
        }

        let pinned = pinnedPullRequestIDs.contains(pullRequest.stableID)
        let pinOffset: CGFloat = 8
        drawPinAccent(
            in: rect,
            compact: compact,
            pinned: pinned,
            highlighted: selectedIndex == index || hoveredIndex == index
        )

        let age = RelativeDateTimeFormatter().localizedString(for: pullRequest.updatedAt, relativeTo: Date())
        let repoName = compact ? compactRepositoryName(pullRequest.repository) : pullRequest.repository
        let meta = compact ? "\(repoName)#\(pullRequest.number)" : "\(repoName) #\(pullRequest.number)   \(age)"

        if compact {
            let approvalWidth = chipWidth(for: pullRequest.approval.label, fontSize: 9)
            let checksWidth = chipWidth(for: pullRequest.checks.state.label, fontSize: 9)
            let chipY = rect.minY + 4
            let checksRect = NSRect(x: rect.maxX - checksWidth - 6, y: chipY, width: checksWidth, height: 16)
            let approvalRect = NSRect(
                x: checksRect.minX - approvalWidth - 4,
                y: chipY,
                width: approvalWidth,
                height: 16
            )
            drawChip(
                pullRequest.checks.state.label,
                in: checksRect,
                tone: tone(for: pullRequest.checks.state)
            )
            drawChip(
                pullRequest.approval.label,
                in: approvalRect,
                tone: tone(for: pullRequest.approval)
            )

            drawText(
                meta,
                in: NSRect(x: rect.minX + 6 + pinOffset, y: rect.minY + 4, width: max(32, approvalRect.minX - rect.minX - 10 - pinOffset), height: 15),
                font: monospacedMetadataFont(ofSize: 10, weight: .medium),
                color: NSColor(calibratedWhite: 1, alpha: 0.82),
                alignment: .left
            )
            return
        }

        let statusColumnWidth: CGFloat = 164
        let statusX = rect.maxX - statusColumnWidth - 8
        let statusMaxX = rect.maxX - 8
        let textWidth = max(80, statusX - rect.minX - 12)

        let metaFont = monospacedMetadataFont(ofSize: 10, weight: .medium)
        let metaColor = NSColor(calibratedWhite: 1, alpha: 0.52)
        let metaRect = NSRect(x: rect.minX + 8 + pinOffset, y: rect.minY + 4, width: max(32, textWidth - pinOffset), height: 13)
        let numberText = "#\(pullRequest.number)"
        let numberWidth = ceil(estimatedTextWidth(numberText, font: metaFont)) + 4
        let measuredAgeWidth = min(max(46, ceil(estimatedTextWidth(age, font: metaFont)) + 2), 88)
        let gap: CGFloat = 6
        let showsAge = metaRect.width >= numberWidth + measuredAgeWidth + 42 + gap * 2
        let ageWidth = showsAge ? measuredAgeWidth : 0
        let numberX = metaRect.maxX - ageWidth - (showsAge ? gap : 0) - numberWidth
        let repoWidth = max(28, numberX - metaRect.minX - gap)

        drawText(
            repoName,
            in: NSRect(x: metaRect.minX, y: metaRect.minY, width: repoWidth, height: metaRect.height),
            font: metaFont,
            color: metaColor,
            alignment: .left
        )
        drawText(
            numberText,
            in: NSRect(x: numberX, y: metaRect.minY, width: numberWidth, height: metaRect.height),
            font: metaFont,
            color: metaColor,
            alignment: .left
        )
        if showsAge {
            drawText(
                age,
                in: NSRect(x: metaRect.maxX - ageWidth, y: metaRect.minY, width: ageWidth, height: metaRect.height),
                font: metaFont,
                color: metaColor,
                alignment: .right
            )
        }

        let approvalWidth = chipWidth(for: pullRequest.approval.label, fontSize: 10)
        let checksWidth = chipWidth(for: pullRequest.checks.state.label, fontSize: 10)
        let checksRect = NSRect(
            x: statusMaxX - checksWidth,
            y: rect.minY + 5,
            width: checksWidth,
            height: 18
        )
        let approvalRect = NSRect(
            x: statusX,
            y: rect.minY + 5,
            width: min(approvalWidth, max(42, checksRect.minX - statusX - 4)),
            height: 18
        )
        drawChip(
            pullRequest.approval.label,
            in: approvalRect,
            tone: tone(for: pullRequest.approval)
        )
        drawChip(
            pullRequest.checks.state.label,
            in: checksRect,
            tone: tone(for: pullRequest.checks.state)
        )

        drawWorkflowDots(
            for: pullRequest,
            in: NSRect(x: statusX, y: rect.minY + 25, width: statusMaxX - statusX, height: 8)
        )

        drawText(
            pullRequest.isDraft ? "Draft: \(pullRequest.title)" : pullRequest.title,
            in: NSRect(x: rect.minX + 8 + pinOffset, y: rect.minY + 18, width: max(32, textWidth - pinOffset), height: 15),
            font: .systemFont(ofSize: 12, weight: .medium),
            color: NSColor(calibratedWhite: 1, alpha: pullRequest.isDraft ? 0.62 : 0.88),
            alignment: .left
        )
    }

    private func drawPinAccent(in rect: NSRect, compact: Bool, pinned: Bool, highlighted: Bool) {
        let height = compact ? max(10, rect.height - 10) : max(16, rect.height - 12)
        let accentRect = NSRect(
            x: rect.minX + 3,
            y: rect.midY - height / 2,
            width: 3,
            height: height
        )
        let color = pinned
            ? palette(.blueText).withAlphaComponent(highlighted ? 1.0 : 0.82)
            : NSColor(calibratedWhite: 1, alpha: highlighted ? 0.30 : 0.10)
        color.setFill()
        NSBezierPath(roundedRect: accentRect, xRadius: 1.5, yRadius: 1.5).fill()
    }

    private func drawEmptyState(in rect: NSRect) {
        let title: String
        let detail: String

        switch snapshot.state {
        case .loading:
            title = "Loading pull requests"
            detail = "Running GitHub CLI."
        case .empty:
            title = "No open pull requests"
            detail = "gh search returned an empty list."
        case .ghMissing:
            title = "GitHub CLI not found"
            detail = "Install gh with Homebrew or ensure it is available on PATH."
        case .authRequired:
            title = "GitHub authentication required"
            detail = "Run gh auth login."
        case .networkUnavailable:
            title = "Network unavailable"
            detail = snapshot.diagnostic ?? "GitHub CLI could not reach GitHub."
        case .rateLimited:
            title = "Rate limited"
            detail = snapshot.diagnostic ?? "GitHub rejected the refresh due to rate limits."
        case .invalidOutput:
            title = "Invalid GitHub CLI output"
            detail = snapshot.diagnostic ?? "The widget could not parse gh output."
        case .commandFailed:
            title = "GitHub CLI command failed"
            detail = snapshot.diagnostic ?? "Refresh failed."
        case .ready, .partial:
            title = "No visible pull requests"
            detail = snapshot.diagnostic ?? "No rows available for this display mode."
        }

        drawText(
            title,
            in: NSRect(x: rect.minX, y: rect.minY + 18, width: rect.width, height: 20),
            font: .systemFont(ofSize: 13, weight: .semibold),
            color: NSColor(calibratedWhite: 1, alpha: 0.86),
            alignment: .center
        )
        drawText(
            detail,
            in: NSRect(x: rect.minX + 18, y: rect.minY + 42, width: rect.width - 36, height: 36),
            font: .systemFont(ofSize: 11, weight: .regular),
            color: NSColor(calibratedWhite: 1, alpha: 0.50),
            alignment: .center
        )
    }

    private func rowRects() -> [NSRect] {
        let count = displayedPullRequests.count
        guard count > 0 else {
            return []
        }

        switch displayMode {
        case .expanded:
            let rowHeight: CGFloat = 34
            let firstY: CGFloat = listViewportRect.minY - listScrollOffset
            return (0..<count).map { index in
                NSRect(x: listViewportRect.minX, y: firstY + CGFloat(index) * 35, width: listViewportRect.width - 7, height: rowHeight)
            }
        case .compact:
            let rowHeight: CGFloat = 22
            let firstY: CGFloat = listViewportRect.minY - listScrollOffset
            return (0..<count).map { index in
                NSRect(x: listViewportRect.minX, y: firstY + CGFloat(index) * 24, width: listViewportRect.width - 7, height: rowHeight)
            }
        case .minimal:
            return []
        }
    }

    private func rowIndex(at point: NSPoint) -> Int? {
        guard listViewportRect.contains(point) else {
            return nil
        }
        for (index, rect) in rowRects().enumerated() where rect.contains(point) {
            return index
        }
        return nil
    }

    private func pinToggleIndex(at point: NSPoint) -> Int? {
        guard listViewportRect.contains(point) else {
            return nil
        }
        for (index, rect) in rowRects().enumerated() where pinToggleRect(for: rect).contains(point) {
            return index
        }
        return nil
    }

    private func pinToggleRect(for rowRect: NSRect) -> NSRect {
        NSRect(x: rowRect.minX, y: rowRect.minY, width: 16, height: rowRect.height)
    }

    private func resizeHandleRect() -> NSRect {
        guard !standardWindow, displayMode.isVerticallyResizable else {
            return .zero
        }
        return NSRect(x: 0, y: max(0, bounds.maxY - 12), width: bounds.width, height: 12)
    }

    private func updateListMetrics(viewport: NSRect) {
        listViewportRect = viewport
        let rowCount = displayedPullRequests.count
        switch displayMode {
        case .expanded:
            listContentHeight = rowCount == 0 ? 0 : CGFloat(rowCount - 1) * 35 + 34
        case .compact:
            listContentHeight = rowCount == 0 ? 0 : CGFloat(rowCount - 1) * 24 + 22
        case .minimal:
            listContentHeight = 0
        }
        clampListScrollOffset()
    }

    private func clampListScrollOffset() {
        listScrollOffset = clamp(listScrollOffset, min: 0, max: maxListScrollOffset())
    }

    private func maxListScrollOffset() -> CGFloat {
        max(0, listContentHeight - max(0, listViewportRect.height))
    }

    private func drawText(
        _ value: String,
        in rect: NSRect,
        font: NSFont,
        color: NSColor,
        alignment: NSTextAlignment
    ) {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = .byTruncatingTail

        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: style
        ]
        (value as NSString).draw(in: rect, withAttributes: attributes)
    }

    private func monospacedMetadataFont(ofSize size: CGFloat, weight: NSFont.Weight) -> NSFont {
        NSFont(name: "Menlo", size: size) ?? NSFont.systemFont(ofSize: size, weight: weight)
    }

    private func estimatedTextWidth(_ value: String, font: NSFont) -> CGFloat {
        let pointSize = max(1, font.pointSize)
        let defaultWidth = pointSize * (font.isFixedPitch ? 0.62 : 0.56)
        var width: CGFloat = 0

        for scalar in value.unicodeScalars {
            switch scalar.value {
            case 9, 32:
                width += pointSize * 0.34
            case 33, 44, 46, 58, 59, 73, 105, 108, 124:
                width += pointSize * 0.32
            case 35, 37, 38, 64, 77, 87, 109, 119:
                width += pointSize * 0.78
            case 0x3000...0x10FFFF:
                width += pointSize
            default:
                width += defaultWidth
            }
        }

        return width
    }

    private func drawChip(_ value: String, in rect: NSRect, tone: ChipTone) {
        tone.fill.setFill()
        NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).fill()
        drawText(
            value,
            in: rect.insetBy(dx: 5, dy: 2),
            font: .systemFont(ofSize: rect.height <= 16 ? 9 : 10, weight: .semibold),
            color: tone.text,
            alignment: .center
        )
    }

    private func drawWorkflowDots(for pullRequest: PullRequestSummary, in rect: NSRect) {
        let dots = workflowDots(for: pullRequest)
        guard !dots.isEmpty else {
            drawText(
                pullRequest.checks.state.label,
                in: NSRect(x: rect.minX, y: rect.minY - 2, width: rect.width, height: 12),
                font: .systemFont(ofSize: 9, weight: .medium),
                color: NSColor(calibratedWhite: 1, alpha: 0.48),
                alignment: .left
            )
            return
        }

        let spacing: CGFloat = 7
        let dotRadius: CGFloat = 2.7
        let overflowGap: CGFloat = 4
        let overflowFont = NSFont.systemFont(ofSize: 8, weight: .semibold)
        let fullCapacity = dotCapacity(width: rect.width, spacing: spacing, radius: dotRadius)
        let hasOverflow = dots.count > fullCapacity

        let overflowWidth: CGFloat
        let maxDots: Int
        if hasOverflow {
            var capacity = fullCapacity
            var labelWidth: CGFloat = 0
            for _ in 0..<3 {
                let overflow = max(1, dots.count - capacity)
                labelWidth = ceil(estimatedTextWidth("+\(overflow)", font: overflowFont)) + 5
                let availableDotWidth = max(0, rect.width - labelWidth - overflowGap)
                let nextCapacity = dotCapacity(width: availableDotWidth, spacing: spacing, radius: dotRadius)
                if nextCapacity == capacity {
                    break
                }
                capacity = nextCapacity
            }
            overflowWidth = labelWidth
            maxDots = max(1, capacity)
        } else {
            overflowWidth = 0
            maxDots = fullCapacity
        }

        let dotsRect = hasOverflow
            ? NSRect(x: rect.minX + overflowWidth + overflowGap, y: rect.minY, width: max(0, rect.width - overflowWidth - overflowGap), height: rect.height)
            : rect
        let visibleDots = dots.prefix(maxDots)
        let centerY = rect.midY
        let visibleCount = visibleDots.count
        let dotRunWidth = CGFloat(visibleCount - 1) * spacing + dotRadius * 2
        let startX = dotsRect.maxX - dotRunWidth + dotRadius

        for (index, dot) in visibleDots.enumerated() {
            let center = NSPoint(x: startX + CGFloat(index) * spacing, y: centerY)
            drawDot(center: center, radius: dotRadius, color: color(forWorkflowBucket: dot.bucket))
        }

        if dots.count > maxDots {
            let overflow = dots.count - maxDots
            drawText(
                "+\(overflow)",
                in: NSRect(x: rect.minX, y: rect.minY - 3, width: overflowWidth, height: 12),
                font: overflowFont,
                color: NSColor(calibratedWhite: 1, alpha: 0.50),
                alignment: .right
            )
        }
    }

    private func dotCapacity(width: CGFloat, spacing: CGFloat, radius: CGFloat) -> Int {
        guard width >= radius * 2 else {
            return 0
        }
        return max(1, Int(floor((width - radius * 2) / spacing)) + 1)
    }

    private func workflowDots(for pullRequest: PullRequestSummary) -> [WorkflowCheck] {
        if !pullRequest.workflowChecks.isEmpty {
            return pullRequest.workflowChecks.sorted { left, right in
                workflowSeverity(left.bucket) > workflowSeverity(right.bucket)
            }
        }

        var synthetic: [WorkflowCheck] = []
        synthetic += (0..<pullRequest.checks.failing).map { index in
            WorkflowCheck(name: "failing-\(index)", workflow: nil, bucket: "fail", url: nil)
        }
        synthetic += (0..<pullRequest.checks.pending).map { index in
            WorkflowCheck(name: "pending-\(index)", workflow: nil, bucket: "pending", url: nil)
        }
        synthetic += (0..<pullRequest.checks.passing).map { index in
            WorkflowCheck(name: "passing-\(index)", workflow: nil, bucket: "pass", url: nil)
        }
        return synthetic
    }

    private func drawDot(center: NSPoint, radius: CGFloat, color: NSColor) {
        color.setFill()
        NSBezierPath(ovalIn: NSRect(
            x: center.x - radius,
            y: center.y - radius,
            width: radius * 2,
            height: radius * 2
        )).fill()
    }

    private func drawClipped(to rect: NSRect, drawing: () -> Void) {
        guard rect.width > 0, rect.height > 0 else {
            return
        }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: rect).addClip()
        drawing()
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawScrollIndicator(in viewport: NSRect) {
        let maxOffset = maxListScrollOffset()
        guard maxOffset > 0, viewport.height > 24 else {
            return
        }

        let trackRect = NSRect(x: viewport.maxX - 4, y: viewport.minY + 3, width: 2, height: viewport.height - 6)
        NSColor(calibratedWhite: 1, alpha: 0.14).setFill()
        NSBezierPath(roundedRect: trackRect, xRadius: 1, yRadius: 1).fill()

        let thumbHeight = clamp((viewport.height / max(1, listContentHeight)) * trackRect.height, min: 18, max: trackRect.height)
        let travel = max(0, trackRect.height - thumbHeight)
        let thumbY = trackRect.minY + (listScrollOffset / maxOffset) * travel
        let thumbRect = NSRect(x: trackRect.minX - 0.5, y: thumbY, width: 3, height: thumbHeight)
        NSColor(calibratedWhite: 1, alpha: 0.34).setFill()
        NSBezierPath(roundedRect: thumbRect, xRadius: 1.5, yRadius: 1.5).fill()
    }

    private func chipWidth(for value: String, fontSize: CGFloat) -> CGFloat {
        let font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        let width = (value as NSString).size(withAttributes: [.font: font]).width + 16
        return min(max(42, ceil(width)), 88)
    }

    private func compactRepositoryName(_ repository: String) -> String {
        repository.split(separator: "/").last.map(String.init) ?? repository
    }

    private func workflowSeverity(_ bucket: String) -> Int {
        switch bucket.lowercased() {
        case "fail", "cancel":
            return 3
        case "pending":
            return 2
        case "pass", "skipping":
            return 1
        default:
            return 0
        }
    }

    private func color(forWorkflowBucket bucket: String) -> NSColor {
        switch bucket.lowercased() {
        case "fail", "cancel":
            return palette(.redText)
        case "pending":
            return palette(.amberText)
        case "pass", "skipping":
            return palette(.greenText)
        default:
            return palette(.grayText)
        }
    }

    private func clamp(_ value: CGFloat, min minimum: CGFloat, max maximum: CGFloat) -> CGFloat {
        Swift.min(Swift.max(value, minimum), maximum)
    }

    private func tone(for state: AppState) -> ChipTone {
        if snapshot.isStale {
            return ChipTone(fill: palette(.amberFill), text: palette(.amberText))
        }
        switch state {
        case .ready, .empty:
            return ChipTone(fill: palette(.greenFill), text: palette(.greenText))
        case .partial, .loading:
            return ChipTone(fill: palette(.blueFill), text: palette(.blueText))
        case .authRequired, .networkUnavailable, .rateLimited:
            return ChipTone(fill: palette(.amberFill), text: palette(.amberText))
        case .ghMissing, .invalidOutput, .commandFailed:
            return ChipTone(fill: palette(.redFill), text: palette(.redText))
        }
    }

    private func tone(for status: ApprovalStatus) -> ChipTone {
        switch status {
        case .approved, .notRequired:
            return ChipTone(fill: palette(.greenFill), text: palette(.greenText))
        case .changesRequested:
            return ChipTone(fill: palette(.redFill), text: palette(.redText))
        case .reviewRequired, .reviewRequested:
            return ChipTone(fill: palette(.amberFill), text: palette(.amberText))
        case .unknown:
            return ChipTone(fill: palette(.grayFill), text: palette(.grayText))
        }
    }

    private func tone(for state: CheckState) -> ChipTone {
        switch state {
        case .passing:
            return ChipTone(fill: palette(.greenFill), text: palette(.greenText))
        case .failing:
            return ChipTone(fill: palette(.redFill), text: palette(.redText))
        case .pending:
            return ChipTone(fill: palette(.amberFill), text: palette(.amberText))
        case .missing, .unknown:
            return ChipTone(fill: palette(.grayFill), text: palette(.grayText))
        }
    }
}

private struct ChipTone {
    let fill: NSColor
    let text: NSColor
}

private enum PaletteKey {
    case greenFill
    case greenText
    case amberFill
    case amberText
    case redFill
    case redText
    case blueFill
    case blueText
    case grayFill
    case grayText
}

private func palette(_ key: PaletteKey) -> NSColor {
    switch key {
    case .greenFill:
        return NSColor(calibratedRed: 0.06, green: 0.42, blue: 0.24, alpha: 0.38)
    case .greenText:
        return NSColor(calibratedRed: 0.58, green: 0.95, blue: 0.72, alpha: 1)
    case .amberFill:
        return NSColor(calibratedRed: 0.64, green: 0.39, blue: 0.06, alpha: 0.38)
    case .amberText:
        return NSColor(calibratedRed: 1.00, green: 0.78, blue: 0.42, alpha: 1)
    case .redFill:
        return NSColor(calibratedRed: 0.62, green: 0.12, blue: 0.14, alpha: 0.38)
    case .redText:
        return NSColor(calibratedRed: 1.00, green: 0.57, blue: 0.58, alpha: 1)
    case .blueFill:
        return NSColor(calibratedRed: 0.10, green: 0.31, blue: 0.62, alpha: 0.34)
    case .blueText:
        return NSColor(calibratedRed: 0.57, green: 0.76, blue: 1.00, alpha: 1)
    case .grayFill:
        return NSColor(calibratedWhite: 0.55, alpha: 0.22)
    case .grayText:
        return NSColor(calibratedWhite: 0.88, alpha: 0.92)
    }
}

private enum SmokeTests {
    static func run() {
        var failures: [String] = []

        do {
            let decoder = GitHubWidgetJSON.decoder()
            let searchRows = try decoder.decode([GitHubPRSearchRow].self, from: FixtureLoader.data(named: "gh-search-prs.sample.json"))
            assert(searchRows.count == 2, "search fixture should contain two PRs", failures: &failures)

            let approved = try decoder.decode(GitHubPRDetail.self, from: FixtureLoader.data(named: "gh-pr-view-approved.sample.json"))
            assert(GitHubPRNormalizer.approvalStatus(from: approved) == .approved, "approved detail should normalize to approved", failures: &failures)
            for decision in ["", "   "] {
                let data = try JSONSerialization.data(withJSONObject: [
                    "reviewDecision": decision,
                    "latestReviews": [["state": "APPROVED"]],
                    "reviewRequests": []
                ])
                let detail = try decoder.decode(GitHubPRDetail.self, from: data)
                assert(GitHubPRNormalizer.approvalStatus(from: detail) == .approved, "empty aggregate decision should use approved review", failures: &failures)
            }

            let approvedWithRequestsJSON = """
            {
              "reviewDecision": "APPROVED",
              "latestReviews": [
                {
                  "author": {
                    "login": "reviewer-one"
                  },
                  "state": "APPROVED",
                  "submittedAt": "2026-08-20T09:30:00Z"
                }
              ],
              "reviewRequests": [
                {
                  "login": "reviewer-two"
                }
              ],
              "url": "https://github.com/example/repo/pull/2772"
            }
            """
            let approvedWithRequests = try decoder.decode(GitHubPRDetail.self, from: Data(approvedWithRequestsJSON.utf8))
            assert(
                GitHubPRNormalizer.approvalStatus(from: approvedWithRequests) == .approved,
                "approved reviewDecision should override stale review requests",
                failures: &failures
            )

            let changes = try decoder.decode(GitHubPRDetail.self, from: FixtureLoader.data(named: "gh-pr-view-changes-requested.sample.json"))
            assert(GitHubPRNormalizer.approvalStatus(from: changes) == .changesRequested, "changes-requested detail should normalize to changesRequested", failures: &failures)

            let checks = try decoder.decode([GitHubCheckRow].self, from: FixtureLoader.data(named: "gh-pr-checks.sample.json"))
            let summary = GitHubPRNormalizer.checkSummary(from: checks)
            assert(summary.state == .pending, "checks fixture should normalize to pending", failures: &failures)
            assert(summary.passing == 1 && summary.pending == 1 && summary.failing == 0, "check counts should match fixture", failures: &failures)

            let normalized = try FixtureLoader.normalizedSnapshot()
            assert(normalized.pullRequests.count == 2, "normalized fixture should contain two PRs", failures: &failures)
            let pinnedRows = PullRequestOrdering.sorted(
                normalized.pullRequests,
                sortMode: .activity,
                pinnedIDs: ["acme/web#77"]
            )
            assert(pinnedRows.first?.stableID == "acme/web#77", "pinned PR should sort before normal activity order", failures: &failures)
            let prunedPins = PinStore.prunedPins(
                ["acme/api#123", "acme/web#77", "acme/closed#9"],
                keeping: Set(normalized.pullRequests.map(\.stableID))
            )
            assert(prunedPins == ["acme/api#123", "acme/web#77"], "pin pruning should remove PRs absent from successful snapshots", failures: &failures)

            let normalizedRows = GitHubPRNormalizer.normalize(
                searchRows: searchRows,
                detailsByURL: ["https://github.com/acme/api/pull/123": approved],
                failedHydrationURLs: []
            )
            assert(normalizedRows.first?.checks.state == .missing, "normalized row without rollup should show missing checks", failures: &failures)
            assert(normalizedRows.first?.workflowChecks.isEmpty == true, "normalized row should not invent workflow checks without rollup data", failures: &failures)

            let screenFrame = NSRect(x: 100, y: 50, width: 1440, height: 900)
            let widgetSize = NSSize(width: 430, height: 280)
            let storedFrame = NSRect(x: 1086, y: 639, width: widgetSize.width, height: widgetSize.height)
            let corner = WindowPositioning.nearestCorner(for: storedFrame, screenFrame: screenFrame)
            let offsets = WindowPositioning.offsets(for: storedFrame, screenFrame: screenFrame, corner: corner)
            let restoredOrigin = WindowPositioning.restoredOrigin(
                size: widgetSize,
                screenFrame: screenFrame,
                corner: corner,
                offsetX: offsets.x,
                offsetY: offsets.y
            )
            assert(corner == .topRight, "position helper should choose nearest top-right corner", failures: &failures)
            assert(abs(offsets.x - 24) < 0.1 && abs(offsets.y - 31) < 0.1, "position helper should persist top-right offsets", failures: &failures)
            assert(restoredOrigin == storedFrame.origin, "position helper should restore persisted origin", failures: &failures)

            let clampedOrigin = WindowPositioning.clampedOrigin(
                NSPoint(x: -500, y: 2000),
                size: widgetSize,
                screenFrame: screenFrame
            )
            assert(clampedOrigin.x == screenFrame.minX && clampedOrigin.y == screenFrame.maxY - widgetSize.height, "position helper should clamp origins to visible screen", failures: &failures)

            let rollupJSON = """
            {
              "reviewDecision": "APPROVED",
              "statusCheckRollup": [
                {
                  "__typename": "CheckRun",
                  "conclusion": "SUCCESS",
                  "detailsUrl": "https://github.com/example/repo/actions/runs/1/job/1",
                  "name": "build",
                  "status": "COMPLETED",
                  "workflowName": "CI"
                },
                {
                  "__typename": "CheckRun",
                  "conclusion": "",
                  "detailsUrl": "https://github.com/example/repo/actions/runs/1/job/2",
                  "name": "integration",
                  "status": "IN_PROGRESS",
                  "workflowName": "CI"
                },
                {
                  "__typename": "StatusContext",
                  "context": "CodeRabbit",
                  "state": "SUCCESS",
                  "targetUrl": ""
                }
              ],
              "url": "https://github.com/example/repo/pull/1"
            }
            """
            let rollupDetail = try decoder.decode(GitHubPRDetail.self, from: Data(rollupJSON.utf8))
            let rollupChecks = GitHubPRNormalizer.checkRows(from: rollupDetail.statusCheckRollup)
            let rollupSummary = GitHubPRNormalizer.checkSummary(from: rollupChecks)
            assert(rollupChecks?.count == 3, "statusCheckRollup fallback should produce check rows with empty URLs", failures: &failures)
            assert(rollupSummary.state == .pending, "statusCheckRollup fallback should preserve pending state", failures: &failures)

            let rollupSearchRowsJSON = """
            [
              {
                "number": 1,
                "title": "Use rollup checks",
                "url": "https://github.com/example/repo/pull/1",
                "repository": {
                  "name": "repo",
                  "nameWithOwner": "example/repo"
                },
                "author": {
                  "login": "octocat"
                },
                "isDraft": false,
                "updatedAt": "2026-08-30T09:31:00Z",
                "createdAt": "2026-08-30T09:00:00Z",
                "labels": []
              }
            ]
            """
            let rollupSearchRows = try decoder.decode([GitHubPRSearchRow].self, from: Data(rollupSearchRowsJSON.utf8))
            let normalizedRollupRows = GitHubPRNormalizer.normalize(
                searchRows: rollupSearchRows,
                detailsByURL: ["https://github.com/example/repo/pull/1": rollupDetail],
                failedHydrationURLs: []
            )
            assert(normalizedRollupRows.first?.checks.state == .pending, "normalized row should use statusCheckRollup for check status", failures: &failures)
            assert(normalizedRollupRows.first?.workflowChecks.count == 3, "normalized row should expose statusCheckRollup workflow checks", failures: &failures)

            let emptyLinkChecksJSON = """
            [
              {
                "bucket": "pass",
                "completedAt": "0001-01-01T00:00:00Z",
                "description": "Review completed",
                "event": "",
                "link": "",
                "name": "CodeRabbit",
                "startedAt": "0001-01-01T00:00:00Z",
                "state": "SUCCESS",
                "workflow": ""
              }
            ]
            """
            let emptyLinkChecks = try decoder.decode([GitHubCheckRow].self, from: Data(emptyLinkChecksJSON.utf8))
            assert(emptyLinkChecks.count == 1 && emptyLinkChecks[0].link == nil, "checks decoder should tolerate empty link URLs", failures: &failures)

            try testGitHubCLIResolver(failures: &failures)
        } catch {
            failures.append("Unexpected smoke-test error: \(error)")
        }

        if failures.isEmpty {
            print("GitHub Widget smoke tests passed.")
            exit(0)
        }

        for failure in failures {
            fputs("Smoke test failed: \(failure)\n", stderr)
        }
        exit(1)
    }

    private static func assert(_ condition: Bool, _ message: String, failures: inout [String]) {
        if !condition {
            failures.append(message)
        }
    }

    private static func testGitHubCLIResolver(failures: inout [String]) throws {
        let defaultCandidates = GitHubCLIResolver.candidatePaths(pathValue: nil)
        assert(
            Array(defaultCandidates.prefix(2)) == GitHubCLIResolver.defaultLocations,
            "gh resolver should check Apple Silicon and Intel Homebrew paths first",
            failures: &failures
        )

        let fileManager = FileManager.default
        let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("github-widget-gh-resolver-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: root) }

        let appleHomebrewGH = root
            .appendingPathComponent("opt", isDirectory: true)
            .appendingPathComponent("homebrew", isDirectory: true)
            .appendingPathComponent("bin", isDirectory: true)
            .appendingPathComponent("gh")
        let intelHomebrewGH = root
            .appendingPathComponent("usr", isDirectory: true)
            .appendingPathComponent("local", isDirectory: true)
            .appendingPathComponent("bin", isDirectory: true)
            .appendingPathComponent("gh")
        try createExecutableFile(at: appleHomebrewGH)
        try createExecutableFile(at: intelHomebrewGH)

        let homebrewResolution = GitHubCLIResolver.resolve(
            environment: [:],
            standardLocations: [appleHomebrewGH.path, intelHomebrewGH.path]
        )
        assert(
            homebrewResolution.executableURL?.path == appleHomebrewGH.path,
            "gh resolver should prefer Apple Silicon Homebrew before Intel Homebrew",
            failures: &failures
        )

        let pathDirectory = root
            .appendingPathComponent("custom-path", isDirectory: true)
            .appendingPathComponent("bin", isDirectory: true)
        let pathGH = pathDirectory.appendingPathComponent("gh")
        try createExecutableFile(at: pathGH)

        let pathResolution = GitHubCLIResolver.resolve(
            environment: ["PATH": pathDirectory.path],
            standardLocations: [root.appendingPathComponent("missing-gh").path]
        )
        assert(
            pathResolution.executableURL?.path == pathGH.path,
            "gh resolver should fall back to PATH directories",
            failures: &failures
        )

        let nonExecutableDirectory = root.appendingPathComponent("non-executable", isDirectory: true)
        let nonExecutableGH = nonExecutableDirectory.appendingPathComponent("gh")
        try fileManager.createDirectory(at: nonExecutableDirectory, withIntermediateDirectories: true)
        _ = fileManager.createFile(atPath: nonExecutableGH.path, contents: Data())

        let missingResolution = GitHubCLIResolver.resolve(
            environment: ["PATH": nonExecutableDirectory.path],
            standardLocations: [root.appendingPathComponent("still-missing-gh").path]
        )
        assert(
            missingResolution.executableURL == nil,
            "gh resolver should reject missing and non-executable files",
            failures: &failures
        )
    }

    private static func createExecutableFile(at url: URL) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        _ = fileManager.createFile(atPath: url.path, contents: Data("#!/bin/sh\n".utf8))
        _ = chmod(url.path, mode_t(0o755))
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}

if let index = CommandLine.arguments.firstIndex(of: "--screenshots"), CommandLine.arguments.indices.contains(index + 1) {
    _ = NSApplication.shared
    let directory = URL(fileURLWithPath: CommandLine.arguments[index + 1], isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for (name, mode, standard) in [("expanded", DisplayMode.expanded, false), ("compact", .compact, false), ("standard-window", .expanded, true)] {
        let screenshotScale = CGFloat(Double(ProcessInfo.processInfo.environment["GITHUB_WIDGET_SCREENSHOT_FONT_SCALE"] ?? "1") ?? 1)
        let view = GitHubPRView(frame: NSRect(x: 0, y: 0, width: (mode == .expanded ? 640 : 460) * screenshotScale, height: (mode == .expanded ? 200 : 130) * screenshotScale))
        view.displayMode = mode
        view.standardWindow = standard
        view.fontScale = screenshotScale
        view.backgroundOpacity = 1
        view.snapshot = try FixtureLoader.normalizedSnapshot()
        view.pinnedPullRequestIDs = ["acme/api#123"]
        let window = NSWindow(contentRect: view.bounds, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "GitHub Widget"
        if standard { window.contentView = view }
        let captureView = standard ? view.superview! : view
        captureView.layoutSubtreeIfNeeded()
        let bitmap = captureView.bitmapImageRepForCachingDisplay(in: captureView.bounds)!
        captureView.cacheDisplay(in: captureView.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent("\(name).png"))
    }
    exit(0)
}

if CommandLine.arguments.contains("--smoke-test") {
    SmokeTests.run()
}

if CommandLine.arguments.contains("--log-smoke-test") {
    GitHubWidgetLogger.installCrashHandlers()
    GitHubWidgetLogger.info("Log smoke test completed.")
    print(GitHubWidgetLogger.logURL.path)
    exit(0)
}

GitHubWidgetLogger.installCrashHandlers()

private let app = NSApplication.shared
private let delegate = AppDelegate()
app.delegate = delegate
app.run()
