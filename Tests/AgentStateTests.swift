// ABOUTME: Tests for AgentState enum and AgentStateSnapshot Codable round-trip.

@testable import Dockyard
import XCTest

final class AgentStateTests: XCTestCase {
    func testAgentStateRawValues() {
        XCTAssertEqual(AgentState.working.rawValue, "working")
        XCTAssertEqual(AgentState.waiting.rawValue, "waiting")
        XCTAssertEqual(AgentState.idle.rawValue, "idle")
    }

    func testSnapshotRoundTrip() throws {
        let snapshot = AgentStateSnapshot(
            state: .working,
            updatedAt: Date(timeIntervalSince1970: 1_715_961_131),
            pid: 48211
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(AgentStateSnapshot.self, from: data)

        XCTAssertEqual(decoded.state, .working)
        XCTAssertEqual(decoded.pid, 48211)
        XCTAssertFalse(decoded.chromeActive)
        XCTAssertEqual(decoded.updatedAt.timeIntervalSince1970, 1_715_961_131, accuracy: 0.001)
    }

    func testFileURLContainsLowercaseUUID() throws {
        let id = try XCTUnwrap(UUID(uuidString: "AABBCCDD-1122-3344-5566-778899AABBCC"))
        let url = AgentStateFiles.fileURL(for: id)
        XCTAssertTrue(url.path.hasSuffix("agent-state/aabbccdd-1122-3344-5566-778899aabbcc.json"))
    }

    func testSnapshotDecodesLegacyStateFileWithoutChromeActivity() throws {
        let data = Data("{\"pid\":48211,\"state\":\"working\",\"updatedAt\":\"2024-05-17T12:05:31Z\"}".utf8)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let snapshot = try decoder.decode(AgentStateSnapshot.self, from: data)

        XCTAssertFalse(snapshot.chromeActive)
        XCTAssertNil(snapshot.reason)
    }

    func testSnapshotReasonRoundTrip() throws {
        let snapshot = AgentStateSnapshot(
            state: .idle,
            updatedAt: Date(timeIntervalSince1970: 1_715_961_131),
            pid: 48211,
            chromeActive: false,
            reason: AgentStateReason.userCanceled
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(AgentStateSnapshot.self, from: data)

        XCTAssertEqual(decoded.reason, AgentStateReason.userCanceled)
    }

    func testHookMetadataParsesStopAndNotificationPayloads() {
        let canceled = AgentStateHookMetadata.parse(
            data: Data(#"{"terminationReason":"USER_CANCELED","fullyIdle":true}"#.utf8),
            requestedState: .idle
        )
        XCTAssertEqual(canceled.reason, AgentStateReason.userCanceled)
        XCTAssertTrue(canceled.shouldRemoveSubagents)
        XCTAssertFalse(canceled.shouldSkipStateUpdate)

        let errorStop = AgentStateHookMetadata.parse(
            data: Data(#"{"terminationReason":"ERROR","fullyIdle":false}"#.utf8),
            requestedState: .idle
        )
        XCTAssertEqual(errorStop.reason, AgentStateReason.error)
        XCTAssertFalse(errorStop.shouldRemoveSubagents)

        let normalStop = AgentStateHookMetadata.parse(
            data: Data(#"{"terminationReason":"NO_TOOL_CALL","fullyIdle":true}"#.utf8),
            requestedState: .idle
        )
        XCTAssertNil(normalStop.reason)
        XCTAssertEqual(normalStop.effectiveState, .idle)
        XCTAssertTrue(normalStop.shouldRemoveSubagents)

        let backgroundTasksRunningStop = AgentStateHookMetadata.parse(
            data: Data(#"{"terminationReason":"NO_TOOL_CALL","fullyIdle":false}"#.utf8),
            requestedState: .idle
        )
        XCTAssertNil(backgroundTasksRunningStop.reason)
        XCTAssertEqual(backgroundTasksRunningStop.effectiveState, .working)
        XCTAssertFalse(backgroundTasksRunningStop.shouldRemoveSubagents)
        XCTAssertFalse(backgroundTasksRunningStop.shouldSkipStateUpdate)

        let permission = AgentStateHookMetadata.parse(
            data: Data(#"{"notification_type":"permission_prompt"}"#.utf8),
            requestedState: .waiting
        )
        XCTAssertEqual(permission.reason, AgentStateReason.permissionPrompt)
        XCTAssertFalse(permission.shouldSkipStateUpdate)

        let authSuccess = AgentStateHookMetadata.parse(
            data: Data(#"{"notification_type":"auth_success"}"#.utf8),
            requestedState: .waiting
        )
        XCTAssertEqual(authSuccess.reason, AgentStateReason.authSuccess)
        XCTAssertTrue(authSuccess.shouldSkipStateUpdate)
    }

    func testAgentStateFileAtByteCeilingLoads() throws {
        let directory = temporaryStateDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("state.json")
        let snapshot = makeAgentStateSnapshot()
        var data = try encodedAgentStateSnapshot(snapshot)
        XCTAssertLessThan(data.count, AgentStateFiles.maximumSnapshotBytes)
        data.append(Data(repeating: 0x20, count: AgentStateFiles.maximumSnapshotBytes - data.count))
        try data.write(to: file)

        XCTAssertEqual(AgentStateFiles.load(from: file), snapshot)
        XCTAssertEqual(data.count, AgentStateFiles.maximumSnapshotBytes)
    }

    func testAgentStateFileRejectsOversizedPayloadWithoutModifyingIt() throws {
        let directory = temporaryStateDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("state.json")
        var data = try encodedAgentStateSnapshot(makeAgentStateSnapshot())
        data.append(Data(repeating: 0x20, count: AgentStateFiles.maximumSnapshotBytes - data.count + 1))
        try data.write(to: file)

        XCTAssertNil(AgentStateFiles.load(from: file))
        XCTAssertEqual(try Data(contentsOf: file), data)
    }

    func testAgentStateFileRejectsSymbolicLinkAndNonRegularCandidates() throws {
        let directory = temporaryStateDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let target = directory.appendingPathComponent("target.json")
        let link = directory.appendingPathComponent("state.json")
        try encodedAgentStateSnapshot(makeAgentStateSnapshot()).write(to: target)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        XCTAssertNil(AgentStateFiles.load(from: link))
        XCTAssertNil(AgentStateFiles.load(from: directory))
    }

    func testAgentStateFileRejectsMalformedPayloadWithoutModifyingIt() throws {
        let directory = temporaryStateDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("state.json")
        let data = Data("{not-json".utf8)
        try data.write(to: file)

        XCTAssertNil(AgentStateFiles.load(from: file))
        XCTAssertEqual(try Data(contentsOf: file), data)
    }

    func testSubagentHookInputDecodesOnlyBoundedLifecycleFields() {
        let data = Data(#"{"hook_event_name":"SubagentStart","agent_id":"agent-123","agent_type":"Explore","last_assistant_message":"ignored"}"#.utf8)

        XCTAssertEqual(
            AgentSubagentHookInput.decodeValidated(from: data),
            AgentSubagentHookInput(agentID: "agent-123", agentType: "Explore")
        )
        XCTAssertNil(AgentSubagentHookInput.decodeValidated(from: Data()))
        XCTAssertNil(AgentSubagentHookInput.decodeValidated(from: Data(repeating: 0x61, count: AgentSubagentHookInput.maximumInputBytes + 1)))
        XCTAssertNil(AgentSubagentHookInput.decodeValidated(
            from: Data(#"{"agent_id":"agent\n123","agent_type":"Explore"}"#.utf8)
        ))
    }

    func testSubagentHookInputDecodesAgyInvokeSubagentPayload() {
        let payload = Data("""
        {
          "toolCall": {
            "id": "call-1",
            "name": "invoke_subagent",
            "args": {
              "Subagents": [
                {
                  "Role": "Codebase Researcher",
                  "TypeName": "research",
                  "Prompt": "Explore the codebase",
                  "Model": "flash"
                },
                {
                  "TypeName": "tester",
                  "Prompt": "Run tests"
                }
              ]
            }
          }
        }
        """.utf8)

        let items = AgentSubagentHookInput.decodeAllValidated(from: payload)
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].agentType, "Codebase Researcher")
        XCTAssertEqual(items[0].agentID, "call-1-1")
        XCTAssertEqual(items[1].agentType, "tester")
        XCTAssertEqual(items[1].agentID, "call-1-2")

        XCTAssertEqual(AgentSubagentHookInput.decodeValidated(from: payload), items[0])
    }

    func testSubagentHookInputDecodesSingleObjectAgyInvokeSubagentPayload() {
        let payloadWithResult = Data("""
        {
          "toolCall": {
            "id": "toolu_01",
            "name": "invoke_subagent",
            "args": {
              "Role": "Database Debugger",
              "TypeName": "research",
              "Prompt": "Investigate query plan"
            }
          },
          "result": {"conversationId": "12345678-1234-1234-1234-1234567890ab"}
        }
        """.utf8)

        let itemsWithResult = AgentSubagentHookInput.decodeAllValidated(from: payloadWithResult)
        XCTAssertEqual(itemsWithResult.count, 1)
        XCTAssertEqual(itemsWithResult[0].agentType, "Database Debugger")
        XCTAssertEqual(itemsWithResult[0].agentID, "12345678-1234-1234-1234-1234567890ab")

        // Real agy PostToolUse omits `result`; distinct toolCall.id keeps parallel subagents distinct.
        let payloadWithoutResult = Data("""
        {
          "toolCall": {
            "id": "toolu_02",
            "name": "invoke_subagent",
            "args": {
              "Role": "Codebase Researcher",
              "TypeName": "research",
              "Prompt": "Inspect hook lifecycle"
            }
          }
        }
        """.utf8)

        let itemsWithoutResult = AgentSubagentHookInput.decodeAllValidated(from: payloadWithoutResult)
        XCTAssertEqual(itemsWithoutResult.count, 1)
        XCTAssertEqual(itemsWithoutResult[0].agentType, "Codebase Researcher")
        XCTAssertEqual(itemsWithoutResult[0].agentID, "toolu_02")
    }

    func testSubagentHookInputDecodesReturnedConversationIDsFromResult() {
        let jsonResultPayload = Data("""
        {
          "toolCall": {
            "name": "invoke_subagent",
            "args": {
              "Subagents": [
                {
                  "Role": "Codebase Researcher",
                  "TypeName": "research"
                },
                {
                  "TypeName": "tester"
                }
              ]
            }
          },
          "result": "[{\\"conversationId\\": \\"11111111-2222-3333-4444-555555555555\\"}, {\\"conversationId\\": \\"66666666-7777-8888-9999-000000000000\\"}]"
        }
        """.utf8)

        let jsonItems = AgentSubagentHookInput.decodeAllValidated(from: jsonResultPayload)
        XCTAssertEqual(jsonItems.count, 2)
        XCTAssertEqual(jsonItems[0].agentID, "11111111-2222-3333-4444-555555555555")
        XCTAssertEqual(jsonItems[0].agentType, "Codebase Researcher")
        XCTAssertEqual(jsonItems[1].agentID, "66666666-7777-8888-9999-000000000000")
        XCTAssertEqual(jsonItems[1].agentType, "tester")

        let textResultPayload = Data("""
        {
          "toolCall": {
            "name": "invoke_subagent",
            "args": {
              "Subagents": [
                {
                  "Role": "Explorer",
                  "TypeName": "explore"
                }
              ]
            }
          },
          "result": "Subagent spawned successfully with conversation ID: aabbccdd-1122-3344-5566-778899aabbcc"
        }
        """.utf8)

        let textItems = AgentSubagentHookInput.decodeAllValidated(from: textResultPayload)
        XCTAssertEqual(textItems.count, 1)
        XCTAssertEqual(textItems[0].agentID, "aabbccdd-1122-3344-5566-778899aabbcc")
        XCTAssertEqual(textItems[0].agentType, "Explorer")
    }

    func testSubagentHookInputReturnsEmptyOnError() {
        let errorPayload = Data("""
        {
          "toolCall": {
            "name": "invoke_subagent",
            "args": {
              "Subagents": [
                {
                  "TypeName": "research"
                }
              ]
            }
          },
          "error": "failed to launch subagent: invalid argument"
        }
        """.utf8)

        let items = AgentSubagentHookInput.decodeAllValidated(from: errorPayload)
        XCTAssertTrue(items.isEmpty)
    }

    func testSubagentHookInputDecodesAgyManageSubagentsPayload() {
        let killAllPayload = Data("""
        {
          "toolCall": {
            "name": "manage_subagents",
            "args": {
              "Action": "kill_all"
            }
          }
        }
        """.utf8)

        let killAllItems = AgentSubagentHookInput.decodeAllValidated(from: killAllPayload)
        XCTAssertEqual(killAllItems.count, 1)
        XCTAssertEqual(killAllItems[0].agentID, "*")

        let killPayload = Data("""
        {
          "toolCall": {
            "name": "manage_subagents",
            "args": {
              "Action": "kill",
              "ConversationIds": ["subagent-1", "subagent-2"]
            }
          }
        }
        """.utf8)

        let killItems = AgentSubagentHookInput.decodeAllValidated(from: killPayload)
        XCTAssertEqual(killItems.count, 2)
        XCTAssertEqual(killItems[0].agentID, "subagent-1")
        XCTAssertEqual(killItems[1].agentID, "subagent-2")
    }

    func testSubagentFileNameDoesNotExposeUntrustedAgentIDAsAPath() throws {
        let workstreamID = try XCTUnwrap(UUID(uuidString: "AABBCCDD-1122-3344-5566-778899AABBCC"))
        let directory = URL(fileURLWithPath: "/tmp/agent-state", isDirectory: true)
        let url = try XCTUnwrap(AgentSubagentFiles.fileURL(
            for: workstreamID,
            agentID: "agent/../../outside",
            directoryURL: directory
        ))

        XCTAssertEqual(url.deletingLastPathComponent(), directory)
        XCTAssertFalse(url.lastPathComponent.contains("/"))
        XCTAssertTrue(url.lastPathComponent.hasPrefix("aabbccdd-1122-3344-5566-778899aabbcc--"))
        XCTAssertTrue(url.lastPathComponent.hasSuffix(".subagent.json"))
    }

    func testSubagentFilesUpdateIndependentlyAndCleanupIsWorkstreamScoped() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("dockyard-subagent-file-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let firstWorkstream = UUID()
        let secondWorkstream = UUID()
        let first = AgentSubagentSnapshot(
            workstreamID: firstWorkstream,
            agentID: "agent-one",
            agentType: "Explore",
            updatedAt: Date(timeIntervalSince1970: 1_800_000_000),
            pid: 101
        )
        let second = AgentSubagentSnapshot(
            workstreamID: secondWorkstream,
            agentID: "agent-two",
            agentType: "Plan",
            updatedAt: Date(timeIntervalSince1970: 1_800_000_001),
            pid: 102
        )

        try AgentSubagentFiles.write(first, directoryURL: directory)
        try AgentSubagentFiles.write(second, directoryURL: directory)
        let firstURL = try XCTUnwrap(AgentSubagentFiles.fileURL(
            for: firstWorkstream,
            agentID: first.agentID,
            directoryURL: directory
        ))
        XCTAssertEqual(AgentSubagentFiles.load(from: firstURL), first)

        AgentSubagentFiles.removeAll(for: firstWorkstream, directoryURL: directory)

        XCTAssertFalse(FileManager.default.fileExists(atPath: firstURL.path))
        let secondURL = try XCTUnwrap(AgentSubagentFiles.fileURL(
            for: secondWorkstream,
            agentID: second.agentID,
            directoryURL: directory
        ))
        XCTAssertTrue(FileManager.default.fileExists(atPath: secondURL.path))
    }

    func testSubagentSnapshotAtNoncanonicalFilenameIsIgnored() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("dockyard-subagent-canonical-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let snapshot = AgentSubagentSnapshot(
            workstreamID: UUID(),
            agentID: "agent-one",
            agentType: "Explore",
            updatedAt: Date(),
            pid: Int32(getpid())
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let spoofedURL = directory.appendingPathComponent("spoofed.subagent.json")
        try encoder.encode(snapshot).write(to: spoofedURL)

        XCTAssertNil(AgentSubagentFiles.load(from: spoofedURL))
    }

    func testSubagentSnapshotRejectsOversizedPayloadWithoutModifyingIt() throws {
        let directory = temporaryStateDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let snapshot = AgentSubagentSnapshot(
            workstreamID: UUID(),
            agentID: "agent-one",
            agentType: "Explore",
            updatedAt: Date(timeIntervalSince1970: 1_800_000_000),
            pid: Int32(getpid())
        )
        let file = try XCTUnwrap(AgentSubagentFiles.fileURL(
            for: snapshot.workstreamID,
            agentID: snapshot.agentID,
            directoryURL: directory
        ))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var data = try encoder.encode(snapshot)
        data.append(Data(repeating: 0x20, count: AgentStateFiles.maximumSnapshotBytes - data.count + 1))
        try data.write(to: file)

        XCTAssertNil(AgentSubagentFiles.load(from: file))
        XCTAssertEqual(try Data(contentsOf: file), data)
    }

    private func temporaryStateDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("dockyard-agent-state-read-tests-\(UUID().uuidString)")
    }

    private func makeAgentStateSnapshot() -> AgentStateSnapshot {
        AgentStateSnapshot(
            state: .working,
            updatedAt: Date(timeIntervalSince1970: 1_800_000_000),
            pid: Int32(getpid()),
            chromeActive: true
        )
    }

    private func encodedAgentStateSnapshot(_ snapshot: AgentStateSnapshot) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(snapshot)
    }
}

final class AgentHookActionTests: XCTestCase {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let workstream = UUID()
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    private func receive(
        _ json: String, state: AgentState? = nil, event: AgentSubagentEvent? = nil,
        codex: Bool = false, offset: TimeInterval = 0
    ) throws {
        let action = AgentHookAction.resolve(
            data: Data(json.utf8), requestedState: state, subagentEvent: event, codexSubagent: codex
        )
        try action.apply(for: workstream, pid: getpid(), now: now.addingTimeInterval(offset), directoryURL: directory)
    }

    private func child(_ id: String) throws -> AgentSubagentSnapshot? {
        let url = try XCTUnwrap(AgentSubagentFiles.fileURL(for: workstream, agentID: id, directoryURL: directory))
        return AgentSubagentFiles.load(from: url)
    }

    private var parent: AgentStateSnapshot? {
        AgentStateFiles.load(from: AgentStateFiles.fileURL(for: workstream, directoryURL: directory))
    }

    func testLargestValidSubagentIdentifierSurvivesItsLifecycle() throws {
        let id = String(repeating: "x", count: AgentSubagentHookInput.maximumFieldBytes)
        let input = AgentSubagentHookInput(agentID: id, agentType: "worker")
        try AgentHookAction.start([input], .codex).apply(for: workstream, pid: getpid(), now: now, directoryURL: directory)
        XCTAssertEqual(try child(id)?.activity, .started)
        try AgentHookAction.update(id, .working).apply(for: workstream, pid: getpid(), now: now.addingTimeInterval(1), directoryURL: directory)
        XCTAssertEqual(try child(id)?.activity, .working)
        try AgentHookAction.stop([id]).apply(for: workstream, pid: getpid(), directoryURL: directory)
        XCTAssertNil(try child(id))
    }

    func testCodexChildHooksDoNotChangeWaitingParentOrPersistContent() throws {
        try receive(#"{"hook_event_name":"PermissionRequest"}"#, state: .waiting)
        let waiting = try XCTUnwrap(parent)
        let start = #"{"hook_event_name":"SubagentStart","session_id":"root","turn_id":"turn","agent_id":"one","agent_type":"worker","transcript_path":"private-path"}"#
        try receive(start, event: .start, codex: true)
        try receive(start, event: .start, codex: true)
        XCTAssertEqual(try child("one")?.source, .codex)
        XCTAssertEqual(try child("one")?.activity, .started)
        try receive(#"{"hook_event_name":"PermissionRequest","agent_id":"one","tool_input":{"command":"secret"}}"#, state: .waiting, offset: 1)
        XCTAssertEqual(try child("one")?.activity, .requestedApproval)
        try receive(#"{"hook_event_name":"UserPromptSubmit","agent_id":"one","prompt":"secret"}"#, state: .working, offset: 2)
        let resumed = try XCTUnwrap(child("one"))
        XCTAssertEqual(resumed.activity, .working)
        XCTAssertEqual(resumed.updatedAt, now.addingTimeInterval(2))
        XCTAssertEqual(resumed.agentType, "worker")
        XCTAssertEqual(parent, waiting)

        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter(AgentSubagentFiles.isSubagentFile)
        XCTAssertEqual(files.count, 1)
        let raw = try String(contentsOf: XCTUnwrap(files.first), encoding: .utf8)
        for field in ["secret", "private-path", "prompt", "session_id", "transcript", "turn_id", "tool_input"] {
            XCTAssertFalse(raw.contains(field))
        }

        let stop = #"{"hook_event_name":"SubagentStop","agent_id":"one","agent_type":"worker","last_assistant_message":"secret"}"#
        try receive(stop, event: .stop, codex: true, offset: 3)
        try receive(stop, event: .stop, codex: true, offset: 4)
        try receive(#"{"hook_event_name":"PermissionRequest","agent_id":"one"}"#, state: .waiting, offset: 5)
        XCTAssertNil(try child("one"))
        XCTAssertEqual(parent, waiting)
    }

    func testClaudeParallelChildrenHaveIndependentRequestsAndCleanup() throws {
        try receive(#"{"hook_event_name":"UserPromptSubmit","agent_type":"custom-main"}"#, state: .working)
        let working = try XCTUnwrap(parent)
        for id in ["first", "second"] {
            try receive(#"{"hook_event_name":"SubagentStart","agent_id":"\#(id)","agent_type":"Explore"}"#, event: .start)
        }
        try receive(#"{"hook_event_name":"Notification","notification_type":"elicitation_dialog","agent_id":"first"}"#, state: .waiting, offset: 1)
        try receive(#"{"hook_event_name":"Notification","notification_type":"auth_success","agent_id":"first"}"#, state: .waiting, offset: 2)
        XCTAssertEqual(try child("first")?.activity, .requestedInput)
        XCTAssertEqual(try child("second")?.activity, .started)
        XCTAssertEqual(try child("second")?.source, .claude)
        try receive(#"{"hook_event_name":"SubagentStop","agent_id":"first"}"#, event: .stop)
        XCTAssertNil(try child("first"))
        XCTAssertNotNil(try child("second"))
        XCTAssertEqual(parent, working)
        try receive(#"{"hook_event_name":"Stop"}"#, state: .idle, offset: 3)
        XCTAssertNil(try child("second"))
        XCTAssertEqual(parent?.state, .idle)
    }

    func testAntigravityChildStopAndListNeverClearSiblingsOrWaitingParent() throws {
        try receive(#"{"rootConversationId":"root","conversationId":"root"}"#, state: .waiting)
        let waiting = try XCTUnwrap(parent)
        let invoke = #"{"toolCall":{"name":"invoke_subagent","args":{"Subagents":[{"Role":"Read","conversationId":"a"},{"Role":"Read","conversationId":"b"}]}}}"#
        try receive(invoke, event: .start)
        try receive(invoke, state: .working) // The wildcard PostToolUse hook also fires.
        XCTAssertEqual(try child("a")?.activity, .invoked)
        XCTAssertEqual(try child("a")?.source, .agy)
        try receive(#"{"rootConversationId":"root","conversationId":"a","hookEventName":"PreToolUse","toolCall":{"name":"ask_question"}}"#, state: .waiting)
        XCTAssertEqual(try child("a")?.activity, .requestedInput)
        try receive(#"{"rootConversationId":"root","conversationId":"a","hookEventName":"PostInvocation"}"#, state: .working)
        XCTAssertEqual(try child("a")?.activity, .working)
        try receive(#"{"rootConversationId":"root","conversationId":"a","fullyIdle":false}"#, state: .idle)
        XCTAssertNotNil(try child("a"))
        try receive(#"{"rootConversationId":"root","conversationId":"a","fullyIdle":true}"#, state: .idle)
        XCTAssertNil(try child("a"))
        try receive(#"{"toolCall":{"name":"manage_subagents","args":{"Action":"list","ConversationIds":["b"]}}}"#, event: .stop)
        try receive(#"{"toolCall":{"name":"manage_subagents","args":{"Action":"kill","ConversationIds":["b"]}},"error":"failed"}"#, event: .stop)
        try receive(#"{"rootConversationId":"root","conversationId":"a","toolCall":{"name":"manage_subagents","args":{"Action":"kill_all"}}}"#, event: .stop)
        XCTAssertNotNil(try child("b"))
        XCTAssertEqual(parent, waiting)
        try receive(#"{"fullyIdle":false}"#, state: .idle)
        XCTAssertEqual(parent?.state, .working)
        XCTAssertNotNil(try child("b"))
        try receive(#"{"fullyIdle":true}"#, state: .idle)
        XCTAssertNil(try child("b"))
        XCTAssertEqual(parent?.state, .idle)
    }

    func testAntigravityKillAndKillAllStayWithinTheWorkstream() throws {
        let sibling = UUID()
        let invoke = #"{"toolCall":{"name":"invoke_subagent","args":{"Subagents":[{"Role":"Read","conversationId":"a"},{"Role":"Read","conversationId":"b"}]}}}"#
        try receive(invoke, event: .start)
        try AgentHookAction.resolve(data: Data(invoke.utf8), requestedState: nil, subagentEvent: .start)
            .apply(for: sibling, pid: getpid(), directoryURL: directory)

        try receive(#"{"toolCall":{"name":"manage_subagents","args":{"Action":"kill","ConversationIds":["a"]}}}"#, event: .stop)
        XCTAssertNil(try child("a"))
        XCTAssertNotNil(try child("b"))
        try receive(#"{"toolCall":{"name":"manage_subagents","args":{"Action":"kill_all"}}}"#, event: .stop)
        XCTAssertNil(try child("b"))
        XCTAssertNil(parent)
        let siblingFile = try XCTUnwrap(AgentSubagentFiles.fileURL(for: sibling, agentID: "b", directoryURL: directory))
        XCTAssertNotNil(AgentSubagentFiles.load(from: siblingFile))
    }

    func testStaleActivityAndStopsFromAnotherProcessCannotOverwriteChild() throws {
        try receive(#"{"hook_event_name":"SubagentStart","agent_id":"one","agent_type":"Explore"}"#, event: .start)
        let original = try XCTUnwrap(child("one"))
        try receive(#"{"hook_event_name":"PermissionRequest","agent_id":"one"}"#, state: .waiting, offset: -2)
        for action in [AgentHookAction.update("one", .working), .stop(["one"])] {
            try action.apply(for: workstream, pid: getpid() + 1, now: now.addingTimeInterval(1), directoryURL: directory)
        }
        XCTAssertEqual(try child("one"), original)
    }

    private func applyConcurrently(_ actions: [(action: AgentHookAction, pid: Int32, offset: TimeInterval)]) {
        let id = workstream
        let stateDirectory = directory
        let timestamp = now
        DispatchQueue.concurrentPerform(iterations: actions.count) { index in
            let (action, pid, offset) = actions[index]
            do {
                try action.apply(for: id, pid: pid, now: timestamp.addingTimeInterval(offset), directoryURL: stateDirectory)
            } catch {
                XCTFail("Concurrent hook failed: \(error)")
            }
        }
    }

    func testConcurrentActivityCannotResurrectStoppedChild() throws {
        for stop in [AgentHookAction.stop(["one"]), .stopAll] {
            for _ in 0 ..< 16 {
                try receive(#"{"hook_event_name":"SubagentStart","agent_id":"one","agent_type":"Explore"}"#, event: .start)
                applyConcurrently([(.update("one", .requestedApproval), getpid(), 1), (stop, getpid(), 1)])
                XCTAssertNil(try child("one"))
            }
        }
        XCTAssertNil(parent)
    }

    func testConcurrentActivityKeepsTheNewestEvent() throws {
        for _ in 0 ..< 16 {
            try receive(#"{"hook_event_name":"SubagentStart","agent_id":"one","agent_type":"Explore"}"#, event: .start)
            applyConcurrently([
                (.update("one", .requestedApproval), getpid(), 1),
                (.update("one", .working), getpid(), 2),
            ])
            let latest = try XCTUnwrap(child("one"))
            XCTAssertEqual(latest.activity, .working)
            XCTAssertEqual(latest.updatedAt, now.addingTimeInterval(2))
        }
    }

    func testConcurrentOldHooksCannotReplaceOrRemoveANewProcess() throws {
        let replacement = AgentSubagentHookInput(agentID: "one", agentType: "Plan")
        for oldHook in [AgentHookAction.update("one", .requestedApproval), .stop(["one"])] {
            for _ in 0 ..< 16 {
                try receive(#"{"hook_event_name":"SubagentStart","agent_id":"one","agent_type":"Explore"}"#, event: .start)
                applyConcurrently([(oldHook, getpid(), 1), (.start([replacement], .codex), getpid() + 1, 2)])
                let latest = try XCTUnwrap(child("one"))
                XCTAssertEqual(latest.pid, getpid() + 1)
                XCTAssertEqual(latest.activity, .started)
            }
        }
    }

    func testMalformedOrUnidentifiedHooksCannotCreateOrClearAgentState() throws {
        try receive(#"{"hook_event_name":"SubagentStart","agent_id":"known","agent_type":"Plan"}"#, event: .start)
        for payload in [
            "", "{", #"{"hook_event_name":"UserPromptSubmit","agent_id":"new","agent_type":"X"}"#,
            #"{"hook_event_name":"SubagentStart","agent_id":"*","agent_type":"X"}"#,
            #"{"hook_event_name":"SubagentStart","session_id":"parent","agent_id":"parent","agent_type":"X"}"#,
            #"{"hook_event_name":"SubagentStart","agent_id":"new","agent_type":"  "}"#,
            #"{"toolCall":{"name":"invoke_subagent","args":{"Role":"Research"}}}"#,
            #"{"toolCall":{"name":"invoke_subagent","args":{"Role":"Research"}},"result":"unrelated 11111111-2222-3333-4444-555555555555"}"#,
        ] {
            XCTAssertEqual(AgentHookAction.resolve(data: Data(payload.utf8), requestedState: nil, subagentEvent: .start), .ignore)
        }
        for payload in [
            "{", #"{"hook_event_name":"SubagentStop"}"#, #"{"agent_id":null}"#,
            #"{"agent_id":"*"}"#, #"{"agent_id":"unknown"}"#, #"{"rootConversationId":"incomplete"}"#,
        ] {
            try receive(payload, state: .idle)
        }
        try receive(#"{"hook_event_name":"SubagentStop","agent_id":"*"}"#, event: .stop)
        try receive(#"{"toolCall":{"name":"manage_subagents","args":{"Action":"kill","ConversationIds":["*"]}}}"#, event: .stop)
        XCTAssertNil(parent)
        XCTAssertNotNil(try child("known"))
    }
}

@MainActor
final class AgentStateStoreTests: XCTestCase {
    private var tempDir: URL!

    private func waitUntil(
        timeout: TimeInterval = 2,
        condition: () -> Bool
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        return condition()
    }

    private func writeSnapshot(_ state: AgentState, pid: Int32, updatedAt: Date = Date(), for id: UUID) throws {
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let snapshot = AgentStateSnapshot(state: state, updatedAt: updatedAt, pid: pid)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)

        let fileURL = tempDir.appendingPathComponent("\(id.uuidString.lowercased()).json")
        try data.write(to: fileURL, options: .atomic)
    }

    private func writeSubagent(
        workstreamID: UUID,
        agentID: String,
        pid: Int32
    ) throws {
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        try AgentSubagentFiles.write(
            AgentSubagentSnapshot(
                workstreamID: workstreamID,
                agentID: agentID,
                agentType: "Explore",
                updatedAt: Date(),
                pid: pid
            ),
            directoryURL: tempDir
        )
    }

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("dockyard-agent-state-tests-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    func testCreatesMissingStateDirectoryWithPrivatePermissions() throws {
        let store = AgentStateStore(directoryURL: tempDir)

        XCTAssertTrue(FileManager.default.fileExists(atPath: tempDir.path))
        XCTAssertEqual(try permissions(of: tempDir), 0o700)
        _ = store
    }

    func testRepairsExistingStateDirectoryPermissionsWithoutRemovingState() throws {
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let retainedState = tempDir.appendingPathComponent("retained.txt")
        try Data("retained".utf8).write(to: retainedState)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tempDir.path)

        let store = AgentStateStore(directoryURL: tempDir)

        XCTAssertEqual(try permissions(of: tempDir), 0o700)
        XCTAssertEqual(try Data(contentsOf: retainedState), Data("retained".utf8))
        _ = store
    }

    func testInitialScanLoadsExistingFiles() throws {
        let id = UUID()
        try writeSnapshot(.working, pid: Int32(getpid()), for: id)

        let store = AgentStateStore(directoryURL: tempDir)
        store.refresh()

        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertEqual(store.agentState(for: id), .working)
    }

    func testInitialScanIgnoresOversizedAgentStateFile() throws {
        let id = UUID()
        try writeSnapshot(.working, pid: Int32(getpid()), for: id)
        let file = tempDir.appendingPathComponent("\(id.uuidString.lowercased()).json")
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(
            repeating: 0x20,
            count: AgentStateFiles.maximumSnapshotBytes + 1
        ))

        let store = AgentStateStore(directoryURL: tempDir)
        store.refresh()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertNil(store.agentState(for: id))
        XCTAssertGreaterThan(
            try Data(contentsOf: file).count,
            AgentStateFiles.maximumSnapshotBytes
        )
    }

    func testReturnsUnknownForStalePid() throws {
        let id = UUID()
        // pid 1 is launchd; always alive. Use a clearly dead pid instead.
        try writeSnapshot(.working, pid: Int32(99999), for: id)

        let store = AgentStateStore(directoryURL: tempDir)
        store.refresh()

        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertNil(store.agentState(for: id))
    }

    func testReturnsNilForUnknownID() {
        let store = AgentStateStore(directoryURL: tempDir)
        XCTAssertNil(store.agentState(for: UUID()))
    }

    func testReportsChromeActivityForLiveSnapshot() throws {
        let id = UUID()
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let snapshot = AgentStateSnapshot(state: .working, updatedAt: Date(), pid: Int32(getpid()), chromeActive: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(snapshot).write(to: tempDir.appendingPathComponent("\(id.uuidString.lowercased()).json"))

        let store = AgentStateStore(directoryURL: tempDir)
        store.refresh()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertTrue(store.isChromeActive(for: id))
    }

    func testActiveSubagentPromotesIdleWorkstreamToWorking() throws {
        let id = UUID()
        try writeSnapshot(.idle, pid: Int32(getpid()), for: id)
        try writeSubagent(workstreamID: id, agentID: "agent-one", pid: Int32(getpid()))
        try writeSubagent(workstreamID: id, agentID: "agent-two", pid: Int32(getpid()))

        let store = AgentStateStore(directoryURL: tempDir)
        store.refresh()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertEqual(store.agentState(for: id), .working)
        XCTAssertEqual(store.mainAgentState(for: id), .idle)
        XCTAssertEqual(store.activeSubagentCount(for: id), 2)
        XCTAssertEqual(store.activeSubagents(for: id).map(\.agentID), ["agent-one", "agent-two"])
        XCTAssertEqual(store.activeSubagents(for: id, cli: .claude, version: nil).count, 2)
        XCTAssertTrue(store.activeSubagents(for: id, cli: .codex, version: "0.180.0").isEmpty)
    }

    func testAgentTabUpdatesWithoutCountChangeAndHidesUnsupportedClients() throws {
        let id = UUID()
        let store = AgentStateStore(directoryURL: tempDir)
        XCTAssertTrue(waitUntil { store.hasCompletedInitialScan })
        XCTAssertNil(store.agentState(for: id))
        XCTAssertTrue(store.activeSubagents(for: id, cli: .codex, version: "0.180.0").isEmpty)

        let start = AgentHookAction.start([AgentSubagentHookInput(agentID: "child", agentType: "worker")], .codex)
        try start.apply(for: id, pid: getpid(), directoryURL: tempDir)
        store.refresh()
        XCTAssertTrue(waitUntil { store.activeSubagents(for: id, cli: .codex, version: "0.180.0").count == 1 })
        XCTAssertNil(store.mainAgentState(for: id))
        XCTAssertEqual(store.agentState(for: id), .working)
        for cli in [CodingCLI.claude, .agy, .opencode, .pi] {
            XCTAssertTrue(store.activeSubagents(for: id, cli: cli, version: "0.180.0").isEmpty)
        }
        XCTAssertTrue(store.activeSubagents(for: id, cli: .codex, version: nil).isEmpty)

        try AgentHookAction.update("child", .requestedApproval).apply(for: id, pid: getpid(), directoryURL: tempDir)
        store.refresh()
        XCTAssertTrue(waitUntil {
            store.activeSubagents(for: id, cli: .codex, version: "0.180.0").first?.activity == .requestedApproval
        })
        XCTAssertEqual(store.activeSubagentCount(for: id), 1)
        XCTAssertNil(store.mainAgentState(for: id))

        try AgentHookAction.stop(["child"]).apply(for: id, pid: getpid(), directoryURL: tempDir)
        store.refresh()
        XCTAssertTrue(waitUntil { store.activeSubagentCount(for: id) == 0 })
        XCTAssertNil(store.agentState(for: id))
    }

    func testWaitingMainAgentRemainsActionableWhileSubagentRuns() throws {
        let id = UUID()
        try writeSnapshot(.waiting, pid: Int32(getpid()), for: id)
        try writeSubagent(workstreamID: id, agentID: "agent-one", pid: Int32(getpid()))

        let store = AgentStateStore(directoryURL: tempDir)
        store.refresh()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertEqual(store.agentState(for: id), .waiting)
        XCTAssertEqual(store.activeSubagentCount(for: id), 1)
    }

    func testStaleSubagentProcessDoesNotAffectWorkstreamState() throws {
        let id = UUID()
        try writeSnapshot(.idle, pid: Int32(getpid()), for: id)
        try writeSubagent(workstreamID: id, agentID: "agent-one", pid: 99999)

        let store = AgentStateStore(directoryURL: tempDir)
        store.refresh()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertEqual(store.agentState(for: id), .idle)
        XCTAssertEqual(store.activeSubagentCount(for: id), 0)
    }

    func testSubagentFromAnotherLiveProcessDoesNotAttachToNewParent() throws {
        let id = UUID()
        try writeSnapshot(.idle, pid: getppid(), for: id)
        try writeSubagent(workstreamID: id, agentID: "previous", pid: getpid())
        let store = AgentStateStore(directoryURL: tempDir)
        XCTAssertTrue(waitUntil { store.hasCompletedInitialScan })
        XCTAssertEqual(store.agentState(for: id), .idle)
        XCTAssertTrue(store.activeSubagents(for: id).isEmpty)
    }

    func testWatcherReattachesAfterDirectoryReplacement() throws {
        let id = UUID()
        let store = AgentStateStore(directoryURL: tempDir)

        XCTAssertTrue(FileManager.default.fileExists(atPath: tempDir.path))
        try FileManager.default.removeItem(at: tempDir)

        XCTAssertTrue(waitUntil {
            FileManager.default.fileExists(atPath: self.tempDir.path)
        })
        XCTAssertEqual(try permissions(of: tempDir), 0o700)

        try writeSnapshot(.waiting, pid: Int32(getpid()), for: id)

        XCTAssertTrue(waitUntil {
            store.agentState(for: id) == .waiting
        })
        XCTAssertEqual(store.agentState(for: id), .waiting)
    }

    private func permissions(of url: URL) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return try XCTUnwrap(attributes[.posixPermissions] as? NSNumber).intValue & 0o777
    }

    func testDecaysWorkingOlderThanThirtyMinutesToIdle() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let snapshot = AgentStateSnapshot(
            state: .working,
            updatedAt: now.addingTimeInterval(-31 * 60),
            pid: Int32(getpid())
        )

        XCTAssertEqual(AgentStateStore.decayedState(snapshot, now: now), .idle)
    }

    func testKeepsRecentWorkingState() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let snapshot = AgentStateSnapshot(
            state: .working,
            updatedAt: now.addingTimeInterval(-5 * 60),
            pid: Int32(getpid())
        )

        XCTAssertEqual(AgentStateStore.decayedState(snapshot, now: now), .working)
    }

    func testKeepsWaitingAfterThirtyOneMinutes() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let snapshot = AgentStateSnapshot(
            state: .waiting,
            updatedAt: now.addingTimeInterval(-31 * 60),
            pid: Int32(getpid())
        )

        XCTAssertEqual(AgentStateStore.decayedState(snapshot, now: now), .waiting)
    }

    func testDecaysWaitingOlderThanTwoHoursToIdle() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let snapshot = AgentStateSnapshot(
            state: .waiting,
            updatedAt: now.addingTimeInterval(-3 * 60 * 60),
            pid: Int32(getpid())
        )

        XCTAssertEqual(AgentStateStore.decayedState(snapshot, now: now), .idle)
    }

    func testSubagentRemainsActiveWhileProcessIsRunning() throws {
        let id = UUID()
        let staleDate = Date().addingTimeInterval(-31 * 60)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        try AgentSubagentFiles.write(
            AgentSubagentSnapshot(
                workstreamID: id,
                agentID: "running-agent",
                agentType: "Explore",
                updatedAt: staleDate,
                pid: Int32(getpid())
            ),
            directoryURL: tempDir
        )

        let store = AgentStateStore(directoryURL: tempDir)
        store.refresh()

        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertEqual(store.activeSubagentCount(for: id), 1)
        XCTAssertEqual(store.activeSubagents(for: id).first?.agentID, "running-agent")
    }

    func testSubagentIgnoredWhenProcessNotRunning() throws {
        let id = UUID()
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        try AgentSubagentFiles.write(
            AgentSubagentSnapshot(
                workstreamID: id,
                agentID: "dead-agent",
                agentType: "Explore",
                updatedAt: Date(),
                pid: 999_999
            ),
            directoryURL: tempDir
        )

        let store = AgentStateStore(directoryURL: tempDir)
        store.refresh()

        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertEqual(store.activeSubagentCount(for: id), 0)
        XCTAssertTrue(store.activeSubagents(for: id).isEmpty)
    }

    func testStateUpdatedAtTracksLiveSnapshotAndIgnoresDeadProcess() throws {
        let liveID = UUID()
        let deadID = UUID()
        let liveDate = Date().addingTimeInterval(-30)

        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601

        let liveSnapshot = AgentStateSnapshot(state: .waiting, updatedAt: liveDate, pid: Int32(getpid()))
        try encoder.encode(liveSnapshot).write(to: tempDir.appendingPathComponent("\(liveID.uuidString.lowercased()).json"))

        let deadSnapshot = AgentStateSnapshot(state: .working, updatedAt: liveDate, pid: 999_999)
        try encoder.encode(deadSnapshot).write(to: tempDir.appendingPathComponent("\(deadID.uuidString.lowercased()).json"))

        let store = AgentStateStore(directoryURL: tempDir)
        store.refresh()

        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertEqual(store.agentState(for: liveID), .waiting)
        let recorded = try XCTUnwrap(store.stateUpdatedAt(for: liveID))
        XCTAssertEqual(recorded.timeIntervalSince1970, liveDate.timeIntervalSince1970, accuracy: 1.0)
        XCTAssertNil(store.stateUpdatedAt(for: deadID))
    }
}
