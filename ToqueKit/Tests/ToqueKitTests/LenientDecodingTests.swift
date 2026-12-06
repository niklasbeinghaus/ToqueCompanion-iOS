import XCTest
@testable import ToqueKit

final class LenientDecodingTests: XCTestCase {
    func testWrongTypedOptionalFieldDoesNotFailTheObject() throws {
        let json = #"{"protocol":1,"revision":7,"robot":{"id":"a1b2c3d4e5f6"},"machine":{"link":"READY","tempC":"hot","weightG":12}}"#
        let state = try JSONDecoder().decode(StateWire.self, from: Data(json.utf8))
        XCTAssertEqual(state.revision, 7)
        XCTAssertEqual(state.robot.id, "a1b2c3d4e5f6")
        XCTAssertEqual(state.machine.tempC, 0, "wrong type takes the default")
        XCTAssertEqual(state.machine.weightG, 12, "the right fields around it are kept")
    }

    func testAbsentScheduleDecodesAsNil() throws {
        let state = try JSONDecoder().decode(StateWire.self, from: Data(#"{"revision":1}"#.utf8))
        XCTAssertNil(state.schedule)
    }

    func testUnknownFieldsAreIgnored() throws {
        let json = #"{"revision":2,"futureThing":{"a":[1,2]},"machine":{"link":"READY","newFlag":true}}"#
        let state = try JSONDecoder().decode(StateWire.self, from: Data(json.utf8))
        XCTAssertEqual(state.revision, 2)
        XCTAssertEqual(state.machine.link, "READY")
    }

    func testEmptyObjectGivesDefaults() throws {
        let state = try JSONDecoder().decode(StateWire.self, from: Data("{}".utf8))
        XCTAssertEqual(state.revision, 0)
        XCTAssertEqual(state.machine.link, "OFFLINE")
        XCTAssertEqual(state.robot.language, "fr")
    }

    func testMalformedArrayElementIsDroppedNotTheArray() throws {
        let json = #"{"entries":[{"seq":1,"text":"a"},"garbage",{"seq":3,"text":"c"}],"lastSeq":3}"#
        let page = try JSONDecoder().decode(JournalPage.self, from: Data(json.utf8))
        XCTAssertEqual(page.entries.map(\.seq), [1, 3])
        XCTAssertEqual(page.lastSeq, 3)
    }

    func testNullFieldTakesDefault() throws {
        let json = #"{"robot":{"id":null,"name":"Chef"}}"#
        let state = try JSONDecoder().decode(StateWire.self, from: Data(json.utf8))
        XCTAssertEqual(state.robot.id, "")
        XCTAssertEqual(state.robot.name, "Chef")
    }
}
