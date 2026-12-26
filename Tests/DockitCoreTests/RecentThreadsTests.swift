import Foundation
import XCTest
@testable import DockitCore

final class RecentThreadsTests: XCTestCase {
    private typealias Query = RecentThreads.Query
    private let a = "019aaef2-c9d4-7c08-9991-11b9f1cb1234"
    private let b = "019aaef2-c9d4-7c08-9991-11b9f1cb5678"
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func thread(_ id: String, _ changes: [String: Any] = [:]) -> [String: Any] {
        let base: [String: Any] = [
            "id": id, "updatedAt": 1_799_990_000, "ephemeral": false, "source": "appServer",
            "name": "修复窗口切换", "cwd": "/private/project", "path": "/private/thread.jsonl",
            "preview": "private prompt", "status": ["type": "active", "activeFlags": ["waitingOnApproval"]],
            "sessionId": b, "turns": [Any](), "gitInfo": ["branch": "private-branch"]
        ]
        return base.merging(changes) { _, replacement in replacement }
    }

    private func response(_ result: [String: Any], id: Int = 7) -> Data {
        try! JSONSerialization.data(withJSONObject: ["id": id, "result": result])
    }

    private func rows(_ input: [Any], showNames: Bool = false) throws -> [RecentThreads.Row] {
        let query = Query.list(showNames: showNames)
        guard case .rows(let rows) = query.reply(response(["data": input]), id: 7, now: now) else {
            throw NSError(domain: "ThreadFixture", code: 1)
        }
        return rows
    }

    func testRequestsStayReadOnlyAndRestricted() throws {
        let list = try XCTUnwrap(Query.list(showNames: false).request(id: 3))
        let params = try XCTUnwrap(list["params"] as? [String: Any])
        XCTAssertEqual(list["method"] as? String, "thread/list")
        XCTAssertEqual(params["limit"] as? Int, 24)
        XCTAssertEqual(params["sortKey"] as? String, "updated_at")
        XCTAssertEqual(params["archived"] as? Bool, false)
        XCTAssertEqual(params["useStateDbOnly"] as? Bool, true)
        XCTAssertEqual(params["currentAccountOnly"] as? Bool, true)
        XCTAssertEqual(params["sourceKinds"] as? [String], ["cli", "vscode", "appServer"])
        XCTAssertNil(params["cwd"])
        XCTAssertNil(params["searchTerm"])
        let visible = try XCTUnwrap(Query.visible(a).request(id: 4)?["params"] as? [String: Any])
        XCTAssertEqual(visible["includedThreadIds"] as? [String], [a])
        XCTAssertEqual(visible["archived"] as? Bool, false)
        let read = try XCTUnwrap(Query.read(a).request(id: 5))
        XCTAssertEqual(read["method"] as? String, "thread/read")
        let readParams = try XCTUnwrap(read["params"] as? [String: Any])
        XCTAssertEqual(Set(readParams.keys), ["threadId", "includeTurns"])
        XCTAssertEqual(readParams["threadId"] as? String, a)
        XCTAssertEqual(readParams["includeTurns"] as? Bool, false)
        XCTAssertNil(Query.read(a).request(id: 2))
        XCTAssertNil(Query.list(showNames: true).request(id: 1))
    }

    func testHistoryRowsAreNotTasksAndDefaultToAnonymous() throws {
        let input = [thread(a), thread(b, ["updatedAt": 1_799_999_999, "status": ["type": "idle"]]), thread(a)]
        let list = try rows(input)
        XCTAssertEqual(list.map(\.id), [b, a])
        XCTAssertEqual(list.map(\.title), ["会话 · cb5678", "会话 · cb1234"])
        XCTAssertEqual(list.last?.time, 1_799_990_000)
        for row in list { XCTAssertEqual(Set(row.payload.keys), ["id", "time", "title"]) }
        let bytes = try JSONSerialization.data(withJSONObject: list.map(\.payload))
        let text = String(decoding: bytes, as: UTF8.self)
        for unexpected in ["private", "修复窗口", "status", "waiting", "active", "preview", "cwd", "path"] {
            XCTAssertFalse(text.contains(unexpected))
        }
        var ledger = RecentThreads()
        ledger.observeList(try rows(input, showNames: true), now: now)
        XCTAssertFalse(String(reflecting: ledger).contains("修复窗口"))
    }

    func testOnlyExplicitNamesAreShownAndNeverFallbackToPreview() throws {
        let named = try rows([thread(a, ["name": "  窗口测试  "])], showNames: true)
        XCTAssertEqual(named.first?.title, "窗口测试")
        let duplicates = try rows([thread(a), thread(b)], showNames: true)
        XCTAssertEqual(Set(duplicates.map(\.title)), ["修复窗口切换 · cb1234", "修复窗口切换 · cb5678"])
        let fallback: [Any] = [NSNull(), 7, "", "     ", "two\nlines", "unsafe\u{202E}text",
                               "/private/file", "C:\\private\\file", String(repeating: "x", count: 513)]
        for name in fallback {
            XCTAssertEqual(try rows([thread(a, ["name": name])], showNames: true).first?.title, "会话 · cb1234")
        }
        XCTAssertEqual(try rows([thread(a, ["name": String(repeating: "字", count: 90)])],
                                showNames: true).first?.title.count, 48)
    }

    func testMalformedAndNestedEntriesAreSkippedIndependently() throws {
        let invalid: [Any] = [
            NSNull(), 7, ["id": a], thread(a, ["source": ["subAgent": "review"]]),
            thread(a, ["source": "exec"]), thread(a, ["parentThreadId": b]),
            thread(a, ["archived": true]), thread(a, ["ephemeral": true]), thread(a, ["turns": ["private"]]),
            thread(a, ["updatedAt": true]), thread(a, ["updatedAt": 1_800_000_000_000]),
            thread(a, ["updatedAt": 1_800_000_006]), thread(a, ["updatedAt": -1]), thread("bad")
        ]
        let result = try rows(invalid + [thread(b, ["source": "vscode"])])
        XCTAssertEqual(result.map(\.id), [b])
        XCTAssertTrue(try rows([]).isEmpty)
    }

    func testRejectsMalformedUnexpectedAndOversizedResponses() {
        let query = Query.list(showNames: true)
        XCTAssertNil(query.reply(response(["data": [thread(a)]], id: 8), id: 7))
        XCTAssertNil(query.reply(response(["data": Array(repeating: thread(a), count: 25)]), id: 7))
        XCTAssertNil(query.reply(response(["thread": thread(a)]), id: 7))
        XCTAssertNil(query.reply(response(["data": [], "thread": thread(a)]), id: 7))
        XCTAssertNil(query.reply(Data(#"{"id":7,"result":{"data":[]},"error":{"message":"private"}}"#.utf8), id: 7))
        XCTAssertNil(query.reply(Data(#"{"id":7,"result":{"data":[]},"method":"spoof"}"#.utf8), id: 7))
        XCTAssertNil(query.reply(Data(repeating: 0, count: 2_000_001), id: 7))
    }

    func testVisibilityAndReadBothRequireMatchingId() {
        let query = Query.visible(a)
        XCTAssertEqual(query.reply(response(["data": [thread(a)]]), id: 7, now: now), .confirmed(true))
        XCTAssertEqual(query.reply(response(["data": [thread(b)]]), id: 7, now: now), .confirmed(false))
        XCTAssertEqual(query.reply(response(["data": []]), id: 7, now: now), .confirmed(false))
        let read = Query.read(a)
        XCTAssertEqual(read.reply(response(["thread": ["id": a]]), id: 7), .confirmed(true))
        XCTAssertEqual(read.reply(response(["thread": thread(b)]), id: 7), .confirmed(false))
        XCTAssertEqual(read.reply(response(["thread": thread(a, ["ephemeral": true])]), id: 7), .confirmed(false))
        XCTAssertEqual(read.reply(response(["thread": thread(a, ["turns": [1]])]), id: 7), .confirmed(false))
    }

    func testPinCanOutliveACompletedTaskAndOnlyOnePinSurvives() throws {
        var ledger = RecentThreads()
        XCTAssertFalse(ledger.pin(a, now: now))
        ledger.observeTasks([["id": a, "waiting": true]], now: now)
        ledger.observeTasks([], now: now.addingTimeInterval(4))
        XCTAssertTrue(ledger.pin(a, now: now.addingTimeInterval(5)))
        let tomorrow = now.addingTimeInterval(86_400)
        XCTAssertTrue(ledger.allows(a, now: tomorrow))
        ledger.observeList(try rows([thread(b)]), now: tomorrow)
        XCTAssertTrue(ledger.pin(b, now: tomorrow))
        XCTAssertFalse(ledger.allows(a, now: tomorrow))
        ledger.observeList([], now: tomorrow)
        XCTAssertTrue(ledger.allows(b, now: tomorrow))
        ledger.revoke(b)
        XCTAssertFalse(ledger.allows(b, now: tomorrow))
    }

    func testUnknownInvalidExpiredAndRevokedIdsCannotAuthorizeALookup() throws {
        var ledger = RecentThreads()
        for value in ["", a.uppercased(), a + "?prompt=unsafe", "codex://threads/" + a,
                      "00000000-0000-0000-0000-000000000000"] {
            ledger.observeTasks([["id": value]], now: now)
            XCTAssertFalse(ledger.pin(value, now: now))
            XCTAssertNil(Query.read(value).request(id: 3))
            XCTAssertNil(Query.visible(value).request(id: 4))
        }
        ledger.observeList(try rows([thread(a)]), now: now)
        XCTAssertFalse(ledger.allows(b, now: now))
        XCTAssertTrue(ledger.allows(a, now: now.addingTimeInterval(599)))
        XCTAssertFalse(ledger.allows(a, now: now.addingTimeInterval(600)))
        XCTAssertFalse(ledger.allows(a, now: now.addingTimeInterval(-5)))
        XCTAssertTrue(ledger.pin(a, now: now))
        XCTAssertTrue(ledger.pin(nil, now: now))
        ledger.observeList([], now: now)
        XCTAssertFalse(ledger.allows(a, now: now))
    }
}
