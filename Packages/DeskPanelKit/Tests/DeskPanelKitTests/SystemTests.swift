import Foundation
import XCTest
@testable import DeskPanelKit

/// S3: system widgets read Windows, Linux and macOS states and show only what each computer reports.
final class SystemStateTests: XCTestCase {
    private func state(_ path: String) throws -> AgentState {
        try AgentStateDecoder.decode(Fixture.data(path))
    }

    var linux: AgentState { get throws { try state("stock-0.10.19/system/state-linux.json") } }
    var windows: AgentState { get throws { try state("synthetic/system/state-windows.json") } }
    var windowsBare: AgentState { get throws { try state("synthetic/system/state-windows-no-sensors.json") } }
    var mac: AgentState { get throws { try state("synthetic/system/state-macos.json") } }
    var old: AgentState { get throws { try state("synthetic/system/state-pc-missing-readings.json") } }

    func testStockLinuxDecodesEveryReading() throws {
        let s = try linux
        XCTAssertEqual(s.os, "linux")
        XCTAssertEqual(s.readings.ping, PingReading(host: "1.1.1.1", ms: 6, avgMs: 7.6, lossPct: 0))
        XCTAssertNil(s.readings.privacy, "the stock Linux agent sent no privacy reading")
        XCTAssertNil(s.readings.obs)
        XCTAssertEqual(s.readings.update?.newerAgent, "0.10.20")
        let gpu = try XCTUnwrap(s.pc?.mainGPU)
        XCTAssertEqual(gpu.source, "sysfs")
        XCTAssertEqual(gpu.hotSpot, 32)
        XCTAssertEqual(gpu.memTemp, 34)
        XCTAssertEqual(gpu.fanRpm, 1031)
        XCTAssertEqual(gpu.tempMax, 100)
        XCTAssertNil(gpu.powerPct)
        XCTAssertNil(s.pc?.cpuCores)
        XCTAssertEqual(s.pc?.swapTotalGb, 8)
    }

    func testWindowsDecodesCoresPrivacyAndOBS() throws {
        let s = try windows
        XCTAssertEqual(s.pc?.cpuCores?.count, 8)
        XCTAssertEqual(s.pc?.cpuCores?[4], CPUCoreReading(number: 4, temperature: 64, clockMhz: 5140, load: 91))
        XCTAssertEqual(s.pc?.cpuCoreMaxLoad, 91)
        XCTAssertEqual(s.readings.privacy, PrivacyReading(mic: true, camera: false, micApps: ["Teams"], cameraApps: []))
        XCTAssertEqual(s.readings.obs, OBSLive(streaming: false, recording: true, recordPaused: false))
        XCTAssertNil(s.readings.update)
        XCTAssertEqual(s.pc?.allGPUs.map(\.name), ["NVIDIA GeForce RTX 4070", "Intel(R) UHD Graphics 770"])
        XCTAssertEqual(s.pc?.allGPUs.last?.integrated, true)
    }

    func testABadReadingDoesNotCostTheState() throws {
        var json = try Fixture.json("stock-0.10.19/system/state-linux.json")
        json["ping"] = "not an object"
        json["privacy"] = ["mic": "yes"]
        let s = try AgentStateDecoder.decode(JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(s.readings.ping)
        XCTAssertNil(s.readings.privacy)
        XCTAssertEqual(s.readings.update?.latest, "0.10.20")
        XCTAssertNotNil(s.pc)
    }

    func testUpdateNoticeOnlyForTheAgent() {
        XCTAssertNil(AgentUpdateNotice(latest: "0.10.20", app: true, agent: false).newerAgent, "the Android app is not this one")
        XCTAssertEqual(AgentUpdateNotice(latest: "0.10.20", app: false, agent: true).newerAgent, "0.10.20")
        XCTAssertNil(AgentUpdateNotice(latest: nil, agent: true).newerAgent)
    }

    // MARK: Metrics

    func testMetricOptions() {
        XCTAssertEqual(SystemMetric.option(.string("cputemp")), .cputemp)
        XCTAssertEqual(SystemMetric.option(.string("bogus")), .cpu)
        XCTAssertEqual(SystemMetric.option(nil), .cpu)
        let chart = SystemMetric.chartOption(.array([.string("down"), .string("up"), .string("fps"), .string("up")]))
        XCTAssertEqual(chart.metrics, [.down, .up])
        XCTAssertEqual(chart.unknown, ["fps"])
        XCTAssertEqual(SystemMetric.chartOption(.array([])).metrics, [.cpu])
    }

    func testLinuxMetricTexts() throws {
        let s = try linux
        XCTAssertEqual(SystemMetric.cpu.text(in: s).value, "5")
        XCTAssertEqual(SystemMetric.cpu.detail(in: s), "44°C")
        XCTAssertEqual(SystemMetric.ram.text(in: s).value, "20.8")
        XCTAssertEqual(SystemMetric.ram.detail(in: s), "20.8 / 30 GB")
        XCTAssertEqual(SystemMetric.swap.detail(in: s), "\(SystemFormat.swapGigabytes(s.pc?.swapUsedGb)) / 8 GB")
        XCTAssertEqual(SystemMetric.gpu.detail(in: s), "32°C · 11 W")
        XCTAssertEqual(SystemMetric.ping.text(in: s).value, "6")
        XCTAssertEqual(SystemMetric.ping.detail(in: s), "avg 7.6 ms · loss 0%")
        XCTAssertEqual(SystemMetric.gpupower.unit(in: s), "W")
        XCTAssertEqual(SystemMetric.gpupower.detail(in: s), "of 160 W limit")
        XCTAssertEqual(SystemMetric.hotspot.detail(in: s), "Edge 32° · Memory 34°")
        XCTAssertEqual(SystemMetric.cpupower.detail(in: s), "No power data")
        XCTAssertNil(SystemMetric.cpupower.value(in: s))
    }

    func testWindowsWithoutSensorsSaysWhy() throws {
        let s = try windowsBare
        XCTAssertNil(SystemMetric.cputemp.value(in: s))
        XCTAssertEqual(SystemMetric.cputemp.text(in: s).value, SystemFormat.missing)
        XCTAssertEqual(SystemMetric.cputemp.detail(in: s), "Needs LibreHardwareMonitor")
        XCTAssertEqual(SystemMetric.gpupower.value(in: s), 41, "power as a share of the limit")
        XCTAssertEqual(SystemMetric.gpupower.unit(in: s), "%")
        XCTAssertEqual(SystemMetric.gpupower.detail(in: s), "of the power limit")
        XCTAssertEqual(SystemMetric.gpu.detail(in: s), "41% power")
        XCTAssertNil(SystemMetric.swap.value(in: s))
        XCTAssertEqual(SystemMetric.swap.detail(in: s), "No swap")
        XCTAssertNil(SystemMetric.ping.value(in: s))
        XCTAssertEqual(SystemMetric.ping.detail(in: s), "Not measured on this computer")
    }

    func testAppleSiliconGPUIsLoadOnly() throws {
        let s = try mac
        XCTAssertEqual(SystemMetric.gpu.value(in: s), 18)
        XCTAssertNil(SystemMetric.gputemp.value(in: s))
        XCTAssertNil(SystemMetric.gpupower.value(in: s))
        XCTAssertEqual(SystemMetric.gpupower.detail(in: s), "No power data")
        XCTAssertEqual(SystemMetric.gputemp.detail(in: s), "Not reported by this computer", "never a Windows hint on a Mac")
        XCTAssertEqual(SystemMetric.cputemp.detail(in: s), "Apple M2 Pro")
        // integrated without shared memory figures: its own memory share
        XCTAssertEqual(GPUMemory(s.pc?.mainGPU)?.kind, .vram)
        XCTAssertEqual(SystemMetric.gpu.detail(in: s), "\(GPUMemory(s.pc?.mainGPU)!.text) memory")
    }

    func testOlderAgentAndNoSample() throws {
        let s = try old
        XCTAssertNil(s.pc?.mainGPU)
        XCTAssertEqual(SystemMetric.gpu.detail(in: s), "No GPU data")
        XCTAssertEqual(SystemMetric.vram.detail(in: s), "No GPU data")
        XCTAssertNil(SystemMetric.swap.value(in: s))
        XCTAssertNil(SystemMetric.gpu.fraction(in: s))
        let empty = AgentState()
        for metric in SystemMetric.allCases {
            XCTAssertNil(metric.value(in: empty), "\(metric)")
            XCTAssertEqual(metric.text(in: empty).value, SystemFormat.missing, "\(metric)")
        }
        XCTAssertEqual(SystemMetric.readings(of: empty), [:])
    }

    func testIntegratedGPUCountsSharedMemory() throws {
        let intel = try XCTUnwrap(windows.pc?.allGPUs.last)
        let mem = try XCTUnwrap(GPUMemory(intel))
        XCTAssertEqual(mem.kind, .shared)
        XCTAssertEqual(mem.label, "GPU memory")
        XCTAssertEqual(mem.used, 1.02, accuracy: 0.001)
        XCTAssertEqual(mem.total, 16.03, accuracy: 0.001)
        let nv = try XCTUnwrap(windows.pc?.mainGPU)
        XCTAssertEqual(GPUMemory(nv)?.kind, .vram)
        XCTAssertEqual(GPUMemory(nv)?.text, "7.4 / 12 GB")
    }

    func testGaugeLevels() throws {
        let s = try windows
        XCTAssertEqual(SystemMetric.cputemp.level(in: s), .normal, "71 °C is under the 75 °C mark")
        XCTAssertEqual(SystemMetric.hotspot.level(in: s), .normal)
        var hot = s
        hot.pc?.cpuTemp = 90
        XCTAssertEqual(SystemMetric.cputemp.level(in: hot), .critical)
        hot.pc?.cpuTemp = 80
        XCTAssertEqual(SystemMetric.cputemp.level(in: hot), .warning)
        hot.pc?.ramUsedGb = 31
        XCTAssertEqual(SystemMetric.ram.level(in: hot), .critical)
        XCTAssertEqual(try XCTUnwrap(SystemMetric.ram.fraction(in: s)), 21.6 / 31.8, accuracy: 0.0001)
    }

    func testScalesFollowHistory() throws {
        let s = try linux
        XCTAssertEqual(SystemMetric.net.maximum(in: s, history: [1_000_000, 2_000_000]), 2_300_000, accuracy: 1)
        XCTAssertEqual(SystemMetric.ping.maximum(in: s, history: [10]), 60, accuracy: 0.001)
        XCTAssertEqual(SystemMetric.ping.maximum(in: s, history: [100]), 120, accuracy: 0.001)
        XCTAssertEqual(SystemMetric.gpupower.maximum(in: s), 160)
        XCTAssertEqual(SystemMetric.ram.maximum(in: s), 30.3)
    }

    func testDownloadAndUploadShareOneScale() throws {
        var history = MetricsHistory()
        var s = try linux
        for (i, (down, up)) in [(1_000_000.0, 100_000_000.0), (2_000_000.0, 50_000_000.0)].enumerated() {
            s.pc?.netDownBps = down
            s.pc?.netUpBps = up
            history.append(MetricPoint(date: Date(timeIntervalSince1970: Double(i)), state: s))
        }
        let downTop = SystemMetric.down.maximum(in: s, history: history.scaleValues(.down))
        let upTop = SystemMetric.up.maximum(in: s, history: history.scaleValues(.up))
        XCTAssertEqual(downTop, upTop)
        XCTAssertEqual(downTop, 115_000_000, accuracy: 1)
        XCTAssertEqual(history.scaleValues(.cpu).count, 2)
    }

    func testHistoryKeepsEverySeries() throws {
        let s = try windows
        let point = MetricPoint(date: Date(timeIntervalSince1970: 0), state: s)
        XCTAssertEqual(point.cpu, 37.5)
        XCTAssertEqual(point.readings[.ping], 12)
        XCTAssertEqual(point.readings[.hotspot], 79.5)
        XCTAssertEqual(point.readings[.cpupower], 88.4)
        XCTAssertNil(point.readings[.net], "Network draws the download series")
        var history = MetricsHistory()
        for i in 0..<100 {
            var next = s
            next.pc?.cpu = Double(i)
            history.append(MetricPoint(date: Date(timeIntervalSince1970: Double(i)), state: next))
        }
        let last90 = history.series(.cpu, last: 90)
        XCTAssertEqual(last90.count, 91)
        XCTAssertEqual(last90.first?.value, 9)
        XCTAssertEqual(history.series(.net, last: 10).first?.value, s.pc?.netDownBps)
        XCTAssertTrue(history.series(.gputemp).allSatisfy { $0.value == 67 })
    }

    @MainActor
    func testSessionRecordsPingAndSensorsInHistory() throws {
        let session = HostSession(hostID: HostID("ab"))
        let s = try linux
        _ = session.applyPolled(s, ticket: session.pollTicket, at: Date(timeIntervalSince1970: 10))
        XCTAssertEqual(session.history.points.last?.readings[.ping], 6)
        XCTAssertEqual(session.history.points.last?.readings[.gputemp], 32)
    }

    func testFormats() {
        XCTAssertEqual(SystemFormat.rateText(24_783), "25 KB/s")
        XCTAssertEqual(SystemFormat.rateText(2_500_000), "2.5 MB/s")
        XCTAssertEqual(SystemFormat.rateText(250_000_000), "250 MB/s")
        XCTAssertEqual(SystemFormat.rateText(512), "512 B/s")
        XCTAssertEqual(SystemFormat.rateText(nil), "—")
        XCTAssertEqual(SystemFormat.swapGigabytes(0.03), "0.03")
        XCTAssertEqual(SystemFormat.swapGigabytes(1.86), "1.9")
        XCTAssertEqual(SystemFormat.oneDecimal(12.0), "12")
        XCTAssertEqual(SystemFormat.memory(megabytes: 148), "148 MB")
        XCTAssertEqual(SystemFormat.memory(megabytes: 4315), "4.2 GB")
        XCTAssertEqual(SystemFormat.uptime(seconds: 549_103), "Up 6 d 8 h")
        XCTAssertEqual(SystemFormat.uptime(seconds: 4 * 3600 + 720), "Up 4 h 12 min")
        XCTAssertEqual(SystemFormat.shortCPU("AMD Ryzen 5 3600 6-Core Processor"), "Ryzen 5 3600 6-Core")
        XCTAssertEqual(SystemFormat.shortCPU("Intel(R) Core(TM) i7-13700K"), "Core(TM) i7-13700K")
        XCTAssertEqual(SystemFormat.shortGPU("NVIDIA GeForce RTX 4070"), "GeForce RTX 4070")
        XCTAssertEqual(SystemFormat.shortGPU("Intel(R) UHD Graphics 770"), "UHD Graphics 770")
        XCTAssertEqual(SystemFormat.gpuSource("nvidia-smi+lhm"), "nvidia-smi + LibreHardwareMonitor")
    }

    // MARK: On air

    func testOnAirFromPrivacyOBSAndPush() throws {
        let w = try windows
        let both = OnAirModel(state: w, push: nil, options: .object([:]))
        XCTAssertTrue(both.isOn)
        XCTAssertTrue(both.mic)
        XCTAssertFalse(both.camera)
        XCTAssertEqual(both.obs, "OBS recording")
        XCTAssertEqual(both.caption, "Microphone · OBS recording · Teams")
        XCTAssertEqual(both.text, "ON AIR")

        let cameraOnly = OnAirModel(state: w, push: nil, options: .object(["source": .string("camera")]))
        XCTAssertFalse(cameraOnly.isOn)
        XCTAssertEqual(cameraOnly.caption, "Off air")

        let macCamera = OnAirModel(state: try mac, push: nil, options: .object(["source": .string("camera"), "text": .string("LIVE")]))
        XCTAssertTrue(macCamera.isOn)
        XCTAssertEqual(macCamera.text, "LIVE")
        XCTAssertEqual(macCamera.caption, "Camera · FaceTime")

        // Linux (stock) sends no privacy reading: a microphone-only sign cannot tell
        let linuxMic = OnAirModel(state: try linux, push: nil, options: .object(["source": .string("mic")]))
        XCTAssertFalse(linuxMic.isOn)
        XCTAssertEqual(linuxMic.caption, "Not detectable on this computer")

        let pushed = PushValues(version: 1, items: ["onair": .object(["data": .string("Recording podcast")])])
        let viaPush = OnAirModel(state: try linux, push: pushed, options: .object(["source": .string("push")]))
        XCTAssertTrue(viaPush.isOn)
        XCTAssertEqual(viaPush.caption, "Recording podcast")
        let off = PushValues(version: 1, items: ["onair": .object(["data": .object(["value": .string("OFF")])])])
        XCTAssertFalse(OnAirModel(state: try linux, push: off, options: .object([:])).isOn)
        let emptiedKey = OnAirModel(state: try linux, push: pushed, options: .object(["key": .string("")]))
        XCTAssertFalse(emptiedKey.isOn, "an emptied key means no pushed value")
        let meeting = OnAirModel(state: try linux, push: nil, options: .object(["title": .string("In a call")]))
        XCTAssertEqual(meeting.text, "In a call")
    }
}

/// S3: processes, apps, batteries, command output and the app console, from recorded stock answers.
final class SystemFeedTests: XCTestCase {
    func testProcessListFromStockAgent() throws {
        let list = try AgentStateDecoder.decode(ProcessList.self, from: Fixture.data("stock-0.10.19/system/procs.json"))
        XCTAssertGreaterThan(list.total, 0)
        XCTAssertNotNil(list.groupCount)
        let agent = try XCTUnwrap(list.groups.first { $0.name == "PhoneBoxAgent" })
        XCTAssertTrue(agent.locked, "the agent will not end itself")
        let top = list.top(3, by: .cpu)
        XCTAssertEqual(top.count, 3)
        XCTAssertTrue(zip(top, top.dropFirst()).allSatisfy { $0.cpu > $1.cpu || ($0.cpu == $1.cpu && $0.memMb >= $1.memMb) })
        let byMem = list.top(100, by: .mem)
        XCTAssertEqual(byMem.count, list.groups.count)
        XCTAssertTrue(zip(byMem, byMem.dropFirst()).allSatisfy { $0.memMb >= $1.memMb })
        XCTAssertEqual(list.top(0, by: .cpu), [])
    }

    func testProcessDetailAndKillAnswers() throws {
        let detail = try AgentStateDecoder.decode(ProcessDetail.self, from: Fixture.data("stock-0.10.19/system/procs-detail.json"))
        XCTAssertEqual(detail.name, "ndp-throwaway-sleep")
        XCTAssertEqual(detail.instances.count, 1)
        XCTAssertEqual(detail.instances[0].args, "3000")
        XCTAssertEqual(detail.instances[0].label(appTitle: detail.title), "3000")
        XCTAssertEqual(ProcessInstance(pid: 1, session: "fix bug", window: "w").label(appTitle: "x"), "✳ fix bug")
        XCTAssertEqual(ProcessInstance(pid: 1).label(appTitle: "App"), "App")
        let ended = try AgentStateDecoder.decode(KillResult.self, from: Fixture.data("stock-0.10.19/system/kill-pid-200.json"))
        XCTAssertEqual(ended, KillResult(killed: 1, failed: 0, error: nil))
        let gone = try AgentStateDecoder.decode(KillResult.self, from: Fixture.data("stock-0.10.19/system/kill-pid-409.json"))
        XCTAssertEqual(gone.error, "process not found")
        let off = try AgentStateDecoder.decode(KillResult.self, from: Fixture.data("synthetic/system/kill-403.json"))
        XCTAssertEqual(off.killed, 0)
        XCTAssertEqual(ProcessGroup.detailPath("my app+1"), "/api/procs/detail?name=my%20app%2B1")
        XCTAssertEqual(ProcessKillPolicy.namePath("a&b"), "/api/procs/kill?name=a%26b")
    }

    func testKillPolicyMirrorsTheAgent() throws {
        let config = try AgentStateDecoder.decode(AgentConfig.self, from: Fixture.data("stock-0.10.19/config/system.json"))
        let layout = PanelLayout(config)
        XCTAssertTrue(ProcessKillPolicy.allowed(in: layout))
        XCTAssertFalse(ProcessKillPolicy.allowed(in: nil))
        let noKill = PanelLayout(pages: [PanelPage(id: "p", title: "P", widgets: [
            PanelWidget(id: "w", type: "processes", options: .object(["allowKill": .bool(false)])),
        ])])
        XCTAssertFalse(ProcessKillPolicy.allowed(in: noKill))
        let disabledPage = PanelLayout(pages: [PanelPage(id: "p", title: "P", enabled: false, widgets: [
            PanelWidget(id: "w", type: "processes"),
        ])])
        XCTAssertFalse(ProcessKillPolicy.allowed(in: disabledPage))
        XCTAssertTrue(ProcessKillPolicy.allowed(by: .object([:])))
    }

    func testAppsListAndSearch() throws {
        let list = try AgentStateDecoder.decode(AppCatalogList.self, from: Fixture.data("stock-0.10.19/system/apps.json"))
        XCTAssertTrue(list.supported)
        XCTAssertTrue(list.canOpen)
        let options = AppsOptions(.object(["pinned": .string("Terminal, files")]))
        XCTAssertEqual(options.pinned, ["Terminal", "files"])
        XCTAssertEqual(options.title, "Apps")
        XCTAssertTrue(options.confirm)
        let sorted = list.filtered(query: "", pinned: options.pinned)
        XCTAssertEqual(sorted.prefix(2).map(\.name), ["Terminal", "Files"])
        XCTAssertEqual(list.filtered(query: "  text ", pinned: []).map(\.name), ["Text Editor"])
        XCTAssertEqual(list.filtered(query: "zzz", pinned: []), [])
        let windows = try AgentStateDecoder.decode(AppCatalogList.self, from: Fixture.data("synthetic/system/apps-windows.json"))
        XCTAssertFalse(windows.supported)
        XCTAssertEqual(CatalogApp.openPath("a b"), "/api/apps/open?id=a%20b")
    }

    func testBatteries() throws {
        let stock = try AgentStateDecoder.decode(BatteryList.self, from: Fixture.data("stock-0.10.19/system/batteries.json"))
        XCTAssertEqual(stock.devices, [])
        let list = try AgentStateDecoder.decode(BatteryList.self, from: Fixture.data("synthetic/system/batteries-windows.json"))
        XCTAssertEqual(list.devices.map(\.kind), ["headphones", "mouse", "controller"])
        XCTAssertNil(list.devices[1].charging)
        let options = BatteriesOptions(.object(["low": .number(15)]))
        XCTAssertEqual(options.low, 15)
        XCTAssertEqual(list.devices[0].level(low: 20), .good)
        XCTAssertEqual(list.devices[1].level(low: 20), .low)
        XCTAssertEqual(list.devices[2].level(low: 20), .middle)
        XCTAssertEqual(BatteriesOptions(.object([:])).title, "Batteries")
        XCTAssertTrue(BatteriesOptions(.object([:])).phone)
    }

    func testCommandOutput() throws {
        let out = try AgentStateDecoder.decode(CommandOutput.self, from: Fixture.data("stock-0.10.19/system/command.json"))
        XCTAssertEqual(out.output, "fixture-output")
        XCTAssertTrue(out.ok)
        XCTAssertTrue(out.isShort, "14 characters or fewer is shown large")
        XCTAssertFalse(CommandOutput(output: "fifteen chars!!").isShort)
        XCTAssertFalse(CommandOutput(output: "a\nb").isShort)
        XCTAssertEqual(CommandOutput.pollInterval(after: out), 5)
        XCTAssertEqual(CommandOutput.pollInterval(after: nil), 2)
        XCTAssertEqual(CommandOutput.pollInterval(after: CommandOutput(running: true)), 2)
        XCTAssertEqual(CommandOutput(running: true).displayText, "Running…")
        XCTAssertEqual(CommandOutput().displayText, "No output")
        let failed = try AgentStateDecoder.decode(CommandOutput.self, from: Fixture.data("synthetic/system/command-failed.json"))
        XCTAssertFalse(failed.ok)
        XCTAssertEqual(CommandOutput.path(page: "system", widget: "cmd", force: true), "/api/widget/system/cmd?force=true")
    }

    func testAppConsoleStates() throws {
        let linux = try AgentStateDecoder.decode(AppConsoleState.self, from: Fixture.data("stock-0.10.19/system/console-linux.json"))
        XCTAssertEqual(AppConsoleModel(answer: linux, options: .object([:])).status, .windowsOnly)
        XCTAssertEqual(AppConsoleModel(answer: nil, refused404: true, options: .object([:])).status, .notOnPhone)
        XCTAssertEqual(AppConsoleModel(answer: nil, unreachable: true, options: .object([:])).status, .unreachable)
        XCTAssertEqual(AppConsoleModel(answer: nil, options: .object([:])).status, .loading)

        let windows = try AgentStateDecoder.decode(AppConsoleState.self, from: Fixture.data("synthetic/system/console-windows.json"))
        let off = AppConsoleModel(answer: windows, options: .object([:]))
        XCTAssertEqual(off.status, .controlOff, "the widget's own Send keys option is off by default")
        XCTAssertFalse(off.keysEnabled)
        XCTAssertFalse(off.showDial)
        let on = AppConsoleModel(answer: windows, options: .object(["control": .bool(true)]))
        XCTAssertEqual(on.status, .ready)
        XCTAssertEqual(on.profile?.keys, ["Brush", "Eraser", "Undo", "Redo"])
        XCTAssertTrue(on.showDial)
        XCTAssertFalse(AppConsoleModel(answer: windows, options: .object(["control": .bool(true), "dial": .bool(false)])).showDial)
        var noProfile = windows
        noProfile.profile = nil
        XCTAssertEqual(AppConsoleModel(answer: noProfile, options: .object(["control": .bool(true)])).status, .noProfile)

        XCTAssertEqual(AppConsoleModel.statePath(page: "procs", widget: "console"), "/api/console?widget=procs%2Fconsole")
        XCTAssertEqual(AppConsoleModel.keyPath(profile: "photo", index: 2, page: "p", widget: "w"), "/api/console/photo/k2?widget=p%2Fw")
        XCTAssertEqual(AppConsoleModel.dialPath(profile: "photo", clicks: -9, page: "p", widget: "w"),
                       "/api/console/photo/dial-left?times=5&widget=p%2Fw")
        XCTAssertNil(AppConsoleModel.dialPath(profile: "photo", clicks: 0, page: "p", widget: "w"))
    }

    func testDialCountsOnlyBoundDirections() {
        var dial = DialAccumulator()
        let rightOnly = AppConsoleState.Dial(left: false, right: true, press: false)
        XCTAssertEqual(dial.add(50, dial: rightOnly), 2)
        XCTAssertEqual(dial.turned, 2, accuracy: 0.001)
        XCTAssertEqual(dial.add(-60, dial: rightOnly), 0, "left is not bound")
        dial.reset()
        XCTAssertEqual(dial.add(-48, dial: .init(left: true, right: true)), -2)
    }
}

/// S3 actions: sent once to the host whose page shows the widget, never retried, refusals explained.
@MainActor
final class SystemActionTests: XCTestCase {
    func testEndProcessIsOnePostToThisHost() async throws {
        let body = try Fixture.data("stock-0.10.19/system/kill-pid-200.json")
        let transport = FakeTransport(pin: Fixture.stockFingerprint) { _ in (200, body) }
        let connection = HostConnection(credentials: credentials(hosts: ["10.0.0.2", "10.0.0.3"]),
                                        makeTransport: { _, _ in transport }, identity: .test)
        let result = try await connection.endProcess(pid: 2_505_262)
        XCTAssertEqual(result.killed, 1)
        XCTAssertEqual(transport.sentRequests.count, 1)
        let request = try XCTUnwrap(transport.sentRequests.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://10.0.0.2:18766/api/procs/kill?pid=2505262")
        XCTAssertNil(request.value(forHTTPHeaderField: "Origin"))
    }

    func testEndProcessLostAnswerIsNotRetried() async {
        let transport = FakeTransport(pin: Fixture.stockFingerprint) { _ in throw TransportError.timedOut }
        let connection = HostConnection(credentials: credentials(hosts: ["10.0.0.2", "10.0.0.3"]),
                                        makeTransport: { _, _ in transport }, identity: .test)
        do {
            _ = try await connection.endProcesses(named: "ndp-throwaway-sleep")
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? SystemActionError, .noAnswer)
        }
        XCTAssertEqual(transport.sentRequests.count, 1, "never sent to a second address")
    }

    func testRefusalsAreExplained() async throws {
        let off = try Fixture.data("synthetic/system/kill-403.json")
        let transport = FakeTransport(pin: Fixture.stockFingerprint) { _ in (403, off) }
        let connection = HostConnection(credentials: credentials(), makeTransport: { _, _ in transport }, identity: .test)
        do {
            _ = try await connection.endProcess(pid: 1)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual((error as? SystemActionError)?.message, "Ending processes is turned off on the computer")
        }
        transport.setHandler { _ in (409, Data()) }
        do {
            try await connection.sendConsole(AppConsoleModel.keyPath(profile: "p", index: 0, page: "a", widget: "b"))
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? SystemActionError, .refused(status: 409, message: "The app in front changed"))
        }
    }

    func testForcedCommandRunIsSentOnceOnOneRoute() async throws {
        let transport = FakeTransport(pin: Fixture.stockFingerprint) { _ in throw TransportError.timedOut }
        let connection = HostConnection(credentials: credentials(hosts: ["10.0.0.2", "10.0.0.3"]),
                                        makeTransport: { _, _ in transport }, identity: .test)
        do {
            _ = try await connection.readOnce(CommandOutput.self, CommandOutput.path(page: "system", widget: "cmd", force: true))
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? HostCommandError, .noAnswer)
        }
        XCTAssertEqual(transport.sentRequests.count, 1, "a lost answer may have run the command: no second address")
        XCTAssertEqual(transport.sentRequests.first?.httpMethod, "GET")
        XCTAssertEqual(transport.sentRequests.first?.url?.query, "force=true")
    }

    func testReadsDecodeAndMayTryAnotherAddress() async throws {
        let body = try Fixture.data("stock-0.10.19/system/procs.json")
        let transport = FakeTransport(pin: Fixture.stockFingerprint) { request in
            if request.url?.host == "10.0.0.2" { throw TransportError.cannotConnect }
            return (200, body)
        }
        let connection = HostConnection(credentials: credentials(hosts: ["10.0.0.2", "10.0.0.3"]),
                                        makeTransport: { _, _ in transport }, identity: .test)
        let list = try await connection.read(ProcessList.self, ProcessList.path)
        XCTAssertFalse(list.groups.isEmpty)
        XCTAssertEqual(transport.sentRequests.map { $0.url?.host }, ["10.0.0.2", "10.0.0.3"])
        XCTAssertEqual(transport.sentRequests.last?.url?.query, "top=200")

        transport.setHandler { _ in (404, Data()) }
        do {
            _ = try await connection.read(AppConsoleState.self, AppConsoleModel.statePath(page: "x", widget: "y"))
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? HostCommandError, .refused(status: 404))
        }
    }
}
