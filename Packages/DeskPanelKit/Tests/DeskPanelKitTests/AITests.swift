import Foundation
import XCTest
@testable import DeskPanelKit

/// S8: permission prompts (queue order, every answer kind, the high-risk second tap, the Always countdown, expiry,
/// withdrawal, one answer per card and per host), coding sessions and quotas.
/// Holds a fake request until the test opens it.
final class AsyncGate: @unchecked Sendable {
    private let semaphore = DispatchSemaphore(value: 0)
    func wait() { semaphore.wait() }
    func open() { semaphore.signal() }
}

extension ApprovalQueue {
    /// The open card with `id`, or a card that is not in the queue (a button drawn for a card that left).
    func card(_ id: String) -> Approval { cards.first { $0.id == id } ?? Approval(id: id) }
}

final class ApprovalQueueTests: XCTestCase {
    /// The agent's `now` in the queue fixture, as a phone date with no clock difference.
    let t0 = Date(timeIntervalSince1970: 1_796_712_152.260)

    func list(_ path: String = "synthetic/ai/approvals-queue.json") throws -> ApprovalList {
        try AgentStateDecoder.decode(ApprovalList.self, from: Fixture.data(path))
    }

    func queue(_ path: String = "synthetic/ai/approvals-queue.json", at date: Date? = nil) throws -> ApprovalQueue {
        var q = ApprovalQueue(alwaysCountdown: 10)
        q.tapGrace = 0 // the grace has its own test
        XCTAssertTrue(q.apply(try list(path), receivedAt: date ?? t0), "a first card is a new card")
        return q
    }

    func testDecodesEveryCardKind() throws {
        let cards = try list().items.compactMap(Approval.init)
        XCTAssertEqual(cards.count, 4)
        let bash = try XCTUnwrap(cards.first { $0.id == "a1b2c3d4e5f6" })
        XCTAssertEqual(bash.kind, .permission)
        XCTAssertTrue(bash.highRisk)
        XCTAssertEqual(bash.agent, .claude)
        XCTAssertEqual(bash.description, "Clean and build the release")
        let edit = try XCTUnwrap(cards.first { $0.id == "b2c3d4e5f607" })
        XCTAssertTrue(edit.offersAlways)
        XCTAssertEqual(edit.alwaysPattern, "src/*")
        XCTAssertEqual(edit.agent, .opencode)
        let question = try XCTUnwrap(cards.first { $0.id == "c3d4e5f60718" })
        XCTAssertEqual(question.options.map(\.label), ["SQLite", "PostgreSQL"])
        XCTAssertEqual(question.options.first?.description, "One file, no server")
        XCTAssertTrue(question.offersText)
        XCTAssertFalse(question.offersSkip, "a question that carries its answers is answered here")
        XCTAssertFalse(question.offersAllowDeny)
        let reply = try XCTUnwrap(cards.first { $0.id == "d4e5f6071829" })
        XCTAssertTrue(reply.reply)
        XCTAssertTrue(reply.offersSkip, "Done ends the turn")
        XCTAssertTrue(reply.offersText)
        XCTAssertNil(Approval(.object(["tool": .string("no id")])))
    }

    func testOldestCardFirstOneOfN() throws {
        let q = try queue()
        XCTAssertEqual(q.cards.map(\.id), ["a1b2c3d4e5f6", "b2c3d4e5f607", "c3d4e5f60718", "d4e5f6071829"])
        XCTAssertEqual(q.head?.id, "a1b2c3d4e5f6")
        XCTAssertEqual(q.shownKey, q.card("a1b2c3d4e5f6").key)
        XCTAssertEqual(q.cards.count, 4, "1 of 4")
    }

    func testAllowAndDenyPaths() throws {
        var q = try queue()
        // the first card is high risk; Deny never waits
        XCTAssertEqual(q.tap(.deny, on: q.card("a1b2c3d4e5f6"), at: t0), .send(.init(card: q.card("a1b2c3d4e5f6"), decision: .deny)))
        XCTAssertEqual(ApprovalDecision.deny.path(for: "a1b2c3d4e5f6"), "/api/approvals/a1b2c3d4e5f6?decision=deny")
        XCTAssertEqual(ApprovalDecision.allow.path(for: "a/b"), "/api/approvals/a%2Fb?decision=allow")
        XCTAssertEqual(ApprovalDecision.always.path(for: "x"), "/api/approvals/x?decision=always")
        XCTAssertEqual(ApprovalDecision.skip.path(for: "x"), "/api/approvals/x?decision=skip")
    }

    func testHighRiskAllowNeedsASecondTap() throws {
        var q = try queue()
        let id = "a1b2c3d4e5f6"
        XCTAssertEqual(q.tap(.allow, on: q.card(id), at: t0), .armed)
        XCTAssertEqual(q.armed(at: t0.addingTimeInterval(1))?.decision, .allow)
        XCTAssertEqual(q.confirmSecondsLeft(at: t0.addingTimeInterval(1)), 4)
        XCTAssertEqual(q.tap(.allow, on: q.card(id), at: t0.addingTimeInterval(0.2)), .ignored, "a double tap is not a confirm")
        XCTAssertNil(q.sending)
        XCTAssertEqual(q.tap(.allow, on: q.card(id), at: t0.addingTimeInterval(1.5)), .send(.init(card: q.card(id), decision: .allow)))
        XCTAssertEqual(q.sending, q.card(id).key)
    }

    func testHighRiskArmRunsOut() throws {
        var q = try queue()
        let id = "a1b2c3d4e5f6"
        XCTAssertEqual(q.tap(.allow, on: q.card(id), at: t0), .armed)
        XCTAssertNil(q.armed(at: t0.addingTimeInterval(5)), "the arm lasts five seconds")
        XCTAssertEqual(q.tap(.allow, on: q.card(id), at: t0.addingTimeInterval(6)), .armed, "a late tap arms again")
    }

    func testAlwaysCountdownAndAgentGate() throws {
        var q = try queue()
        q.finish(.init(card: q.card("a1b2c3d4e5f6"), decision: .deny), .accepted, at: t0)
        let shownAt = t0
        let edit = try XCTUnwrap(q.head)
        XCTAssertEqual(edit.id, "b2c3d4e5f607")
        XCTAssertEqual(q.shownAt, shownAt)
        XCTAssertEqual(q.alwaysSecondsLeft(edit, at: shownAt.addingTimeInterval(3)), 7)
        XCTAssertEqual(q.tap(.always, on: q.card(edit.id), at: shownAt.addingTimeInterval(9)), .ignored, "not before the countdown")
        XCTAssertEqual(q.tap(.always, on: q.card(edit.id), at: shownAt.addingTimeInterval(10)),
                       .send(.init(card: q.card(edit.id), decision: .always)))

        // the agent's own alwaysNotBefore wins when it is later than the phone's countdown
        var gated = ApprovalQueue(alwaysCountdown: 0)
        gated.tapGrace = 0
        let late = Approval(id: "g", tool: "edit", createdAt: 1, expiresAt: 1_796_712_400_000, always: true,
                            alwaysNotBefore: 1_796_712_160_000)
        gated.apply(ApprovalList(items: [json(late)], now: 1_796_712_152_260), receivedAt: t0)
        XCTAssertEqual(gated.tap(.always, on: gated.card("g"), at: t0.addingTimeInterval(5)), .ignored)
        XCTAssertEqual(gated.tap(.always, on: gated.card("g"), at: t0.addingTimeInterval(8)), .send(.init(card: gated.card("g"), decision: .always)))

        // Always is not an answer a card without it takes
        var plain = try queue()
        XCTAssertEqual(plain.tap(.always, on: plain.card("a1b2c3d4e5f6"), at: t0.addingTimeInterval(60)), .ignored)
    }

    func testQuestionOptionsAndCustomText() throws {
        var q = try queue()
        for id in ["a1b2c3d4e5f6", "b2c3d4e5f607"] { q.finish(.init(card: q.card(id), decision: .deny), .accepted, at: t0) }
        let question = try XCTUnwrap(q.head)
        XCTAssertEqual(question.id, "c3d4e5f60718")
        XCTAssertEqual(q.tap(.allow, on: q.card(question.id), at: t0), .ignored, "a question takes no Allow")
        XCTAssertEqual(q.tap(.skip, on: q.card(question.id), at: t0), .ignored, "this question carries its answers")
        XCTAssertEqual(q.tap(.answer("   "), on: q.card(question.id), at: t0), .ignored, "blank is no answer")
        let typed = q.tap(.answer("  use redis & lua \n"), on: q.card(question.id), at: t0)
        XCTAssertEqual(typed, .send(.init(card: q.card(question.id), decision: .answer("use redis & lua"))))
        if case let .send(ticket) = typed {
            XCTAssertEqual(ticket.path, "/api/approvals/c3d4e5f60718?decision=answer&value=use%20redis%20%26%20lua")
        }
        q.finish(.init(card: q.card(question.id), decision: .answer("use redis & lua")), .refused(status: 404), at: t0)
        XCTAssertEqual(q.tap(.answer("sqlite"), on: q.card(question.id), at: t0), .ignored, "refused: locked until a fresh list")
        q.apply(try list(), receivedAt: t0)
        XCTAssertEqual(q.tap(.answer("sqlite"), on: q.card(question.id), at: t0), .send(.init(card: q.card(question.id), decision: .answer("sqlite"))))

        // without `custom`, only the card's own choices go out
        let fixed = Approval(id: "q", kind: .question, options: [ApprovalOption(value: "a", label: "A")])
        XCTAssertTrue(fixed.accepts(.answer("a")))
        XCTAssertFalse(fixed.accepts(.answer("b")))
        XCTAssertEqual(ApprovalDecision.typed(String(repeating: "x", count: 600)).count, 500)
    }

    func testReplyCardDoneAndReply() throws {
        var q = try queue()
        for id in ["a1b2c3d4e5f6", "b2c3d4e5f607", "c3d4e5f60718"] {
            q.finish(.init(card: q.card(id), decision: .deny), .accepted, at: t0)
        }
        let reply = try XCTUnwrap(q.head)
        XCTAssertTrue(reply.reply)
        XCTAssertEqual(q.tap(.deny, on: q.card(reply.id), at: t0), .ignored)
        XCTAssertEqual(q.tap(.skip, on: q.card(reply.id), at: t0), .send(.init(card: q.card(reply.id), decision: .skip)))
        q.finish(.init(card: q.card(reply.id), decision: .skip), .refused(status: 404), at: t0)
        q.apply(try list(), receivedAt: t0) // a fresh list still has it
        XCTAssertEqual(q.tap(.answer("Yes, update it"), on: q.card(reply.id), at: t0),
                       .send(.init(card: q.card(reply.id), decision: .answer("Yes, update it"))))
    }

    func testHighRiskApproveChoiceAndGotIt() throws {
        var q = try queue("synthetic/ai/approvals-vibe-high-risk.json")
        let vibe = try XCTUnwrap(q.head)
        XCTAssertEqual(vibe.agent, .vibe)
        XCTAssertEqual(q.tap(.answer("approve_for_session"), on: q.card(vibe.id), at: t0), .armed)
        XCTAssertEqual(q.tap(.answer("approve"), on: q.card(vibe.id), at: t0.addingTimeInterval(1)), .armed, "another choice arms itself")
        XCTAssertEqual(q.tap(.answer("approve"), on: q.card(vibe.id), at: t0.addingTimeInterval(2)),
                       .send(.init(card: q.card(vibe.id), decision: .answer("approve"))))
        q.finish(.init(card: q.card(vibe.id), decision: .answer("approve")), .refused(status: 404), at: t0.addingTimeInterval(2))
        q.apply(try list("synthetic/ai/approvals-vibe-high-risk.json"), receivedAt: t0)
        XCTAssertEqual(q.tap(.answer("deny"), on: q.card(vibe.id), at: t0.addingTimeInterval(3)),
                       .send(.init(card: q.card(vibe.id), decision: .answer("deny"))), "a refusal never waits")
        q.finish(.init(card: q.card(vibe.id), decision: .answer("deny")), .accepted, at: t0.addingTimeInterval(3))
        let gotIt = try XCTUnwrap(q.head)
        XCTAssertTrue(gotIt.offersSkip, "a question the phone cannot answer offers Got it")
        XCTAssertEqual(q.tap(.skip, on: q.card(gotIt.id), at: t0.addingTimeInterval(3)), .send(.init(card: q.card(gotIt.id), decision: .skip)))
    }

    func testWithdrawalViaApprovalDone() throws {
        var q = try queue()
        XCTAssertEqual(q.tap(.allow, on: q.card("a1b2c3d4e5f6"), at: t0), .armed)
        // answered in the terminal: the agent emits approval-done and the next list no longer has it
        var next = try list()
        next.items.removeAll { $0["id"]?.stringValue == "a1b2c3d4e5f6" }
        XCTAssertTrue(q.apply(next, receivedAt: t0.addingTimeInterval(1)), "the next card is new")
        XCTAssertEqual(q.head?.id, "b2c3d4e5f607")
        XCTAssertNil(q.armed(at: t0.addingTimeInterval(1)), "an arm never carries over to the next card")
        XCTAssertEqual(q.tap(.allow, on: q.card("a1b2c3d4e5f6"), at: t0.addingTimeInterval(1.5)), .ignored,
                       "a button drawn for the withdrawn card answers nothing")
        next.items = []
        XCTAssertFalse(q.apply(next, receivedAt: t0.addingTimeInterval(2)))
        XCTAssertNil(q.head)
    }

    func testOneAnswerPerCardNeverTwice() throws {
        var q = try queue()
        let id = "a1b2c3d4e5f6"
        let ticket = ApprovalQueue.Ticket(card: q.card(id), decision: .deny)
        XCTAssertEqual(q.tap(.deny, on: q.card(id), at: t0), .send(ticket))
        XCTAssertEqual(q.tap(.deny, on: q.card(id), at: t0.addingTimeInterval(0.5)), .ignored, "locked while it is on its way")
        // a list that the agent answered before taking the answer still carries the card: nothing changes
        q.apply(try list(), receivedAt: t0.addingTimeInterval(0.6))
        XCTAssertEqual(q.tap(.deny, on: q.card(id), at: t0.addingTimeInterval(0.7)), .ignored)
        q.finish(ticket, .accepted, at: t0.addingTimeInterval(1))
        XCTAssertEqual(q.head?.id, "b2c3d4e5f607")
        // a list sent before the answer landed brings it back: it stays answered
        q.apply(try list(), receivedAt: t0.addingTimeInterval(2))
        XCTAssertFalse(q.cards.contains { $0.id == id })
        XCTAssertEqual(q.tap(.deny, on: q.card(id), at: t0.addingTimeInterval(2)), .ignored)
    }

    func testATapRightAfterACardChangeAnswersNothing() throws {
        var q = try queue()
        q.tapGrace = 0.5
        let first = ApprovalQueue.Ticket(card: q.card("a1b2c3d4e5f6"), decision: .deny)
        XCTAssertEqual(q.tap(.deny, on: q.card(first.id), at: t0.addingTimeInterval(1)), .send(first))
        q.finish(first, .accepted, at: t0.addingTimeInterval(2))
        let next = try XCTUnwrap(q.head)
        XCTAssertEqual(q.tap(.deny, on: q.card(next.id), at: t0.addingTimeInterval(2.3)), .ignored,
                       "a second tap meant for the answered card does not answer the next one")
        XCTAssertEqual(q.tap(.deny, on: q.card(next.id), at: t0.addingTimeInterval(2.6)), .send(.init(card: q.card(next.id), decision: .deny)))
    }

    func testAReOfferUnderTheSameIdIsANewCard() throws {
        var q = try queue()
        let first = try XCTUnwrap(q.head)
        XCTAssertEqual(q.tap(.allow, on: first, at: t0.addingTimeInterval(1)), .armed)
        // the agent offers the same request again (same id, new createdAt) in the next list
        var next = try list()
        next.items = next.items.map { item in
            guard item["id"]?.stringValue == first.id, case var .object(o) = item else { return item }
            o["createdAt"] = .number(Double(first.createdAt + 5000))
            return .object(o)
        }
        XCTAssertTrue(q.apply(next, receivedAt: t0.addingTimeInterval(2)), "the re-offer is a new card")
        let again = try XCTUnwrap(q.head)
        XCTAssertEqual(again.id, first.id)
        XCTAssertNotEqual(again.key, first.key)
        XCTAssertNil(q.armed(at: t0.addingTimeInterval(2.5)), "the old card's arm does not carry over")
        XCTAssertEqual(q.tap(.allow, on: first, at: t0.addingTimeInterval(3)), .ignored, "a button of the old offer answers nothing")
        XCTAssertEqual(q.tap(.allow, on: again, at: t0.addingTimeInterval(3)), .armed, "the new offer needs its own two taps")
    }

    func testUnknownOutcomeIsNeverRetried() throws {
        var q = try queue()
        let id = "a1b2c3d4e5f6"
        let ticket = ApprovalQueue.Ticket(card: q.card(id), decision: .deny)
        XCTAssertEqual(q.tap(.deny, on: q.card(id), at: t0), .send(ticket))
        q.finish(ticket, .unknown, at: t0.addingTimeInterval(4))
        XCTAssertNil(q.sending)
        XCTAssertNotEqual(q.head?.id, id, "the card leaves: its answer may have arrived")
        q.apply(try list(), receivedAt: t0.addingTimeInterval(5))
        XCTAssertFalse(q.cards.contains { $0.id == id }, "and a later list does not bring it back to be answered again")
        XCTAssertTrue(q.answered.contains(ticket.key))
    }

    func testRefusedOrNotSentUnlocks() throws {
        var q = try queue()
        let id = "a1b2c3d4e5f6"
        let ticket = ApprovalQueue.Ticket(card: q.card(id), decision: .deny)
        XCTAssertEqual(q.tap(.deny, on: q.card(id), at: t0), .send(ticket))
        q.finish(ticket, .notSent, at: t0)
        XCTAssertEqual(q.head?.id, id)
        XCTAssertFalse(q.isLocked(try XCTUnwrap(q.head), at: t0))
        XCTAssertEqual(q.tap(.deny, on: q.card(id), at: t0), .send(ticket))
    }

    func testExpiryLocksThenLeavesWithAgentClock() throws {
        // the phone's clock is a minute fast: the agent's clock decides
        let skewed = t0.addingTimeInterval(60)
        var q = try queue(at: skewed)
        XCTAssertEqual(q.offset, -60, accuracy: 0.001)
        XCTAssertEqual(q.agentNow(at: skewed), 1_796_712_152_260)
        let card = try XCTUnwrap(q.head)
        // expiresAt 1796712300000 is 147.74 s after the agent's now
        let beforeExpiry = skewed.addingTimeInterval(147)
        XCTAssertFalse(q.isLocked(card, at: beforeExpiry))
        let expired = skewed.addingTimeInterval(148)
        XCTAssertTrue(q.isLocked(card, at: expired))
        XCTAssertEqual(q.tap(.deny, on: q.card(card.id), at: expired), .ignored, "an expired card cannot be answered")
        q.tick(at: expired.addingTimeInterval(2))
        XCTAssertEqual(q.head?.id, card.id, "it stays three seconds, locked")
        XCTAssertTrue(q.tick(at: expired.addingTimeInterval(3.1)), "then the next card is shown")
        XCTAssertNotEqual(q.head?.id, card.id)
        // a late list still carrying the expired card does not bring it back
        var late = try list()
        late.now = 1_796_712_152_260 + 152_000
        q.apply(late, receivedAt: expired.addingTimeInterval(4))
        XCTAssertFalse(q.cards.contains { $0.id == card.id })
    }

    func testOffsetIsTheAgentClockMinusThePhoneClock() throws {
        var q = ApprovalQueue()
        q.apply(ApprovalList(items: [], now: 1_000_000), receivedAt: Date(timeIntervalSince1970: 1002))
        XCTAssertEqual(q.offset, -2, accuracy: 0.0001)
    }

    func testCodingAgentNames() {
        XCTAssertEqual(CodingAgent(source: "Claude Code"), .claude)
        XCTAssertEqual(CodingAgent(source: "Codex"), .codex)
        XCTAssertEqual(CodingAgent(source: "OpenCode"), .opencode)
        XCTAssertEqual(CodingAgent(source: "WorkBuddy"), .workbuddy)
        XCTAssertEqual(CodingAgent(source: "Pi"), .pi)
        XCTAssertEqual(CodingAgent(tool: "gentle-shell"), .gentleShell)
        XCTAssertEqual(CodingAgent(source: "something new"), .other)
    }

    func testAlwaysCountdownSetting() {
        let config: JSONValue = .object(["opencode": .object(["alwaysCountdownSec": .number(4)]),
                                         "workBuddy": .object(["alwaysCountdownSec": .number(90)])])
        XCTAssertEqual(HostApprovals.alwaysCountdown(config: config, source: "OpenCode"), 4)
        XCTAssertEqual(HostApprovals.alwaysCountdown(config: config, source: "WorkBuddy"), 60)
        XCTAssertEqual(HostApprovals.alwaysCountdown(config: nil, source: nil), 10)
    }

    func testClampedDetail() {
        XCTAssertNil(Approval(id: "x", detail: "short").clampedDetail)
        let long = (1...10).map { "line \($0)" }.joined(separator: "\n")
        XCTAssertEqual(Approval(id: "x", detail: long).clampedDetail, (1...6).map { "line \($0)" }.joined(separator: "\n") + "…")
    }

    private func json(_ a: Approval) -> JSONValue {
        .object(["id": .string(a.id), "tool": .string(a.tool), "createdAt": .number(Double(a.createdAt)),
                 "expiresAt": .number(Double(a.expiresAt)), "kind": .string(a.kind.rawValue), "always": .bool(a.always),
                 "alwaysNotBefore": .number(Double(a.alwaysNotBefore)), "highRisk": .bool(a.highRisk)])
    }
}

/// The answer is bound to the host and the card it was shown for.
@MainActor
final class HostApprovalsTests: XCTestCase {
    func connections(_ handler: @escaping FakeTransport.Handler) throws -> (HostConnection, FakeTransport, HostConnection, FakeTransport) {
        let pinA = String(repeating: "a", count: 64), pinB = String(repeating: "b", count: 64)
        let factory = FakeTransportFactory { _ in handler }
        let a = HostConnection(credentials: credentials(name: "A", fingerprint: pinA, hosts: ["10.0.0.1", "10.0.0.2"],
                                                        token: "FIXTURE-TOKEN-ai-a"),
                               makeTransport: factory.factory, identity: .test)
        let b = HostConnection(credentials: credentials(name: "B", fingerprint: pinB, hosts: ["10.0.1.1"],
                                                        token: "FIXTURE-TOKEN-ai-b"),
                               makeTransport: factory.factory, identity: .test)
        let ta = try XCTUnwrap(factory.transports.first { $0.pin == pinA })
        let tb = try XCTUnwrap(factory.transports.first { $0.pin == pinB })
        let body = try Fixture.data("synthetic/ai/approvals-queue.json")
        for c in [a, b] { c.session.apply(.approvals, body: body, marker: c.session.loadMarker()) }
        return (a, ta, b, tb)
    }

    /// After the new card's tap grace.
    var later: Date { Date().addingTimeInterval(1) }

    func posts(_ t: FakeTransport) -> [String] {
        t.sentRequests.filter { $0.httpMethod == "POST" }.map { ($0.url?.path ?? "") + "?" + ($0.url?.query ?? "") }
    }

    func testAnswerGoesOnceToItsOwnHost() async throws {
        let (a, ta, b, tb) = try connections { _ in (200, Data()) }
        XCTAssertTrue(a.prompts.sync())
        XCTAssertTrue(b.prompts.sync())
        XCTAssertEqual(a.prompts.queue.head?.id, "a1b2c3d4e5f6")
        await a.prompts.answer(.deny, for: a.prompts.queue.card("a1b2c3d4e5f6"), at: later)
        XCTAssertEqual(posts(ta), ["/api/approvals/a1b2c3d4e5f6?decision=deny"])
        XCTAssertEqual(ta.sentRequests.last?.value(forHTTPHeaderField: "Authorization"), "Bearer FIXTURE-TOKEN-ai-a")
        XCTAssertNil(ta.sentRequests.last?.value(forHTTPHeaderField: "Origin"))
        XCTAssertEqual(posts(tb), [], "the other computer gets nothing")
        XCTAssertEqual(b.prompts.queue.head?.id, "a1b2c3d4e5f6", "and keeps its own card")
        XCTAssertEqual(a.prompts.result?.message, "Denied Bash")
        XCTAssertEqual(a.prompts.queue.head?.id, "b2c3d4e5f607")

        // a tap drawn for a card that is no longer on screen answers nothing
        await a.prompts.answer(.deny, for: a.prompts.queue.card("a1b2c3d4e5f6"), at: later)
        XCTAssertEqual(posts(ta).count, 1)
    }

    func testNoAnswerIsNotRetried() async throws {
        let (a, ta, _, tb) = try connections { request in
            if request.httpMethod == "POST" { throw TransportError.timedOut }
            return (200, Data())
        }
        a.prompts.sync()
        await a.prompts.answer(.deny, for: a.prompts.queue.card("a1b2c3d4e5f6"), at: later)
        XCTAssertEqual(posts(ta), ["/api/approvals/a1b2c3d4e5f6?decision=deny"], "sent once, to one address")
        XCTAssertEqual(ta.sentRequests.first?.url?.host, "10.0.0.1")
        XCTAssertEqual(a.prompts.result?.outcome, .unknown)
        XCTAssertTrue(a.prompts.result?.isError == true)
        // the agent's next list still has it (the answer never arrived): it is not offered again
        a.session.apply(.approvals, body: try Fixture.data("synthetic/ai/approvals-queue.json"), marker: a.session.loadMarker())
        a.prompts.sync()
        XCTAssertNotEqual(a.prompts.queue.head?.id, "a1b2c3d4e5f6")
        await a.prompts.answer(.deny, for: a.prompts.queue.card("a1b2c3d4e5f6"), at: later)
        XCTAssertEqual(posts(ta).count, 1)
        XCTAssertEqual(posts(tb), [])
    }

    func testRefusedAnswerKeepsTheCard() async throws {
        let (a, ta, _, _) = try connections { request in
            request.httpMethod == "POST" ? (404, Data()) : (200, Data())
        }
        a.prompts.sync()
        await a.prompts.answer(.deny, for: a.prompts.queue.card("a1b2c3d4e5f6"), at: later)
        XCTAssertEqual(a.prompts.result?.outcome, .refused(status: 404))
        XCTAssertEqual(a.prompts.queue.head?.id, "a1b2c3d4e5f6", "the next list settles whether it is gone")
        await a.prompts.answer(.deny, for: a.prompts.queue.card("a1b2c3d4e5f6"), at: later)
        XCTAssertEqual(posts(ta).count, 1, "locked until a fresh list arrives")
        XCTAssertEqual(posts(ta).count, 1)
    }

    func testAnAnswerIsReservedBeforeItGoesAndSurvivesARelaunch() async throws {
        let backend = InMemoryHostLocalState()
        let factory = FakeTransportFactory { _ in { request in
            if request.httpMethod == "POST" { throw TransportError.timedOut }
            return (200, Data())
        } }
        func make() -> HostConnection {
            HostConnection(credentials: credentials(name: "A", fingerprint: String(repeating: "d", count: 64)),
                           makeTransport: factory.factory, identity: .test, localState: backend)
        }
        let body = try Fixture.data("synthetic/ai/approvals-queue.json")
        let first = make()
        first.session.apply(.approvals, body: body, marker: first.session.loadMarker())
        first.prompts.sync()
        await first.prompts.answer(.deny, for: first.prompts.queue.card("a1b2c3d4e5f6"), at: later)
        XCTAssertEqual(first.prompts.result?.outcome, .unknown)
        // the app starts again and the agent still lists the card: it is not offered, so it cannot be sent twice
        let again = make()
        again.session.apply(.approvals, body: body, marker: again.session.loadMarker())
        again.prompts.sync()
        XCTAssertNotEqual(again.prompts.queue.head?.id, "a1b2c3d4e5f6")
        XCTAssertEqual(factory.transports.flatMap(\.sentRequests).filter { $0.httpMethod == "POST" }.count, 1)
    }

    func testAnOfferGoneFromTheLatestListIsNotAnswered() async throws {
        let (a, ta, _, _) = try connections { _ in (200, Data()) }
        a.prompts.sync()
        let shown = a.prompts.queue.card("a1b2c3d4e5f6")
        // the latest list arrived (the card was withdrawn) but the panel has not taken it in yet
        a.session.apply(.approvals, body: Data(#"{"items":[],"now":1796712160000}"#.utf8), marker: a.session.loadMarker())
        let tap = await a.prompts.answer(.deny, for: shown, at: later)
        XCTAssertEqual(tap, .ignored)
        XCTAssertEqual(posts(ta), [])
    }

    func testApprovalDoneDropsTheCardBeforeTheReload() async throws {
        let (a, ta, _, _) = try connections { _ in (200, Data()) }
        a.prompts.sync()
        let shown = a.prompts.queue.card("a1b2c3d4e5f6")
        a.session.streamOpened()
        _ = a.session.applyStream(SSEFrame(event: "state", data: String(decoding: liveStateJSON(ts: 1, evSeq: 0), as: UTF8.self)), at: Date())
        let update = a.session.applyStream(SSEFrame(event: "event", data: #"{"seq":1,"kind":"approval-done","data":{"id":"a1b2c3d4e5f6"}}"#), at: Date())
        XCTAssertTrue(update.forcedLoads.contains(.approvals))
        XCTAssertFalse(a.session.approvals?.items.contains { $0["id"]?.stringValue == "a1b2c3d4e5f6" } ?? true,
                       "withdrawn at once, not when the reload is back")
        let tap = await a.prompts.answer(.deny, for: shown, at: later)
        XCTAssertEqual(tap, .ignored, "a button still on screen answers nothing")
        XCTAssertEqual(posts(ta), [])
        a.prompts.sync()
        XCTAssertEqual(a.prompts.queue.head?.id, "b2c3d4e5f607")
    }

    func testAListSentBeforeApprovalDoneDoesNotBringTheCardBack() async throws {
        let (a, ta, _, _) = try connections { _ in (200, Data()) }
        a.prompts.sync()
        let shown = a.prompts.queue.card("a1b2c3d4e5f6")
        let staleMarker = a.session.loadMarker() // a GET goes out
        a.session.streamOpened()
        _ = a.session.applyStream(SSEFrame(event: "state", data: String(decoding: liveStateJSON(ts: 1, evSeq: 0), as: UTF8.self)), at: Date())
        _ = a.session.applyStream(SSEFrame(event: "event", data: #"{"seq":1,"kind":"approval-done","data":{"id":"a1b2c3d4e5f6"}}"#), at: Date())
        // the GET sent before the event answers with the card still in it
        XCTAssertFalse(a.session.apply(.approvals, body: try Fixture.data("synthetic/ai/approvals-queue.json"), marker: staleMarker))
        XCTAssertFalse(a.session.approvals?.items.contains { $0["id"]?.stringValue == "a1b2c3d4e5f6" } ?? true)
        let tap = await a.prompts.answer(.deny, for: shown, at: later)
        XCTAssertEqual(tap, .ignored)
        XCTAssertEqual(posts(ta), [])
        // the reload sent after the event is taken
        XCTAssertTrue(a.session.apply(.approvals, body: try Fixture.data("synthetic/ai/approvals-queue.json"), marker: a.session.loadMarker()))
    }

    func testWaitingCountMovesTheListClockOnMonotonically() throws {
        let (a, _, _, _) = try connections { _ in (200, Data()) }
        let received = try XCTUnwrap(a.session.approvalsReceivedUptime)
        // the list's now is 1796712152260; the cards expire 1796712300000 … 1796712450000
        XCTAssertEqual(a.prompts.waitingCount(at: .distantFuture, uptime: received + 1), 4, "a phone clock far off changes nothing")
        XCTAssertEqual(a.prompts.waitingCount(uptime: received + 148), 3, "the first card expired 147.74 s after the list")
        XCTAssertEqual(a.prompts.waitingCount(uptime: received + 300), 0)
    }

    func testAnInvalidatedConnectionWritesNothing() async throws {
        let backend = InMemoryHostLocalState()
        let gate = AsyncGate()
        let factory = FakeTransportFactory { _ in { request in
            if request.httpMethod == "POST" { gate.wait() }
            return (200, Data())
        } }
        let c = HostConnection(credentials: credentials(name: "A", fingerprint: String(repeating: "e", count: 64)),
                               makeTransport: factory.factory, identity: .test, localState: backend)
        c.session.apply(.approvals, body: try Fixture.data("synthetic/ai/approvals-queue.json"), marker: c.session.loadMarker())
        c.prompts.sync()
        let answering = Task { await c.prompts.answer(.deny, for: c.prompts.queue.card("a1b2c3d4e5f6"), at: later) }
        await waitUntil("the POST is out") { factory.transports.flatMap(\.sentRequests).contains { $0.httpMethod == "POST" } }
        // the host is forgotten while its answer is on its way
        c.invalidate()
        c.localStore.removeAll()
        gate.open()
        _ = await answering.value
        XCTAssertEqual(backend.load(c.id), [:], "the forgotten host's record is not written again")
    }

    func testServerErrorIsAnUnknownOutcome() async throws {
        let (a, ta, _, _) = try connections { request in
            request.httpMethod == "POST" ? (500, Data()) : (200, Data())
        }
        a.prompts.sync()
        await a.prompts.answer(.deny, for: a.prompts.queue.card("a1b2c3d4e5f6"), at: later)
        XCTAssertEqual(a.prompts.result?.outcome, .unknown, "a 5xx may have come after the agent acted")
        XCTAssertNotEqual(a.prompts.queue.head?.id, "a1b2c3d4e5f6")
        XCTAssertEqual(posts(ta).count, 1)
    }

    func testTheNextCardAlertsAfterAnAnswer() async throws {
        let (a, _, _, _) = try connections { _ in (200, Data()) }
        XCTAssertTrue(a.prompts.sync(), "the first card alerts")
        XCTAssertFalse(a.prompts.sync(), "once")
        await a.prompts.answer(.deny, for: a.prompts.queue.card("a1b2c3d4e5f6"), at: later)
        XCTAssertTrue(a.prompts.sync(), "the card the answer brought up alerts too")
    }

    func testHighRiskFirstTapSendsNothing() async throws {
        let (a, ta, _, _) = try connections { _ in (200, Data()) }
        a.prompts.sync()
        let now = later
        let first = await a.prompts.answer(.allow, for: a.prompts.queue.card("a1b2c3d4e5f6"), at: now)
        XCTAssertEqual(first, .armed)
        XCTAssertEqual(posts(ta), [])
        await a.prompts.answer(.allow, for: a.prompts.queue.card("a1b2c3d4e5f6"), at: now.addingTimeInterval(1))
        XCTAssertEqual(posts(ta), ["/api/approvals/a1b2c3d4e5f6?decision=allow"])
        XCTAssertEqual(a.prompts.result?.message, "Allowed Bash")
    }

    func testUnavailableListClearsCards() throws {
        let (a, _, _, _) = try connections { _ in (200, Data()) }
        a.prompts.sync()
        XCTAssertNotNil(a.prompts.queue.head)
        a.session.markUnavailable(.approvals)
        a.prompts.sync()
        XCTAssertNil(a.prompts.queue.head)
    }
}

final class CodingSessionTests: XCTestCase {
    func feed() throws -> WorkFeed {
        WorkFeed(try AgentStateDecoder.decode(JSONValue.self, from: Fixture.data("synthetic/ai/work-sessions.json")))
    }

    func testDecodesSessionsAndCounts() throws {
        let f = try feed()
        XCTAssertEqual(f.sessions.count, 6)
        let claude = try XCTUnwrap(f.sessions.first)
        XCTAssertEqual(claude.agent, .claude)
        XCTAssertEqual(claude.model, "claude-opus-5-5")
        XCTAssertEqual(claude.totalTokens, 1_843_000)
        XCTAssertEqual(try XCTUnwrap(claude.contextUse), 0.48, accuracy: 0.0001)
        XCTAssertTrue(claude.hasConversation)
        XCTAssertEqual(f.counts, WorkFeed.Counts(working: 2, waiting: 1, idle: 3))
        XCTAssertEqual(f.ordered.map(\.id).prefix(4), ["codex:fixture-rollout-2", "workbuddy:fixture-5",
                                                       "claude:fixture-session-1", "cursor:fixture-3"])
        XCTAssertEqual(WorkFeed(try AgentStateDecoder.decode(JSONValue.self, from: Fixture.data("stock-0.10.19/state/work.json"))).sessions, [])
    }

    func testFinishAndWaitingTransitions() {
        var watch = SessionTransitions()
        let busy = CodingSession(id: "claude:1", tool: "claude", name: "app", status: "busy")
        XCTAssertEqual(watch.observe(WorkFeed(sessions: [busy]), agentNow: 1000), [], "the first feed only learns")
        var idle = busy
        idle.status = "idle"
        XCTAssertEqual(watch.observe(WorkFeed(sessions: [idle]), agentNow: 2000), [.finished(idle)])
        XCTAssertEqual(watch.observe(WorkFeed(sessions: [idle]), agentNow: 3000), [], "once")
        var waiting = idle
        waiting.status = "waiting"
        XCTAssertEqual(watch.observe(WorkFeed(sessions: [waiting]), agentNow: 4000), [.waiting(waiting)])
        // a session first seen idle is not a finish
        let fresh = CodingSession(id: "claude:2", tool: "claude", status: "idle")
        XCTAssertEqual(watch.observe(WorkFeed(sessions: [waiting, fresh]), agentNow: 5000), [])
    }

    func testCodexFinishesByCompletionTime() {
        var watch = SessionTransitions()
        var codex = CodingSession(id: "codex:1", tool: "codex", status: "busy", codexCompletedAt: 500)
        XCTAssertEqual(watch.observe(WorkFeed(sessions: [codex]), agentNow: 1000), [], "an older completion is not announced")
        codex.codexCompletedAt = 1500 // finished a turn while another one already started
        XCTAssertEqual(watch.observe(WorkFeed(sessions: [codex]), agentNow: 2000), [.finished(codex)])
        XCTAssertEqual(watch.observe(WorkFeed(sessions: [codex]), agentNow: 3000), [])
    }

    func testWorkBuddyFailedAndCompleted() {
        var watch = SessionTransitions()
        var wb = CodingSession(id: "workbuddy:1", tool: "workbuddy", status: "busy")
        _ = watch.observe(WorkFeed(sessions: [wb]), agentNow: 0)
        wb.status = "failed"
        XCTAssertEqual(watch.observe(WorkFeed(sessions: [wb]), agentNow: 1), [.failed(wb)])
        wb.status = "busy"
        _ = watch.observe(WorkFeed(sessions: [wb]), agentNow: 2)
        wb.status = "completed"
        XCTAssertEqual(watch.observe(WorkFeed(sessions: [wb]), agentNow: 3), [.finished(wb)])
    }

    func testConversation() throws {
        let c = SessionConversation(try AgentStateDecoder.decode(JSONValue.self, from: Fixture.data("synthetic/ai/conversation.json")))
        XCTAssertTrue(c.enabled)
        XCTAssertEqual(c.messages.map(\.role), ["user", "assistant"])
        XCTAssertEqual(c.steps.last?.running, true)
        XCTAssertFalse(SessionConversation(try AgentStateDecoder.decode(JSONValue.self, from: Fixture.data("synthetic/ai/conversation-off.json"))).enabled)
        XCTAssertEqual(SessionConversation.path(for: "claude:a b"), "/api/work/conversation?id=claude%3Aa%20b")
    }

    func t3Feed() throws -> WorkFeed {
        WorkFeed(try AgentStateDecoder.decode(JSONValue.self, from: Fixture.data("synthetic/ai/work-t3.json")))
    }

    func testT3RowsDecodeAndUnknownToolsAndStatusesStay() throws {
        let f = try t3Feed()
        XCTAssertEqual(f.sessions.count, 10, "no row is dropped, whatever its tool or status")
        let busy = try XCTUnwrap(f.sessions.first { $0.id == "t3:fixture-thread-busy" })
        XCTAssertEqual(busy.agent, .t3)
        XCTAssertEqual(busy.agent.name, "T3 Code")
        XCTAssertEqual(busy.project, "release-tools")
        XCTAssertEqual(busy.model, "gpt-6.1-terra")
        XCTAssertEqual(busy.title, "Build preview")
        XCTAssertNil(busy.pid)
        XCTAssertFalse(busy.hasConversation)
        XCTAssertEqual(busy.activity, .working)
        XCTAssertNil(try XCTUnwrap(f.sessions.first { $0.id == "t3:fixture-thread-done" }).title, "titles only when shared")
        XCTAssertEqual(try XCTUnwrap(f.sessions.first { $0.id == "t3:fixture-thread-unknown" }).activity, .unknown)
        let future = try XCTUnwrap(f.sessions.first { $0.id == "future:fixture-1" })
        XCTAssertEqual(future.agent, .other)
        XCTAssertEqual(future.activity, .unknown)
        XCTAssertEqual(future.summaryName, "A tool this app does not know")
        XCTAssertEqual(f.ordered.last?.id, "future:fixture-1")
        XCTAssertEqual(CodingAgent(tool: "t3"), .t3)
        XCTAssertEqual(CodingAgent(source: "t3"), .other, "approval sources are matched as before")
    }

    func testLayoutOptionFallsBackToGrid() {
        XCTAssertEqual(SessionsLayout(option: nil), .grid)
        XCTAssertEqual(SessionsLayout(option: "grid"), .grid)
        XCTAssertEqual(SessionsLayout(option: "list"), .list)
        XCTAssertEqual(SessionsLayout(option: "summary"), .summary)
        XCTAssertEqual(SessionsLayout(option: "Summary"), .grid, "the wire values match exactly, like the panel")
        XCTAssertEqual(SessionsLayout(option: "List"), .grid)
        XCTAssertEqual(SessionsLayout(option: "mosaic"), .grid)
        XCTAssertEqual(SessionsLayout(option: ""), .grid)
    }

    func testSummaryCountsAndActionOrder() throws {
        let summary = SessionsSummary(try t3Feed())
        XCTAssertEqual(summary.running, 2, "busy only")
        XCTAssertEqual(summary.needsInput, 2)
        XCTAssertEqual(summary.finished, 3, "completed, failed and stopped")
        XCTAssertEqual(summary.actions.map(\.id), [
            "codex:fixture-rollout-2", "t3:fixture-thread-waiting",
            "t3:fixture-thread-failed", "t3:fixture-thread-done", "t3:fixture-thread-stopped",
        ], "needs input first, then finished, newest first in each")
        XCTAssertEqual(summary.actions[1].summaryName, "release-tools")
        // a stock agent's feed: no finished rows, nothing new
        let stock = SessionsSummary(try feed())
        XCTAssertEqual(stock.running, 1)
        XCTAssertEqual(stock.needsInput, 1)
        let empty = SessionsSummary(WorkFeed(sessions: []))
        XCTAssertEqual([empty.running, empty.needsInput, empty.finished], [0, 0, 0])
        XCTAssertTrue(empty.actions.isEmpty)
    }

    func testSummaryShowsOnlyCountsAtTheSmallestSize() {
        XCTAssertTrue(SessionsSummary.countsOnly(w: 3, h: 2))
        XCTAssertTrue(SessionsSummary.countsOnly(w: 2, h: 2))
        XCTAssertFalse(SessionsSummary.countsOnly(w: 4, h: 2))
        XCTAssertFalse(SessionsSummary.countsOnly(w: 3, h: 3))
        XCTAssertFalse(SessionsSummary.countsOnly(w: 7, h: 6))
    }

    func testFinishSettings() {
        let s = FinishAlertSettings(config: .object(["display": .object(["finishToast": .bool(false), "finishToastSec": .number(99)])]))
        XCTAssertFalse(s.toast)
        XCTAssertEqual(s.seconds, 30)
        XCTAssertTrue(FinishAlertSettings(config: nil).toast)
    }
}

final class QuotaTests: XCTestCase {
    func report() throws -> QuotaReport {
        QuotaReport(try AgentStateDecoder.decode(JSONValue.self, from: Fixture.data("synthetic/ai/quotas.json")))
    }

    func testDecodesProvidersAndOverview() throws {
        let r = try report()
        XCTAssertEqual(r.providers.map(\.id), ["claude", "codex", "claude@work", "antigravity", "ollama"])
        XCTAssertEqual(r.providers[0].limits.map(\.label), ["5-hour session", "Weekly", "Weekly · Opus"])
        XCTAssertEqual(r.providers[1].codex?.model, "gpt-6.2")
        XCTAssertEqual(r.providers[3].error, "Antigravity is not running")
        XCTAssertEqual(r.providers[2].family, "claude")
        XCTAssertEqual(r.overview?.totalCost ?? 0, 137.42, accuracy: 0.001)
        XCTAssertEqual(r.overview?.topModels.count, 2)
        let empty = QuotaReport(try AgentStateDecoder.decode(JSONValue.self, from: Fixture.data("stock-0.10.19/state/quotas.json")))
        XCTAssertEqual(empty.providers, [])
        XCTAssertNil(empty.overview)
    }

    func testWantedProviders() throws {
        let r = try report()
        let shared = QuotaReport.wanted(options: .null, config: nil)
        XCTAssertEqual(r.providers(wanted: shared).map(\.id), ["claude", "codex", "claude@work", "antigravity"], "Ollama is off by default")
        XCTAssertEqual(r.providers(wanted: ["claude@work"]).map(\.id), ["claude@work"])
        let config: JSONValue = .object(["codexBar": .object(["providers": .array([.string("ollama")])])])
        XCTAssertEqual(QuotaReport.wanted(options: .null, config: config), ["ollama"])
        XCTAssertEqual(QuotaReport.wanted(options: .object(["providers": .array([.string("codex")])]), config: config), ["codex"])
    }

    func testPace() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        func limit(_ percent: Double, elapsed: Double) -> QuotaLimit {
            QuotaLimit(label: "5h", percent: percent,
                       resetsAt: Int64((start.timeIntervalSince1970 + 18000 * (1 - elapsed)) * 1000), windowSec: 18000)
        }
        XCTAssertEqual(limit(100, elapsed: 0.5).pace(at: start)?.kind, .over)
        XCTAssertEqual(limit(100, elapsed: 0.5).pace(at: start)?.text, "Limit reached")
        XCTAssertEqual(limit(30, elapsed: 0.02).pace(at: start)?.kind, .calm)
        let fast = limit(80, elapsed: 0.5).pace(at: start)
        XCTAssertEqual(fast?.kind, .over)
        XCTAssertEqual(fast?.text, "Full in 37m")
        // above the straight line the forecast always reaches 100 % before the reset, so "Full in" wins over "ahead"
        XCTAssertEqual(limit(45, elapsed: 0.3).pace(at: start)?.kind, .over)
        XCTAssertEqual(limit(10, elapsed: 0.5).pace(at: start)?.kind, .calm)
        XCTAssertEqual(limit(48, elapsed: 0.5).pace(at: start)?.kind, .onPace)
        XCTAssertEqual(try XCTUnwrap(limit(50, elapsed: 0.5).pace(at: start)?.elapsed), 0.5, accuracy: 0.0001)
        XCTAssertNil(QuotaLimit(label: "x", percent: 10).pace(at: start))
    }

    func testRingAndPaging() throws {
        let r = try report()
        let ring = QuotaRingChoice(options: .object(["provider": .string("codex"), "limit": .string("1")]))
        let picked = try XCTUnwrap(ring.pick(r))
        XCTAssertEqual(picked.0.id, "codex")
        XCTAssertEqual(picked.1?.label, "Weekly")
        XCTAssertNil(QuotaRingChoice(options: .object(["provider": .string("codex"), "limit": .number(5)])).pick(r)?.1)
        XCTAssertNil(QuotaRingChoice(options: .object(["provider": .string("grok")])).pick(r))
        XCTAssertEqual(QuotaRingChoice(options: .null).provider, "claude")

        let paging = QuotaPaging(options: .object(["pageSize": .number(2), "rotateInterval": .number(8)]), config: nil)
        XCTAssertEqual(paging.window(count: 5, at: Date(timeIntervalSince1970: 0)), 0..<2)
        XCTAssertEqual(paging.window(count: 5, at: Date(timeIntervalSince1970: 8)), 2..<4)
        XCTAssertEqual(paging.window(count: 5, at: Date(timeIntervalSince1970: 16)), 4..<5)
        XCTAssertEqual(paging.window(count: 5, at: Date(timeIntervalSince1970: 24)), 0..<2)
        let all = QuotaPaging(options: .object(["pageSize": .number(0)]), config: nil)
        XCTAssertEqual(all.window(count: 5, at: Date()), 0..<5)
        let still = QuotaPaging(options: .object(["rotate": .bool(false)]), config: nil)
        XCTAssertEqual(still.interval, 0)
        XCTAssertEqual(still.window(count: 5, at: Date(timeIntervalSince1970: 100)), 0..<2)
        XCTAssertTrue(paging.sessionDetails)
        XCTAssertFalse(paging.showOverview)
    }

    func testLlamaSwap() throws {
        let s = try JSONDecoder().decode(LlamaSwapStatus.self, from: Fixture.data("synthetic/ai/llamaswap.json"))
        XCTAssertTrue(s.connected)
        XCTAssertEqual(s.loadedModels, ["qwen3-coder-30b", "gemma-4-12b"])
        XCTAssertEqual(s.inflightRequests.first?.model, "qwen3-coder-30b")
        XCTAssertEqual(s.todayRequests, 132)
        let unset = try JSONDecoder().decode(LlamaSwapStatus.self, from: Fixture.data("synthetic/ai/llamaswap-unset.json"))
        XCTAssertFalse(unset.connected)
        XCTAssertEqual(unset.configured, false)
    }

    func testFormats() {
        XCTAssertEqual(QuotaFormat.tokens(1_843_000), "1.8M")
        XCTAssertEqual(QuotaFormat.tokens(34_500), "34.5k")
        XCTAssertEqual(QuotaFormat.tokens(nil), "—")
        XCTAssertEqual(QuotaFormat.duration(ms: 3_600_000 * 26), "1d 2h")
        XCTAssertEqual(QuotaFormat.duration(ms: 30_000), "<1m")
    }
}

/// The answers and events a stock 0.10.19 agent gave for two synthetic Claude Code hook requests
/// (`Fixtures/stock-0.10.19/ai/README.md`).
final class StockApprovalFixtureTests: XCTestCase {
    func testStockCardsDriveTheQueue() throws {
        let list = try AgentStateDecoder.decode(ApprovalList.self, from: Fixture.data("stock-0.10.19/ai/approvals-two-cards.json"))
        let received = Date(timeIntervalSince1970: TimeInterval(try XCTUnwrap(list.now)) / 1000)
        var q = ApprovalQueue()
        q.tapGrace = 0
        XCTAssertTrue(q.apply(list, receivedAt: received))
        let bash = try XCTUnwrap(q.head)
        XCTAssertEqual(bash.id, "6f4bde740cf0")
        XCTAssertEqual(bash.tool, "Run a command")
        XCTAssertTrue(bash.highRisk)
        XCTAssertFalse(bash.offersAlways)
        XCTAssertEqual(q.cards.count, 2)
        // the stock agent refused `always` on this card (404): the phone does not even send it
        XCTAssertEqual(q.tap(.always, on: q.card(bash.id), at: received), .ignored)
        XCTAssertEqual(q.tap(.allow, on: q.card(bash.id), at: received), .armed)
        let allow = q.tap(.allow, on: q.card(bash.id), at: received.addingTimeInterval(1))
        XCTAssertEqual(allow, .send(.init(card: q.card(bash.id), decision: .allow)))
        q.finish(.init(card: q.card(bash.id), decision: .allow), .accepted, at: received.addingTimeInterval(1))
        // the stock agent answered a second allow with 404; the phone never sends one
        XCTAssertEqual(q.tap(.allow, on: q.card(bash.id), at: received.addingTimeInterval(2)), .ignored)

        let question = try XCTUnwrap(q.head)
        XCTAssertEqual(question.kind, .question)
        XCTAssertEqual(question.options.map(\.value), ["SQLite", "PostgreSQL"])
        XCTAssertTrue(question.offersText)
        XCTAssertFalse(question.offersSkip)
        let typed = q.tap(.answer("use redis & lua"), on: q.card(question.id), at: received.addingTimeInterval(3))
        XCTAssertEqual(typed, .send(.init(card: q.card(question.id), decision: .answer("use redis & lua"))))
        if case let .send(ticket) = typed {
            // the exact request the stock agent took with 200
            XCTAssertEqual(ticket.path, "/api/approvals/f28148f6f83a?decision=answer&value=use%20redis%20%26%20lua")
        }
    }

    func testStockEventsAndWithdrawal() throws {
        let answered = try JSONDecoder().decode([PanelEvent].self, from: Fixture.data("stock-0.10.19/ai/events-answered.json"))
        XCTAssertEqual(answered.map(\.kind), ["approval", "approval", "approval-done", "approval-done"])
        XCTAssertEqual(answered.last?.data?["id"]?.stringValue, "f28148f6f83a")
        let withdrawn = try JSONDecoder().decode([PanelEvent].self, from: Fixture.data("stock-0.10.19/ai/events-withdrawn.json"))
        XCTAssertEqual(withdrawn.map(\.kind), ["approval", "approval-done"])
        // after approval-done the list reload is empty: the card leaves the phone
        var q = ApprovalQueue()
        let two = try AgentStateDecoder.decode(ApprovalList.self, from: Fixture.data("stock-0.10.19/ai/approvals-two-cards.json"))
        q.apply(two, receivedAt: Date(timeIntervalSince1970: 1_796_727_562.7))
        let empty = try AgentStateDecoder.decode(ApprovalList.self, from: Fixture.data("stock-0.10.19/ai/approvals-empty.json"))
        XCTAssertFalse(q.apply(empty, receivedAt: Date(timeIntervalSince1970: 1_796_727_582.6)))
        XCTAssertNil(q.head)
        XCTAssertFalse(SessionConversation(try AgentStateDecoder.decode(JSONValue.self, from: Fixture.data("stock-0.10.19/ai/conversation-off.json"))).enabled)
        let llama = try JSONDecoder().decode(LlamaSwapStatus.self, from: Fixture.data("stock-0.10.19/ai/llamaswap-unset.json"))
        XCTAssertEqual(llama.configured, false)
    }
}

/// The Summary follows the rows the agent sends, on the stream and on the polling path: several threads of one project
/// each count, and a dropped stream hands the feed to polling.
@MainActor
final class SessionsFeedLiveTests: XCTestCase {
    final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var _value: String
        init(_ value: String) { _value = value }
        var value: String {
            get { lock.lock(); defer { lock.unlock() }; return _value }
            set { lock.lock(); _value = newValue; lock.unlock() }
        }
    }

    static func row(_ id: String, _ status: String, since: Int64, project: String = "release-tools") -> String {
        #"{"id":"t3:\#(id)","tool":"t3","name":"\#(project)","project":"\#(project)","status":"\#(status)","since":\#(since),"pid":null,"model":"gpt-6.1-terra"}"#
    }

    static func feed(_ rows: [String]) -> String { #"{"sessions":["# + rows.joined(separator: ",") + "]}" }

    func counts(_ connection: HostConnection) -> [Int] {
        let s = SessionsSummary(WorkFeed(connection.session.work))
        return [s.running, s.needsInput, s.finished]
    }

    func testTwoThreadsOfOneProjectEachCount() throws {
        let feed = WorkFeed(try AgentStateDecoder.decode(JSONValue.self, from: Fixture.data("synthetic/ai/work-t3-one-project.json")))
        let s = SessionsSummary(feed)
        XCTAssertEqual(feed.sessions.count, 4, "rows that share a project name are all kept")
        XCTAssertEqual(s.running, 2, "two busy threads in one project: Running 2")
        XCTAssertEqual(s.needsInput, 1)
        XCTAssertEqual(s.finished, 0)
        XCTAssertEqual(s.actions.map(\.id), ["t3:fixture-thread-c"])
    }

    func testALostWorkFrameIsCaughtUpWhileTheStreamStaysLive() async {
        let agent = ScriptedAgent()
        let polled = Box(Self.feed([]))
        agent.override { request in
            request.url?.path == "/api/work" ? (200, Data(polled.value.utf8)) : nil
        }
        let stream = ScriptedStream()
        agent.queue(stream)
        let policy = RetryPolicy(pollInterval: 0.05, initialBackoff: 0.1, maxBackoff: 0.2, streamLiveWindow: 0.4,
                                 streamReopenDelay: 0.05, streamInitialBackoff: 0.1, streamMaxBackoff: 0.2,
                                 refreshIntervals: [.config: 60, .approvals: 60, .quotas: 60, .work: 0.1],
                                 streamingWorkInterval: 0.3)
        let transport = FakeTransport(pin: Fixture.stockFingerprint, handler: { try agent.handle($0) },
                                      streamHandler: { try agent.openStream($0) })
        let connection = HostConnection(credentials: credentials(fingerprint: Fixture.stockFingerprint),
                                        makeTransport: { _, _ in transport }, identity: .test, policy: policy)
        connection.start()
        let pump = agent.pump(stream)
        defer { pump.cancel() }
        await waitUntil("streaming") { connection.isStreaming(at: Date()) }
        stream.send("event: work\ndata: " + Self.feed([Self.row("a", "busy", since: 1)]) + "\n\n")
        await waitUntil("1 running") { counts(connection) == [1, 0, 0] }

        // The next feed is lost on the way (a line longer than the parser keeps); the agent will not send it again
        // until it changes, and state frames keep the stream live.
        let rows = [Self.row("a", "busy", since: 2), Self.row("b", "busy", since: 3), Self.row("c", "waiting", since: 4)]
        polled.value = Self.feed(rows)
        stream.send("event: work\ndata: " + Self.feed(rows) + String(repeating: " ", count: SSEParser.maxLineBytes) + "\n\n")
        await waitUntil("caught up from /api/work", timeout: 3) { counts(connection) == [2, 1, 0] }
        XCTAssertTrue(connection.isStreaming(at: Date()), "the stream stayed live meanwhile")
        connection.stop()
    }

    func testTheSummaryFollowsStreamFramesThenPollsThenTheNextStream() async {
        let agent = ScriptedAgent()
        let polled = Box(Self.feed([]))
        agent.override { request in
            request.url?.path == "/api/work" ? (200, Data(polled.value.utf8)) : nil
        }
        let first = ScriptedStream()
        agent.queue(first)
        let policy = RetryPolicy(pollInterval: 0.05, initialBackoff: 0.1, maxBackoff: 0.2, streamLiveWindow: 0.4,
                                 streamReopenDelay: 0.05, streamInitialBackoff: 0.1, streamMaxBackoff: 0.2,
                                 refreshIntervals: [.config: 60, .approvals: 60, .quotas: 60, .work: 0.1])
        let transport = FakeTransport(pin: Fixture.stockFingerprint, handler: { try agent.handle($0) },
                                      streamHandler: { try agent.openStream($0) })
        let connection = HostConnection(credentials: credentials(fingerprint: Fixture.stockFingerprint),
                                        makeTransport: { _, _ in transport }, identity: .test, policy: policy)
        connection.start()
        var pump = agent.pump(first)
        defer { pump.cancel() }
        await waitUntil("streaming") { connection.isStreaming(at: Date()) }

        // On the stream: two busy threads and a waiting one, all in one project.
        func work(_ stream: ScriptedStream, _ json: String) { stream.send("event: work\ndata: " + json + "\n\n") }
        work(first, Self.feed([Self.row("a", "busy", since: 3), Self.row("b", "busy", since: 2), Self.row("c", "waiting", since: 1)]))
        await waitUntil("2 running, 1 waiting") { counts(connection) == [2, 1, 0] }
        work(first, Self.feed([Self.row("a", "completed", since: 4), Self.row("b", "busy", since: 2), Self.row("c", "busy", since: 5)]))
        await waitUntil("the next frame replaces the rows") { counts(connection) == [2, 0, 1] }

        // The stream drops and cannot reconnect: the feed is polled.
        pump.cancel()
        first.breakConnection()
        polled.value = Self.feed([Self.row("a", "completed", since: 4), Self.row("b", "failed", since: 6), Self.row("c", "waiting", since: 7)])
        await waitUntil("polled rows", timeout: 3) { counts(connection) == [0, 1, 2] }

        // A new stream takes over again and its frames win.
        let second = ScriptedStream()
        agent.queue(second)
        pump = agent.pump(second)
        await waitUntil("streaming again", timeout: 3) { connection.isStreaming(at: Date()) }
        work(second, Self.feed([Self.row("a", "busy", since: 8), Self.row("b", "busy", since: 9), Self.row("c", "busy", since: 10)]))
        await waitUntil("3 running from the new stream") { counts(connection) == [3, 0, 0] }
        connection.stop()
    }
}
