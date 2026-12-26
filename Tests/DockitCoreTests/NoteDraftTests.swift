import Foundation
import XCTest
@testable import DockitCore

final class NoteDraftTests: XCTestCase {
    func testDroppedLinkIsOnlyWebTextAndPreservesQueryForReview() {
        let link = "https://example.org/路径?q=代码%20段&f=x#build"
        XCTAssertEqual(NoteDraft(dropped: link, link: true)?.text, link)
        for value in ["file:///tmp/example", "warp://action/new_tab", "mailto:name@example.org",
                      "javascript:alert(1)", "http:///safe", "https://user:secret@example.org",
                      "https://example.org/\nhttps://example.com", "not a link"] {
            XCTAssertNil(NoteDraft(dropped: value, link: true), value)
        }
    }

    func testDropIsPlainTextAndNormalizesEditorLineBreaks() {
        XCTAssertEqual(NoteDraft(dropped: "Error\r\n\tat <main>\rTail", link: false)?.text, "Error\n\tat <main>\nTail")
        XCTAssertNil(NoteDraft(dropped: " \r\n", link: false))
        XCTAssertNil(NoteDraft(dropped: String(repeating: "🌁", count: 2049), link: false))
    }

    func testPreservesPlainTextAndNeverReinterpretsMarkupOrScripts() {
        let text = "  项目进展 👩🏽‍💻\r\n\t<em>待核对</em> & \"引号\"\n"
            + "tell application \"Notes\" to quit\nfile:///tmp/example\n  "
        XCTAssertEqual(NoteDraft(text)?.text, text)
    }

    func testRejectsInvisibleOnlyAndUnsafeControlCharacters() {
        for text in ["", "\t \r\n", "\u{00a0}\u{200b}\u{feff}", "a\0b", "bad\u{001B}", "bad\u{007F}"] {
            XCTAssertNil(NoteDraft(text))
        }
    }

    func testUTF16LimitMatchesTextareaAndRejectsInsteadOfTruncating() {
        let limit = NoteDraft.limit
        let full = String(repeating: "🌊", count: limit / 2)
        XCTAssertEqual(full.utf16.count, 4096)
        XCTAssertEqual(NoteDraft(full)?.text, full)
        XCTAssertNil(NoteDraft(full + "字"))
        XCTAssertNil(NoteDraft(String(repeating: "a", count: limit + 1)))
    }

    func testOnlyThreeActionsAndOpaqueUUIDsAreAccepted() {
        XCTAssertEqual(NoteRequestGate.Action(rawValue: "noteSave"), .save)
        XCTAssertEqual(NoteRequestGate.Action(rawValue: "noteCopy"), .copy)
        XCTAssertEqual(NoteRequestGate.Action(rawValue: "noteOpen"), .open)
        XCTAssertNil(NoteRequestGate.Action(rawValue: "noteScript"))
        for nonce in ["", "file:///tmp/foo", "notes://open", "arbitrary"] {
            XCTAssertNil(NoteRequestGate.Request(.open, nonce: nonce))
        }
    }

    func testReplayCannotTriggerSecondActionOrClearNewerDraft() throws {
        var gate = NoteRequestGate()
        let nonce = UUID().uuidString.lowercased()
        let save = try XCTUnwrap(NoteRequestGate.Request(.save, nonce: nonce))
        let replay = try XCTUnwrap(NoteRequestGate.Request(.copy, nonce: nonce.uppercased()))
        let other = try XCTUnwrap(NoteRequestGate.Request(.open, nonce: UUID().uuidString))
        XCTAssertEqual(gate.begin(save), .accepted)
        XCTAssertEqual(gate.active?.nonce, nonce)
        XCTAssertEqual(gate.begin(save), .duplicate)
        XCTAssertEqual(gate.begin(other), .busy)
        XCTAssertFalse(gate.finish(other, status: .opened))
        XCTAssertEqual(gate.active, save)
        XCTAssertTrue(gate.finish(save, status: .unknown))
        XCTAssertEqual(gate.begin(replay), .duplicate)
        XCTAssertEqual(gate.begin(other), .duplicate)
        let next = try XCTUnwrap(NoteRequestGate.Request(.save, nonce: UUID().uuidString))
        XCTAssertEqual(gate.begin(next), .accepted)
        XCTAssertFalse(gate.finish(save, status: .shared))
        XCTAssertEqual(gate.active, next)
        XCTAssertTrue(gate.finish(next, status: .shared))
        XCTAssertFalse(gate.finish(next, status: .shared))
        XCTAssertNil(gate.active)
    }

    func testOnlyAConfirmedShareCanFinishAsShared() throws {
        var gate = NoteRequestGate()
        let operations: [(NoteRequestGate.Action, NoteRequestGate.Status)] = [
            (.copy, .copied), (.open, .opened), (.save, .shared)
        ]
        for (action, success) in operations {
            let request = try XCTUnwrap(NoteRequestGate.Request(action, nonce: UUID().uuidString))
            XCTAssertEqual(gate.begin(request), .accepted)
            for status in [NoteRequestGate.Status.pending, .busy, .shared, .copied, .opened] where status != success {
                XCTAssertFalse(gate.finish(request, status: status))
                XCTAssertEqual(gate.active, request)
            }
            XCTAssertTrue(gate.finish(request, status: success))
        }
    }
}
