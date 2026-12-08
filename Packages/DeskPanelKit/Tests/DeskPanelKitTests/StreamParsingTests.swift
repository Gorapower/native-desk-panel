import XCTest
@testable import DeskPanelKit

final class SSEParserTests: XCTestCase {
    func frames(_ data: Data, chunk size: Int) -> [SSEFrame] {
        var parser = SSEParser()
        var out: [SSEFrame] = []
        var index = data.startIndex
        while index < data.endIndex {
            let end = data.index(index, offsetBy: size, limitedBy: data.endIndex) ?? data.endIndex
            out += parser.feed(data[index..<end])
            index = end
        }
        return out
    }

    func testStockTranscriptParsesTheSameInAnyChunking() throws {
        let data = try Fixture.data("stock-0.10.19/sse/live.sse")
        let whole = frames(data, chunk: data.count)
        XCTAssertEqual(whole.map(\.event), ["state", "work", "state", "state", "state", "event", "event", "state", "event",
                                            "event", "state", "state", "state", "state", "state"])
        XCTAssertEqual(whole.filter { $0.event == "state" }.count, 10)
        XCTAssertEqual(whole.filter { $0.event == "event" }.count, 4)
        XCTAssertEqual(whole.filter { $0.event == "work" }.count, 1)
        for size in [1, 2, 7, 64, 1000] {
            XCTAssertEqual(frames(data, chunk: size), whole, "chunk size \(size)")
        }
        for frame in whole {
            XCTAssertNoThrow(try JSONSerialization.jsonObject(with: Data(frame.data.utf8)), "each data line is one JSON value")
        }
    }

    func testLineEndingsCommentsAndMultilineData() {
        var parser = SSEParser()
        let text = ": hello\r\nevent: a\r\ndata: 1\r\ndata:2\r\n\r\nevent: empty\n\ndata: x\rdata: y\r\r"
        XCTAssertEqual(parser.feed(Data(text.utf8)), [
            SSEFrame(event: "a", data: "1\n2"),
            SSEFrame(event: "message", data: "x\ny"),
        ], "a frame without data is not dispatched and does not leak its name")
    }

    func testACRLFSplitAcrossChunksIsOneLineEnd() {
        var parser = SSEParser()
        XCTAssertEqual(parser.feed(Data("data: a\r".utf8)), [])
        XCTAssertEqual(parser.feed(Data("\n\r\n".utf8)), [SSEFrame(event: "message", data: "a")])
    }

    func testMultibyteCharacterSplitAcrossChunks() {
        var parser = SSEParser()
        let bytes = Array("data: ünïcode ✓\n\n".utf8)
        var out: [SSEFrame] = []
        for byte in bytes { out += parser.feed(Data([byte])) }
        XCTAssertEqual(out, [SSEFrame(event: "message", data: "ünïcode ✓")])
    }

    func testAnUnfinishedFrameIsNotDispatched() {
        var parser = SSEParser()
        XCTAssertEqual(parser.feed(Data("event: state\ndata: {}\n".utf8)), [])
        parser.reset()
        XCTAssertEqual(parser.feed(Data("data: b\n\n".utf8)), [SSEFrame(event: "message", data: "b")])
    }
}

final class LiveProtocolDecodingTests: XCTestCase {
    func testStockStateCarriesVersionsAndEvents() throws {
        let state = try AgentStateDecoder.decode(Fixture.data("stock-0.10.19/state/state-ev3.json"))
        XCTAssertEqual(state.cfgVersion, "639323089383833064", "a string of digits beyond 2^53, kept exact")
        XCTAssertEqual(state.pushVersion, 1_796_712_167_225)
        XCTAssertEqual(state.evSeq, 5)
        XCTAssertEqual(state.events.map(\.seq), [4, 5])
        XCTAssertEqual(state.events.map(\.kind), ["goto", "goto"])
        XCTAssertEqual(state.events[0].data?["devices"]?.arrayValue, [.string("fixturedevice01")])
        XCTAssertEqual(state.events[1].data?["step"], .string("next"))
    }

    func testAMalformedEventDoesNotCostTheState() throws {
        let json = #"{"ts":1,"evSeq":3,"events":[{"kind":"notify"},{"seq":3,"kind":"refresh"}],"pc":null}"#
        let state = try AgentStateDecoder.decode(Data(json.utf8))
        XCTAssertEqual(state.events, [PanelEvent(seq: 3, kind: "refresh")])
    }

    func testStockResources() throws {
        let config = try AgentStateDecoder.decode(AgentConfig.self, from: Fixture.data("stock-0.10.19/state/config.json"))
        XCTAssertEqual(config.version, "639323089383833064")
        XCTAssertEqual(config.config["pages"]?.arrayValue?.count, 9)
        let push = try AgentStateDecoder.decode(PushValues.self, from: Fixture.data("stock-0.10.19/state/push.json"))
        XCTAssertEqual(push.version, 1_796_712_199_260)
        XCTAssertEqual(push.items["build"]?["data"], .string("green"))
        let approvals = try AgentStateDecoder.decode(ApprovalList.self, from: Fixture.data("stock-0.10.19/state/approvals.json"))
        XCTAssertEqual(approvals.items, [])
        XCTAssertEqual(approvals.now, 1_796_712_152_260)
        let work = try AgentStateDecoder.decode(JSONValue.self, from: Fixture.data("stock-0.10.19/state/work.json"))
        XCTAssertEqual(work["sessions"], .array([]))
        let quotas = try AgentStateDecoder.decode(JSONValue.self, from: Fixture.data("stock-0.10.19/state/quotas.json"))
        XCTAssertEqual(quotas["providers"], .array([]))
    }
}

final class DeviceIdentityTests: XCTestCase {
    func testDeviceIDsTheAgentAccepts() {
        XCTAssertTrue(ClientIdentity.isValidDeviceID("fixturedevice01"))
        XCTAssertTrue(ClientIdentity.isValidDeviceID(String(repeating: "a", count: 32)))
        XCTAssertFalse(ClientIdentity.isValidDeviceID(String(repeating: "a", count: 33)))
        XCTAssertFalse(ClientIdentity.isValidDeviceID("6f1c-11"))
        XCTAssertFalse(ClientIdentity.isValidDeviceID(""))
        XCTAssertFalse(ClientIdentity.isValidDeviceID("ünï"))
    }

    func testStoredIDsStayStable() {
        XCTAssertEqual(ClientIdentity.deviceID(stored: "abc123"), "abc123")
        XCTAssertEqual(ClientIdentity.deviceID(stored: "6F1C2B8E-1D3A-4C5B-9E7F-0A1B2C3D4E5F"),
                       "6f1c2b8e1d3a4c5b9e7f0a1b2c3d4e5f", "an earlier UUID-style id keeps its digits")
        let fresh = ClientIdentity.deviceID(stored: nil, makeNew: { UUID(uuidString: "00000000-0000-0000-0000-0000000000AB")! })
        XCTAssertEqual(fresh, "000000000000000000000000000000ab")
        XCTAssertTrue(ClientIdentity.isValidDeviceID(ClientIdentity.deviceID(stored: nil)))
    }

    func testEveryRequestIdentifiesTheDeviceAndNoneHasAnOrigin() throws {
        let identity = ClientIdentity(appVersion: "1.0", deviceID: "fixturedevice01", model: "iPhone17,3")
        let stream = try XCTUnwrap(AgentRequest.stream(host: "10.0.0.2", port: 8766, token: "FIXTURE-TOKEN-1", identity: identity))
        let poll = try XCTUnwrap(AgentRequest.state(host: "10.0.0.2", port: 8766, token: "FIXTURE-TOKEN-1", identity: identity, ev: 0))
        XCTAssertEqual(stream.url?.absoluteString, "https://10.0.0.2:8766/api/stream")
        XCTAssertEqual(poll.url?.absoluteString, "https://10.0.0.2:8766/api/state?ev=0")
        XCTAssertEqual(stream.timeoutInterval, AgentRequest.streamIdleTimeout)
        for request in [stream, poll] {
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-PhoneBox-Device"), "fixturedevice01")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-PhoneBox-Platform"), "ios")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer FIXTURE-TOKEN-1")
            XCTAssertNil(request.value(forHTTPHeaderField: "Origin"))
        }
    }
}
