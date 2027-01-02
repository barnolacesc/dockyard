// ABOUTME: Shared wire protocol, exit codes, error taxonomy, and JSON DTOs for `dy` CLI and Dockyard app.
// ABOUTME: Compiled into both Dockyard.app and the dy-cli helper binary to guarantee schema stability.

import Foundation

public enum CLISchema {
    public static let schemaVersion = 1
    public static let protocolVersion = 1
    public static let maxMessageBytes = 64 * 1024
    public static let maxFrameBytes = 4 * 1024 * 1024
    public static let defaultRequestTimeoutSeconds: TimeInterval = 20
}

public enum CLIExitCode: Int32, Codable, Sendable {
    case ok = 0
    case internalError = 1
    case invalidArguments = 2
    case notFound = 3
    case ambiguousTarget = 4
    case blocked = 5
    case stateChangedOrConflict = 6
    case permissionDenied = 7
    case unsupported = 8
    case appUnavailable = 9
    case timeout = 10
    case partialResult = 11
}

public enum CLIErrorCode: String, Codable, Sendable {
    case invalidArguments = "invalid_arguments"
    case notFound = "not_found"
    case ambiguousTarget = "ambiguous_target"
    case blocked = "blocked"
    case stateChanged = "state_changed"
    case busy = "busy"
    case conflict = "conflict"
    case permissionDenied = "permission_denied"
    case unsupported = "unsupported"
    case appUnavailable = "app_unavailable"
    case timeout = "timeout"
    case partialResult = "partial_result"
    case managedByWorkstream = "managed_by_workstream"
    case protocolIncompatible = "protocol_incompatible"
    case internalError = "internal_error"

    public var exitCode: CLIExitCode {
        switch self {
        case .invalidArguments: .invalidArguments
        case .notFound: .notFound
        case .ambiguousTarget: .ambiguousTarget
        case .blocked, .managedByWorkstream: .blocked
        case .stateChanged, .busy, .conflict: .stateChangedOrConflict
        case .permissionDenied: .permissionDenied
        case .unsupported, .protocolIncompatible: .unsupported
        case .appUnavailable: .appUnavailable
        case .timeout: .timeout
        case .partialResult: .partialResult
        case .internalError: .internalError
        }
    }
}

public struct CLIWarning: Codable, Equatable, Sendable {
    public let code: String
    public let message: String
    public let paths: [String]?

    public init(code: String, message: String, paths: [String]? = nil) {
        self.code = code
        self.message = message
        self.paths = paths
    }
}

public struct CLIAmbiguousCandidate: Codable, Equatable, Sendable {
    public let id: String
    public let kind: String
    public let name: String
    public let projectName: String?
    public let directory: String?

    public init(id: String, kind: String, name: String, projectName: String? = nil, directory: String? = nil) {
        self.id = id
        self.kind = kind
        self.name = name
        self.projectName = projectName
        self.directory = directory
    }
}

public struct CLIErrorPayload: Codable, Equatable, Error, Sendable {
    public let code: CLIErrorCode
    public let message: String
    public let hint: String?
    public let retryable: Bool
    public let reasons: [String]?
    public let candidates: [CLIAmbiguousCandidate]?
    public let operationId: String?

    public init(
        code: CLIErrorCode,
        message: String,
        hint: String? = nil,
        retryable: Bool = false,
        reasons: [String]? = nil,
        candidates: [CLIAmbiguousCandidate]? = nil,
        operationId: String? = nil
    ) {
        self.code = code
        self.message = message
        self.hint = hint
        self.retryable = retryable
        self.reasons = reasons
        self.candidates = candidates
        self.operationId = operationId
    }
}

public struct CLIEnvelope<T: Codable & Sendable>: Codable, Sendable {
    public let schemaVersion: Int
    public let ok: Bool
    public let data: T?
    public let warnings: [CLIWarning]
    public let error: CLIErrorPayload?

    public init(
        schemaVersion: Int = CLISchema.schemaVersion,
        ok: Bool,
        data: T?,
        warnings: [CLIWarning] = [],
        error: CLIErrorPayload? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.ok = ok
        self.data = data
        self.warnings = warnings
        self.error = error
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, ok, data, warnings, error
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(ok, forKey: .ok)
        if let data {
            try container.encode(data, forKey: .data)
        } else {
            try container.encodeNil(forKey: .data)
        }
        try container.encode(warnings, forKey: .warnings)
        if let error {
            try container.encode(error, forKey: .error)
        } else {
            try container.encodeNil(forKey: .error)
        }
    }
}

public struct CLIEmptyData: Codable, Equatable, Sendable {
    public init() {}
}

// MARK: - Caller Context

public struct CLICallerContext: Codable, Equatable, Sendable {
    public let clientVersion: String
    public let protocolVersion: Int
    public let pid: Int32
    public let workstreamId: String?
    public let projectDir: String?
    public let worktreeDir: String?
    public let tmuxSession: String?
    public let workingDirectory: String?

    public init(
        clientVersion: String,
        protocolVersion: Int = CLISchema.protocolVersion,
        pid: Int32,
        workstreamId: String? = nil,
        projectDir: String? = nil,
        worktreeDir: String? = nil,
        tmuxSession: String? = nil,
        workingDirectory: String? = nil
    ) {
        self.clientVersion = clientVersion
        self.protocolVersion = protocolVersion
        self.pid = pid
        self.workstreamId = workstreamId
        self.projectDir = projectDir
        self.worktreeDir = worktreeDir
        self.tmuxSession = tmuxSession
        self.workingDirectory = workingDirectory
    }
}

// MARK: - Policy & Permissions

public enum CLIControlMode: String, Codable, CaseIterable, Sendable {
    case full
    case readOnly = "read_only"
    case disabled
}

// MARK: - Domain DTOs

public struct CLIDoctorData: Codable, Equatable, Sendable {
    public let clientVersion: String
    public let appVersion: String?
    public let appRunning: Bool
    public let protocolVersion: Int
    public let appProtocolVersion: Int?
    public let protocolCompatible: Bool
    public let socketPath: String
    public let socketReachable: Bool
    public let tmuxAvailable: Bool
    public let tmuxPath: String?
    public let tmuxVersion: String?
    public let tmuxSocket: String
    public let companionRunning: Bool?
    public let controlMode: CLIControlMode?
    public let permissions: CLIPermissionSummary
    public let capabilities: [String]
    public let launcherStatus: String
    public let launcherPath: String
    public let macTorn: CLIMacTornStatus?
    public let actions: [String]

    public init(
        clientVersion: String,
        appVersion: String?,
        appRunning: Bool,
        protocolVersion: Int,
        appProtocolVersion: Int?,
        protocolCompatible: Bool,
        socketPath: String,
        socketReachable: Bool,
        tmuxAvailable: Bool,
        tmuxPath: String?,
        tmuxVersion: String?,
        tmuxSocket: String,
        companionRunning: Bool?,
        controlMode: CLIControlMode?,
        permissions: CLIPermissionSummary,
        capabilities: [String],
        launcherStatus: String,
        launcherPath: String,
        macTorn: CLIMacTornStatus?,
        actions: [String]
    ) {
        self.clientVersion = clientVersion
        self.appVersion = appVersion
        self.appRunning = appRunning
        self.protocolVersion = protocolVersion
        self.appProtocolVersion = appProtocolVersion
        self.protocolCompatible = protocolCompatible
        self.socketPath = socketPath
        self.socketReachable = socketReachable
        self.tmuxAvailable = tmuxAvailable
        self.tmuxPath = tmuxPath
        self.tmuxVersion = tmuxVersion
        self.tmuxSocket = tmuxSocket
        self.companionRunning = companionRunning
        self.controlMode = controlMode
        self.permissions = permissions
        self.capabilities = capabilities
        self.launcherStatus = launcherStatus
        self.launcherPath = launcherPath
        self.macTorn = macTorn
        self.actions = actions
    }
}

public struct CLIPermissionSummary: Codable, Equatable, Sendable {
    public let canRead: Bool
    public let canControl: Bool
    public let callerWorkstreamId: String?
    public let projectScope: String
    public let denialReason: String?

    public init(
        canRead: Bool,
        canControl: Bool,
        callerWorkstreamId: String? = nil,
        projectScope: String = "all",
        denialReason: String? = nil
    ) {
        self.canRead = canRead
        self.canControl = canControl
        self.callerWorkstreamId = callerWorkstreamId
        self.projectScope = projectScope
        self.denialReason = denialReason
    }
}

public struct CLIProjectSummary: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let directory: String
    public let isGitRepo: Bool
    public let defaultBranch: String?
    public let workstreamCount: Int
    public let lastAccessedAt: Date

    public init(
        id: String,
        name: String,
        directory: String,
        isGitRepo: Bool,
        defaultBranch: String?,
        workstreamCount: Int,
        lastAccessedAt: Date
    ) {
        self.id = id
        self.name = name
        self.directory = directory
        self.isGitRepo = isGitRepo
        self.defaultBranch = defaultBranch
        self.workstreamCount = workstreamCount
        self.lastAccessedAt = lastAccessedAt
    }
}

public struct CLIProjectListData: Codable, Equatable, Sendable {
    public let generatedAt: Date
    public let projects: [CLIProjectSummary]

    public init(generatedAt: Date, projects: [CLIProjectSummary]) {
        self.generatedAt = generatedAt
        self.projects = projects
    }
}

public struct CLIProviderCapabilities: Codable, Equatable, Sendable {
    public let reportsMainAgentState: Bool
    public let reportsSubagentState: Bool
    public let supportsTmuxPersistence: Bool
    public let supportsCLISessionResume: Bool
    public let supportsLivePermissionControl: Bool
    public let supportsSafeMessaging: Bool
    public let supportsCooperativePause: Bool
    public let stateReportingStrategy: String

    public init(
        reportsMainAgentState: Bool,
        reportsSubagentState: Bool,
        supportsTmuxPersistence: Bool,
        supportsCLISessionResume: Bool,
        supportsLivePermissionControl: Bool,
        supportsSafeMessaging: Bool,
        supportsCooperativePause: Bool,
        stateReportingStrategy: String
    ) {
        self.reportsMainAgentState = reportsMainAgentState
        self.reportsSubagentState = reportsSubagentState
        self.supportsTmuxPersistence = supportsTmuxPersistence
        self.supportsCLISessionResume = supportsCLISessionResume
        self.supportsLivePermissionControl = supportsLivePermissionControl
        self.supportsSafeMessaging = supportsSafeMessaging
        self.supportsCooperativePause = supportsCooperativePause
        self.stateReportingStrategy = stateReportingStrategy
    }
}

public struct CLIWorkstreamIdentity: Codable, Equatable, Sendable {
    public let projectId: String
    public let projectName: String
    public let projectDirectory: String
    public let workstreamId: String
    public let uiTitle: String
    public let internalName: String
    public let workingDirectory: String
    public let worktreePath: String?
    public let branch: String?
    public let provider: String
    public let providerDisplayName: String
    public let capabilities: CLIProviderCapabilities
    public let tmuxSessionName: String?

    public init(
        projectId: String,
        projectName: String,
        projectDirectory: String,
        workstreamId: String,
        uiTitle: String,
        internalName: String,
        workingDirectory: String,
        worktreePath: String?,
        branch: String?,
        provider: String,
        providerDisplayName: String,
        capabilities: CLIProviderCapabilities,
        tmuxSessionName: String?
    ) {
        self.projectId = projectId
        self.projectName = projectName
        self.projectDirectory = projectDirectory
        self.workstreamId = workstreamId
        self.uiTitle = uiTitle
        self.internalName = internalName
        self.workingDirectory = workingDirectory
        self.worktreePath = worktreePath
        self.branch = branch
        self.provider = provider
        self.providerDisplayName = providerDisplayName
        self.capabilities = capabilities
        self.tmuxSessionName = tmuxSessionName
    }
}

public struct CLISubagentInfo: Codable, Equatable, Sendable {
    public let id: String
    public let type: String
    public let updatedAt: Date

    public init(id: String, type: String, updatedAt: Date) {
        self.id = id
        self.type = type
        self.updatedAt = updatedAt
    }
}

public enum CLIPauseState: String, Codable, Equatable, Sendable {
    case none
    case pauseRequested = "pause_requested"
    case paused
}

public struct CLIPauseInfo: Codable, Equatable, Sendable {
    public let state: CLIPauseState
    public let mode: String?
    public let reason: String?
    public let requestedAt: Date?
    public let acknowledgedAt: Date?
    public let advisoryDelivery: String?

    public init(
        state: CLIPauseState,
        mode: String? = nil,
        reason: String? = nil,
        requestedAt: Date? = nil,
        acknowledgedAt: Date? = nil,
        advisoryDelivery: String? = nil
    ) {
        self.state = state
        self.mode = mode
        self.reason = reason
        self.requestedAt = requestedAt
        self.acknowledgedAt = acknowledgedAt
        self.advisoryDelivery = advisoryDelivery
    }
}

public struct CLIWorkstreamActivity: Codable, Equatable, Sendable {
    public let observedState: String
    public let rawHookState: String?
    public let decayed: Bool
    public let source: String
    public let observedAt: Date?
    public let ageSeconds: Int?
    public let waitingReason: String?
    public let needsHumanAttention: Bool
    public let subagents: [CLISubagentInfo]
    public let lastActivityAt: Date?
    public let turnStartedAt: Date?
    public let processAgeSeconds: Int?
    public let turnDurationSeconds: Int?
    public let idleDurationSeconds: Int?
    public let eta: String?
    public let pause: CLIPauseInfo
    public let nextStep: String?

    public init(
        observedState: String,
        rawHookState: String?,
        decayed: Bool,
        source: String,
        observedAt: Date?,
        ageSeconds: Int?,
        waitingReason: String?,
        needsHumanAttention: Bool,
        subagents: [CLISubagentInfo],
        lastActivityAt: Date?,
        turnStartedAt: Date?,
        processAgeSeconds: Int?,
        turnDurationSeconds: Int?,
        idleDurationSeconds: Int?,
        eta: String? = nil,
        pause: CLIPauseInfo = CLIPauseInfo(state: .none),
        nextStep: String? = nil
    ) {
        self.observedState = observedState
        self.rawHookState = rawHookState
        self.decayed = decayed
        self.source = source
        self.observedAt = observedAt
        self.ageSeconds = ageSeconds
        self.waitingReason = waitingReason
        self.needsHumanAttention = needsHumanAttention
        self.subagents = subagents
        self.lastActivityAt = lastActivityAt
        self.turnStartedAt = turnStartedAt
        self.processAgeSeconds = processAgeSeconds
        self.turnDurationSeconds = turnDurationSeconds
        self.idleDurationSeconds = idleDurationSeconds
        self.eta = eta
        self.pause = pause
        self.nextStep = nextStep
    }

    private enum CodingKeys: String, CodingKey {
        case observedState, rawHookState, decayed, source, observedAt, ageSeconds
        case waitingReason, needsHumanAttention, subagents, lastActivityAt, turnStartedAt
        case processAgeSeconds, turnDurationSeconds, idleDurationSeconds, eta, pause, nextStep
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(observedState, forKey: .observedState)
        try c.encodeIfPresent(rawHookState, forKey: .rawHookState)
        try c.encode(decayed, forKey: .decayed)
        try c.encode(source, forKey: .source)
        try c.encodeIfPresent(observedAt, forKey: .observedAt)
        try c.encodeIfPresent(ageSeconds, forKey: .ageSeconds)
        try c.encodeIfPresent(waitingReason, forKey: .waitingReason)
        try c.encode(needsHumanAttention, forKey: .needsHumanAttention)
        try c.encode(subagents, forKey: .subagents)
        try c.encodeIfPresent(lastActivityAt, forKey: .lastActivityAt)
        try c.encodeIfPresent(turnStartedAt, forKey: .turnStartedAt)
        try c.encodeIfPresent(processAgeSeconds, forKey: .processAgeSeconds)
        try c.encodeIfPresent(turnDurationSeconds, forKey: .turnDurationSeconds)
        try c.encodeIfPresent(idleDurationSeconds, forKey: .idleDurationSeconds)
        if let eta {
            try c.encode(eta, forKey: .eta)
        } else {
            try c.encodeNil(forKey: .eta)
        }
        try c.encode(pause, forKey: .pause)
        try c.encodeIfPresent(nextStep, forKey: .nextStep)
    }
}

public struct CLIAttributedProcess: Codable, Equatable, Sendable {
    public let pid: Int32
    public let ppid: Int32
    public let name: String
    public let category: String
    public let cpuPercent: Double?
    public let rssBytes: UInt64
    public let startedAt: Date?
    public let isUsefulWork: Bool

    public init(
        pid: Int32,
        ppid: Int32,
        name: String,
        category: String,
        cpuPercent: Double?,
        rssBytes: UInt64,
        startedAt: Date?,
        isUsefulWork: Bool
    ) {
        self.pid = pid
        self.ppid = ppid
        self.name = name
        self.category = category
        self.cpuPercent = cpuPercent
        self.rssBytes = rssBytes
        self.startedAt = startedAt
        self.isUsefulWork = isUsefulWork
    }
}

public struct CLIActiveService: Codable, Equatable, Sendable {
    public let port: Int
    public let pid: Int32?
    public let processName: String?
    public let source: String

    public init(port: Int, pid: Int32?, processName: String?, source: String) {
        self.port = port
        self.pid = pid
        self.processName = processName
        self.source = source
    }
}

public struct CLIWorkstreamResources: Codable, Equatable, Sendable {
    public let cpuPercent: Double?
    public let cpuScale: String
    public let sampleIntervalMs: Int
    public let rssBytes: UInt64
    public let processCount: Int
    public let processes: [CLIAttributedProcess]
    public let listeningPorts: [Int]
    public let activeServices: [CLIActiveService]
    public let isPartialEstimate: Bool
    public let partialReason: String?

    public init(
        cpuPercent: Double?,
        cpuScale: String = "single_core_100",
        sampleIntervalMs: Int,
        rssBytes: UInt64,
        processCount: Int,
        processes: [CLIAttributedProcess],
        listeningPorts: [Int],
        activeServices: [CLIActiveService],
        isPartialEstimate: Bool,
        partialReason: String? = nil
    ) {
        self.cpuPercent = cpuPercent
        self.cpuScale = cpuScale
        self.sampleIntervalMs = sampleIntervalMs
        self.rssBytes = rssBytes
        self.processCount = processCount
        self.processes = processes
        self.listeningPorts = listeningPorts
        self.activeServices = activeServices
        self.isPartialEstimate = isPartialEstimate
        self.partialReason = partialReason
    }
}

public struct CLIGitStatus: Codable, Equatable, Sendable {
    public let available: Bool
    public let head: String?
    public let shortHead: String?
    public let branch: String?
    public let upstream: String?
    public let publishedRemoteRefs: [String]
    public let defaultBranch: String?
    public let commitsAheadOfDefault: Int?
    public let unpushedCommits: Int?
    public let stagedFiles: [String]
    public let modifiedFiles: [String]
    public let untrackedFiles: [String]
    public let generatedUntrackedFiles: [String]
    public let unsavedEditorFiles: [String]
    public let relatedWorkspaces: [CLIRelatedWorkspaceCheck]?
    public let inspectedAt: Date

    public init(
        available: Bool,
        head: String?,
        shortHead: String?,
        branch: String?,
        upstream: String?,
        publishedRemoteRefs: [String],
        defaultBranch: String?,
        commitsAheadOfDefault: Int?,
        unpushedCommits: Int?,
        stagedFiles: [String],
        modifiedFiles: [String],
        untrackedFiles: [String],
        generatedUntrackedFiles: [String],
        unsavedEditorFiles: [String],
        relatedWorkspaces: [CLIRelatedWorkspaceCheck]? = nil,
        inspectedAt: Date
    ) {
        self.available = available
        self.head = head
        self.shortHead = shortHead
        self.branch = branch
        self.upstream = upstream
        self.publishedRemoteRefs = publishedRemoteRefs
        self.defaultBranch = defaultBranch
        self.commitsAheadOfDefault = commitsAheadOfDefault
        self.unpushedCommits = unpushedCommits
        self.stagedFiles = stagedFiles
        self.modifiedFiles = modifiedFiles
        self.untrackedFiles = untrackedFiles
        self.generatedUntrackedFiles = generatedUntrackedFiles
        self.unsavedEditorFiles = unsavedEditorFiles
        self.relatedWorkspaces = relatedWorkspaces
        self.inspectedAt = inspectedAt
    }
}

public struct CLIRelatedWorkspaceCheck: Codable, Equatable, Sendable {
    public let path: String
    public let exists: Bool
    public let branch: String?
    public let dirtyCount: Int?
    public let note: String

    public init(path: String, exists: Bool, branch: String?, dirtyCount: Int?, note: String) {
        self.path = path
        self.exists = exists
        self.branch = branch
        self.dirtyCount = dirtyCount
        self.note = note
    }
}

public struct CLIPRStatus: Codable, Equatable, Sendable {
    public let number: Int
    public let title: String
    public let state: String
    public let url: String
    public let isDraft: Bool
    public let hasConflicts: Bool
    public let reviewStatus: String
    public let checksSummary: String
    public let checksPassed: Int
    public let checksFailed: Int
    public let checksPending: Int
    public let checksTotal: Int
    public let checksStale: Bool
    public let fetchedAt: Date?

    public init(
        number: Int,
        title: String,
        state: String,
        url: String,
        isDraft: Bool,
        hasConflicts: Bool,
        reviewStatus: String,
        checksSummary: String,
        checksPassed: Int,
        checksFailed: Int,
        checksPending: Int,
        checksTotal: Int,
        checksStale: Bool,
        fetchedAt: Date?
    ) {
        self.number = number
        self.title = title
        self.state = state
        self.url = url
        self.isDraft = isDraft
        self.hasConflicts = hasConflicts
        self.reviewStatus = reviewStatus
        self.checksSummary = checksSummary
        self.checksPassed = checksPassed
        self.checksFailed = checksFailed
        self.checksPending = checksPending
        self.checksTotal = checksTotal
        self.checksStale = checksStale
        self.fetchedAt = fetchedAt
    }
}

public enum CLICloseDecision: String, Codable, Equatable, Sendable {
    case eligible
    case blocked
    case unknown
}

public struct CLICloseEvaluation: Codable, Equatable, Sendable {
    public let decision: CLICloseDecision
    public let reasons: [String]
    public let warnings: [CLIWarning]
    public let plannedActions: [String]
    public let preservedItems: [String]
    public let revision: String

    public init(
        decision: CLICloseDecision,
        reasons: [String],
        warnings: [CLIWarning],
        plannedActions: [String],
        preservedItems: [String],
        revision: String
    ) {
        self.decision = decision
        self.reasons = reasons
        self.warnings = warnings
        self.plannedActions = plannedActions
        self.preservedItems = preservedItems
        self.revision = revision
    }
}

public struct CLIWorkstreamReport: Codable, Equatable, Sendable {
    public let identity: CLIWorkstreamIdentity
    public let activity: CLIWorkstreamActivity
    public let resources: CLIWorkstreamResources
    public let git: CLIGitStatus
    public let pr: CLIPRStatus?
    public let closeEvaluation: CLICloseEvaluation

    public init(
        identity: CLIWorkstreamIdentity,
        activity: CLIWorkstreamActivity,
        resources: CLIWorkstreamResources,
        git: CLIGitStatus,
        pr: CLIPRStatus?,
        closeEvaluation: CLICloseEvaluation
    ) {
        self.identity = identity
        self.activity = activity
        self.resources = resources
        self.git = git
        self.pr = pr
        self.closeEvaluation = closeEvaluation
    }
}

public struct CLITmuxPaneSummary: Codable, Equatable, Sendable {
    public let windowIndex: Int
    public let paneIndex: Int
    public let panePid: Int32
    public let currentCommand: String
    public let currentPath: String
    public let isDead: Bool

    public init(
        windowIndex: Int,
        paneIndex: Int,
        panePid: Int32,
        currentCommand: String,
        currentPath: String,
        isDead: Bool
    ) {
        self.windowIndex = windowIndex
        self.paneIndex = paneIndex
        self.panePid = panePid
        self.currentCommand = currentCommand
        self.currentPath = currentPath
        self.isDead = isDead
    }
}

public enum CLISessionOwnershipConfidence: String, Codable, Equatable, Sendable {
    case verified
    case unknown
}

public struct CLIOrphanSessionReport: Codable, Equatable, Sendable {
    public let sessionId: String
    public let sessionName: String
    public let socket: String
    public let format: String
    public let role: String
    public let ownershipConfidence: CLISessionOwnershipConfidence
    public let projectId: String?
    public let projectName: String?
    public let projectDirectory: String?
    public let inferredWorkstreamId: String?
    public let workingDirectory: String?
    public let attachedClients: Int
    public let createdAt: Date?
    public let lastActivityAt: Date?
    public let idleDurationSeconds: Int?
    public let panes: [CLITmuxPaneSummary]
    public let resources: CLIWorkstreamResources
    public let git: CLIGitStatus?
    public let closeEvaluation: CLICloseEvaluation

    public init(
        sessionId: String,
        sessionName: String,
        socket: String,
        format: String,
        role: String,
        ownershipConfidence: CLISessionOwnershipConfidence,
        projectId: String?,
        projectName: String?,
        projectDirectory: String?,
        inferredWorkstreamId: String?,
        workingDirectory: String?,
        attachedClients: Int,
        createdAt: Date?,
        lastActivityAt: Date?,
        idleDurationSeconds: Int?,
        panes: [CLITmuxPaneSummary],
        resources: CLIWorkstreamResources,
        git: CLIGitStatus?,
        closeEvaluation: CLICloseEvaluation
    ) {
        self.sessionId = sessionId
        self.sessionName = sessionName
        self.socket = socket
        self.format = format
        self.role = role
        self.ownershipConfidence = ownershipConfidence
        self.projectId = projectId
        self.projectName = projectName
        self.projectDirectory = projectDirectory
        self.inferredWorkstreamId = inferredWorkstreamId
        self.workingDirectory = workingDirectory
        self.attachedClients = attachedClients
        self.createdAt = createdAt
        self.lastActivityAt = lastActivityAt
        self.idleDurationSeconds = idleDurationSeconds
        self.panes = panes
        self.resources = resources
        self.git = git
        self.closeEvaluation = closeEvaluation
    }
}

public struct CLIOrphanWorktreeReport: Codable, Equatable, Sendable {
    public let projectId: String
    public let projectName: String
    public let path: String
    public let branch: String?
    public let isDirty: Bool
    public let hasUnpushedCommits: Bool

    public init(
        projectId: String,
        projectName: String,
        path: String,
        branch: String?,
        isDirty: Bool,
        hasUnpushedCommits: Bool
    ) {
        self.projectId = projectId
        self.projectName = projectName
        self.path = path
        self.branch = branch
        self.isDirty = isDirty
        self.hasUnpushedCommits = hasUnpushedCommits
    }
}

public struct CLIWorkstreamListData: Codable, Equatable, Sendable {
    public let generatedAt: Date
    public let projectFilter: String?
    public let workstreams: [CLIWorkstreamReport]
    public let orphanSessions: [CLIOrphanSessionReport]
    public let orphanWorktrees: [CLIOrphanWorktreeReport]
    public let systemMemory: CLISystemMemoryPressure
    public let macTorn: CLIMacTornStatus?

    public init(
        generatedAt: Date,
        projectFilter: String?,
        workstreams: [CLIWorkstreamReport],
        orphanSessions: [CLIOrphanSessionReport],
        orphanWorktrees: [CLIOrphanWorktreeReport],
        systemMemory: CLISystemMemoryPressure,
        macTorn: CLIMacTornStatus?
    ) {
        self.generatedAt = generatedAt
        self.projectFilter = projectFilter
        self.workstreams = workstreams
        self.orphanSessions = orphanSessions
        self.orphanWorktrees = orphanWorktrees
        self.systemMemory = systemMemory
        self.macTorn = macTorn
    }
}

public struct CLISessionListItem: Codable, Equatable, Sendable {
    public let sessionId: String
    public let sessionName: String
    public let socket: String
    public let isOrphan: Bool
    public let workstreamId: String?
    public let projectId: String?
    public let projectName: String?
    public let role: String
    public let ownershipConfidence: CLISessionOwnershipConfidence
    public let workingDirectory: String?
    public let attachedClients: Int
    public let createdAt: Date?
    public let lastActivityAt: Date?
    public let panes: [CLITmuxPaneSummary]
    public let closeEvaluation: CLICloseEvaluation?

    public init(
        sessionId: String,
        sessionName: String,
        socket: String,
        isOrphan: Bool,
        workstreamId: String?,
        projectId: String?,
        projectName: String?,
        role: String,
        ownershipConfidence: CLISessionOwnershipConfidence,
        workingDirectory: String?,
        attachedClients: Int,
        createdAt: Date?,
        lastActivityAt: Date?,
        panes: [CLITmuxPaneSummary],
        closeEvaluation: CLICloseEvaluation?
    ) {
        self.sessionId = sessionId
        self.sessionName = sessionName
        self.socket = socket
        self.isOrphan = isOrphan
        self.workstreamId = workstreamId
        self.projectId = projectId
        self.projectName = projectName
        self.role = role
        self.ownershipConfidence = ownershipConfidence
        self.workingDirectory = workingDirectory
        self.attachedClients = attachedClients
        self.createdAt = createdAt
        self.lastActivityAt = lastActivityAt
        self.panes = panes
        self.closeEvaluation = closeEvaluation
    }
}

public struct CLISessionsListData: Codable, Equatable, Sendable {
    public let generatedAt: Date
    public let socket: String
    public let orphansOnly: Bool
    public let sessions: [CLISessionListItem]
    public let orphanSessions: [CLIOrphanSessionReport]

    public init(
        generatedAt: Date,
        socket: String,
        orphansOnly: Bool,
        sessions: [CLISessionListItem],
        orphanSessions: [CLIOrphanSessionReport]
    ) {
        self.generatedAt = generatedAt
        self.socket = socket
        self.orphansOnly = orphansOnly
        self.sessions = sessions
        self.orphanSessions = orphanSessions
    }
}

public struct CLISystemMemoryPressure: Codable, Equatable, Sendable {
    public let level: String
    public let totalBytes: UInt64
    public let usedBytes: UInt64?
    public let swapUsedBytes: UInt64?
    public let swapTotalBytes: UInt64?
    public let sampledAt: Date

    public init(
        level: String,
        totalBytes: UInt64,
        usedBytes: UInt64?,
        swapUsedBytes: UInt64?,
        swapTotalBytes: UInt64?,
        sampledAt: Date
    ) {
        self.level = level
        self.totalBytes = totalBytes
        self.usedBytes = usedBytes
        self.swapUsedBytes = swapUsedBytes
        self.swapTotalBytes = swapTotalBytes
        self.sampledAt = sampledAt
    }
}

public struct CLIMacTornStatus: Codable, Equatable, Sendable {
    public let available: Bool
    public let summary: String?
    public let queueDepth: Int?
    public let isHeld: Bool?
    public let sampledAt: Date

    public init(available: Bool, summary: String?, queueDepth: Int?, isHeld: Bool?, sampledAt: Date) {
        self.available = available
        self.summary = summary
        self.queueDepth = queueDepth
        self.isHeld = isHeld
        self.sampledAt = sampledAt
    }
}

public struct CLIResourcesEntry: Codable, Equatable, Sendable {
    public let targetKind: String
    public let targetId: String
    public let label: String
    public let projectName: String?
    public let resources: CLIWorkstreamResources

    public init(
        targetKind: String,
        targetId: String,
        label: String,
        projectName: String?,
        resources: CLIWorkstreamResources
    ) {
        self.targetKind = targetKind
        self.targetId = targetId
        self.label = label
        self.projectName = projectName
        self.resources = resources
    }
}

public struct CLIResourcesData: Codable, Equatable, Sendable {
    public let generatedAt: Date
    public let cpuScale: String
    public let sampleIntervalMs: Int
    public let systemMemory: CLISystemMemoryPressure
    public let macTorn: CLIMacTornStatus?
    public let entries: [CLIResourcesEntry]
    public let unattributedServices: [CLIActiveService]

    public init(
        generatedAt: Date,
        cpuScale: String = "single_core_100",
        sampleIntervalMs: Int,
        systemMemory: CLISystemMemoryPressure,
        macTorn: CLIMacTornStatus?,
        entries: [CLIResourcesEntry],
        unattributedServices: [CLIActiveService]
    ) {
        self.generatedAt = generatedAt
        self.cpuScale = cpuScale
        self.sampleIntervalMs = sampleIntervalMs
        self.systemMemory = systemMemory
        self.macTorn = macTorn
        self.entries = entries
        self.unattributedServices = unattributedServices
    }
}

// MARK: - Close Plan & Execution Result

public struct CLICloseResultData: Codable, Equatable, Sendable {
    public let operationId: String?
    public let targetKind: String
    public let workstreamId: String?
    public let sessionId: String?
    public let dryRun: Bool
    public let decision: CLICloseDecision
    public let reasons: [String]
    public let wouldClose: Bool
    public let closed: Bool
    public let partial: Bool
    public let preservesWorktree: Bool
    public let affectedSessions: [String]
    public let preservedItems: [String]
    public let lingeringPids: [Int32]
    public let acceptedUntrackedExceptions: [String]
    public let revision: String

    public init(
        operationId: String?,
        targetKind: String,
        workstreamId: String?,
        sessionId: String?,
        dryRun: Bool,
        decision: CLICloseDecision,
        reasons: [String],
        wouldClose: Bool,
        closed: Bool,
        partial: Bool,
        preservesWorktree: Bool,
        affectedSessions: [String],
        preservedItems: [String],
        lingeringPids: [Int32] = [],
        acceptedUntrackedExceptions: [String] = [],
        revision: String
    ) {
        self.operationId = operationId
        self.targetKind = targetKind
        self.workstreamId = workstreamId
        self.sessionId = sessionId
        self.dryRun = dryRun
        self.decision = decision
        self.reasons = reasons
        self.wouldClose = wouldClose
        self.closed = closed
        self.partial = partial
        self.preservesWorktree = preservesWorktree
        self.affectedSessions = affectedSessions
        self.preservedItems = preservedItems
        self.lingeringPids = lingeringPids
        self.acceptedUntrackedExceptions = acceptedUntrackedExceptions
        self.revision = revision
    }
}

// MARK: - Messaging & Cooperative Pause

public struct CLIMessageResultData: Codable, Equatable, Sendable {
    public let operationId: String
    public let workstreamId: String
    public let requestId: String
    public let delivered: Bool
    public let duplicate: Bool
    public let deliveryStatus: String
    public let deliveredAt: Date?
    public let targetSession: String?
    public let byteCount: Int

    public init(
        operationId: String,
        workstreamId: String,
        requestId: String,
        delivered: Bool,
        duplicate: Bool,
        deliveryStatus: String,
        deliveredAt: Date?,
        targetSession: String?,
        byteCount: Int
    ) {
        self.operationId = operationId
        self.workstreamId = workstreamId
        self.requestId = requestId
        self.delivered = delivered
        self.duplicate = duplicate
        self.deliveryStatus = deliveryStatus
        self.deliveredAt = deliveredAt
        self.targetSession = targetSession
        self.byteCount = byteCount
    }
}

public struct CLIPauseResultData: Codable, Equatable, Sendable {
    public let operationId: String
    public let workstreamId: String
    public let pause: CLIPauseInfo
    public let deliveryNote: String

    public init(operationId: String, workstreamId: String, pause: CLIPauseInfo, deliveryNote: String) {
        self.operationId = operationId
        self.workstreamId = workstreamId
        self.pause = pause
        self.deliveryNote = deliveryNote
    }
}

public struct CLIOperationRecord: Codable, Equatable, Sendable {
    public let operationId: String
    public let requestId: String?
    public let kind: String
    public let targetId: String
    public let status: String
    public let recordedAt: Date
    public let closeResult: CLICloseResultData?
    public let messageResult: CLIMessageResultData?
    public let pauseResult: CLIPauseResultData?
    public let error: CLIErrorPayload?

    public init(
        operationId: String,
        requestId: String?,
        kind: String,
        targetId: String,
        status: String,
        recordedAt: Date,
        closeResult: CLICloseResultData? = nil,
        messageResult: CLIMessageResultData? = nil,
        pauseResult: CLIPauseResultData? = nil,
        error: CLIErrorPayload? = nil
    ) {
        self.operationId = operationId
        self.requestId = requestId
        self.kind = kind
        self.targetId = targetId
        self.status = status
        self.recordedAt = recordedAt
        self.closeResult = closeResult
        self.messageResult = messageResult
        self.pauseResult = pauseResult
        self.error = error
    }
}

// MARK: - Watch Streaming Events (JSONL)

public struct CLIWatchEvent: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let sequence: UInt64
    public let eventId: String
    public let timestamp: Date
    public let type: String
    public let workstreamId: String?
    public let sessionId: String?
    public let snapshot: CLIWorkstreamListData?
    public let workstream: CLIWorkstreamReport?
    public let orphanSession: CLIOrphanSessionReport?
    public let reason: String?

    public init(
        schemaVersion: Int = CLISchema.schemaVersion,
        sequence: UInt64,
        eventId: String = UUID().uuidString.lowercased(),
        timestamp: Date = Date(),
        type: String,
        workstreamId: String? = nil,
        sessionId: String? = nil,
        snapshot: CLIWorkstreamListData? = nil,
        workstream: CLIWorkstreamReport? = nil,
        orphanSession: CLIOrphanSessionReport? = nil,
        reason: String? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.sequence = sequence
        self.eventId = eventId
        self.timestamp = timestamp
        self.type = type
        self.workstreamId = workstreamId
        self.sessionId = sessionId
        self.snapshot = snapshot
        self.workstream = workstream
        self.orphanSession = orphanSession
        self.reason = reason
    }
}

// MARK: - RPC Wire Request / Response

public struct CLIAgentBrowserData: Codable, Equatable, Sendable {
    public enum Status: String, Codable, Sendable {
        case created, reused, starting
    }

    public let status: Status
    public let browserKey: String?
    public let tabId: Int?
}

public enum CLIRPCMethod: String, Codable, Sendable {
    case agentBrowserOpen = "agent-browser.open"
    case doctor
    case projectList = "project.list"
    case workstreamList = "workstream.list"
    case workstreamStatus = "workstream.status"
    case workstreamClose = "workstream.close"
    case workstreamMessage = "workstream.message"
    case workstreamPause = "workstream.pause"
    case workstreamResume = "workstream.resume"
    case resources
    case sessionsList = "sessions.list"
    case sessionsClose = "sessions.close"
    case watch
    case operationStatus = "operation.status"
}

public struct CLIRPCRequest: Codable, Sendable {
    public let method: CLIRPCMethod
    public let caller: CLICallerContext
    public let projectFilter: String?
    public let target: String?
    public let includeOrphans: Bool?
    public let orphansOnly: Bool?
    public let ifIdle: Bool?
    public let keepWorktree: Bool?
    public let dryRun: Bool?
    public let expectRevision: String?
    public let allowUntracked: [String]?
    public let requestId: String?
    public let messageText: String?
    public let pauseMode: String?
    public let reason: String?
    public let sampleMs: Int?
    public let sinceSequence: UInt64?

    public init(
        method: CLIRPCMethod,
        caller: CLICallerContext,
        projectFilter: String? = nil,
        target: String? = nil,
        includeOrphans: Bool? = nil,
        orphansOnly: Bool? = nil,
        ifIdle: Bool? = nil,
        keepWorktree: Bool? = nil,
        dryRun: Bool? = nil,
        expectRevision: String? = nil,
        allowUntracked: [String]? = nil,
        requestId: String? = nil,
        messageText: String? = nil,
        pauseMode: String? = nil,
        reason: String? = nil,
        sampleMs: Int? = nil,
        sinceSequence: UInt64? = nil
    ) {
        self.method = method
        self.caller = caller
        self.projectFilter = projectFilter
        self.target = target
        self.includeOrphans = includeOrphans
        self.orphansOnly = orphansOnly
        self.ifIdle = ifIdle
        self.keepWorktree = keepWorktree
        self.dryRun = dryRun
        self.expectRevision = expectRevision
        self.allowUntracked = allowUntracked
        self.requestId = requestId
        self.messageText = messageText
        self.pauseMode = pauseMode
        self.reason = reason
        self.sampleMs = sampleMs
        self.sinceSequence = sinceSequence
    }
}

public struct CLIRPCResponse: Codable, Sendable {
    public let schemaVersion: Int
    public let ok: Bool
    public let exitCode: Int32
    public let warnings: [CLIWarning]
    public let error: CLIErrorPayload?
    public let agentBrowser: CLIAgentBrowserData?
    public let doctor: CLIDoctorData?
    public let projectList: CLIProjectListData?
    public let workstreamList: CLIWorkstreamListData?
    public let workstreamStatus: CLIWorkstreamReport?
    public let resources: CLIResourcesData?
    public let sessionsList: CLISessionsListData?
    public let closeResult: CLICloseResultData?
    public let messageResult: CLIMessageResultData?
    public let pauseResult: CLIPauseResultData?
    public let operationRecord: CLIOperationRecord?

    public init(
        schemaVersion: Int = CLISchema.schemaVersion,
        ok: Bool,
        exitCode: CLIExitCode,
        warnings: [CLIWarning] = [],
        error: CLIErrorPayload? = nil,
        agentBrowser: CLIAgentBrowserData? = nil,
        doctor: CLIDoctorData? = nil,
        projectList: CLIProjectListData? = nil,
        workstreamList: CLIWorkstreamListData? = nil,
        workstreamStatus: CLIWorkstreamReport? = nil,
        resources: CLIResourcesData? = nil,
        sessionsList: CLISessionsListData? = nil,
        closeResult: CLICloseResultData? = nil,
        messageResult: CLIMessageResultData? = nil,
        pauseResult: CLIPauseResultData? = nil,
        operationRecord: CLIOperationRecord? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.ok = ok
        self.exitCode = exitCode.rawValue
        self.warnings = warnings
        self.error = error
        self.agentBrowser = agentBrowser
        self.doctor = doctor
        self.projectList = projectList
        self.workstreamList = workstreamList
        self.workstreamStatus = workstreamStatus
        self.resources = resources
        self.sessionsList = sessionsList
        self.closeResult = closeResult
        self.messageResult = messageResult
        self.pauseResult = pauseResult
        self.operationRecord = operationRecord
    }
}

public enum CLIJSONCoding {
    public static func makeEncoder(prettyPrinted: Bool = false) -> JSONEncoder {
        let encoder = JSONEncoder()
        var formatting: JSONEncoder.OutputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        if prettyPrinted {
            formatting.insert(.prettyPrinted)
        }
        encoder.outputFormatting = formatting
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            let formatter = ISO8601DateFormatter()
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            try container.encode(formatter.string(from: date))
        }
        return encoder
    }

    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let str = try container.decode(String.self)
            let withFrac = ISO8601DateFormatter()
            withFrac.timeZone = TimeZone(secondsFromGMT: 0)
            withFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = withFrac.date(from: str) { return d }
            let basic = ISO8601DateFormatter()
            basic.timeZone = TimeZone(secondsFromGMT: 0)
            basic.formatOptions = [.withInternetDateTime]
            if let d = basic.date(from: str) { return d }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid ISO8601 date: \(str)")
        }
        return decoder
    }
}
