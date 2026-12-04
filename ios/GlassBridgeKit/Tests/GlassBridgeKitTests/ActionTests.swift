import Foundation
import Testing
@testable import GlassBridgeKit

private func action(_ name: String, _ args: [String: JSONValue]) -> PhoneAction {
    PhoneAction(id: "a1", name: name, args: args)
}

@Suite struct ActionTests {
    @Test func navigateBuildsMapsURLWithEncodedDestination() throws {
        let command = try decodeAction(action("navigate", [
            "destination": .string("Main St & 5th"),
            "mode": .string("walking"),
        ]))
        #expect(command == .navigate(URL(string: "maps://?daddr=Main%20St%20%26%205th&dirflg=w")!))
    }

    @Test func navigateDrivingAndTransitFlags() throws {
        let driving = try decodeAction(action("navigate", ["destination": .string("Here")]))
        #expect(driving == .navigate(URL(string: "maps://?daddr=Here&dirflg=d")!))
        let transit = try decodeAction(action("navigate", ["destination": .string("Here"), "mode": .string("transit")]))
        #expect(transit == .navigate(URL(string: "maps://?daddr=Here&dirflg=r")!))
    }

    @Test func callNormalizesNumber() throws {
        let command = try decodeAction(action("call", ["number": .string("+1 (555) 123-4567")]))
        #expect(command == .call(URL(string: "tel:+15551234567")!))
    }

    @Test func callRejectsLetters() {
        #expect(throws: ActionError.self) {
            try decodeAction(action("call", ["number": .string("12ab")]))
        }
    }

    @Test func openURLRejectsJavascript() {
        #expect(throws: ActionError.self) {
            try decodeAction(action("open_url", ["url": .string("javascript:alert(1)")]))
        }
    }

    @Test func alarmParsesTime() throws {
        let command = try decodeAction(action("set_alarm", ["time": .string("07:30")]))
        #expect(command == .alarm(hour: 7, minute: 30, label: nil))
    }

    @Test func timerRejectsZeroSeconds() {
        #expect(throws: ActionError.self) {
            try decodeAction(action("set_timer", ["seconds": .number(0)]))
        }
    }

    @Test func unknownActionThrows() {
        #expect(throws: ActionError.self) {
            try decodeAction(action("launch_missiles", [:]))
        }
    }

    @Test func summaryNamesTheCallNumber() throws {
        let command = try decodeAction(action("call", ["number": .string("+15551234567")]))
        #expect(actionSummary(command) == "call +15551234567")
    }
}
