// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/widgets/klipper.js`, `octoprint.js` and
// `bambu.js` (status words, time left, error lines).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

// 3D printers, read-only (the agent sends no commands to a printer):
// Klipper (`klipper`, agent 0.10.9+) `GET /api/klipper`; OctoPrint (`octoprint`, 0.10.13+) `GET /api/octoprint`, same
// record; Bambu Lab (`bambu`, 0.10.9+) `GET /api/bambu`. Shapes from `KlipperPrinterStatus`, `KlipperJob`,
// `BambuPrinterStatus` and `BambuJob`.

public enum PrinterKind: String, Sendable, CaseIterable {
    case klipper, octoprint, bambu

    public var path: String { "/api/\(rawValue)" }
    /// The web panel reads Klipper and OctoPrint every 5 s, Bambu every 10 s.
    public var interval: TimeInterval { self == .bambu ? 10 : 5 }

    public var turnOn: String {
        switch self {
        case .klipper: return L("Turn on Klipper printers in the computer’s settings (General).")
        case .octoprint: return L("Turn on OctoPrint printers in the computer’s settings (General).")
        case .bambu: return L("Turn on Bambu Lab printers in the computer’s settings (General).")
        }
    }
}

public struct PrintersAnswer: Decodable, Equatable, Sendable {
    public var enabled: Bool
    public var printers: [PrinterStatus]

    public init(enabled: Bool, printers: [PrinterStatus]) {
        self.enabled = enabled
        self.printers = printers
    }

    enum CodingKeys: String, CodingKey { case enabled, printers }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = c.lenient(.enabled) ?? false
        printers = c.lenient(.printers) ?? []
    }
}

public struct PrinterTool: Decodable, Equatable, Sendable {
    public var index: Int
    public var temp: Double?
    public var target: Double?
    /// `#RRGGBB` of the loaded filament.
    public var color: String?
    public var material: String?
    public var active: Bool

    enum CodingKeys: String, CodingKey { case index, temp, target, color, material, active }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        index = Int(c.lenientInt(.index) ?? 0)
        temp = c.lenient(.temp)
        target = c.lenient(.target)
        color = c.lenient(.color)
        material = c.lenient(.material)
        active = c.lenient(.active) ?? false
    }
}

/// A job of any of the three: Klipper/OctoPrint fields, plus Bambu's `remainingMin`, `nozzle*` and `errorCode`.
public struct PrinterJob: Decodable, Equatable, Sendable {
    public var status: String?
    public var percent: Int?
    public var remainingSec: Double?
    public var remainingAt: Int64?
    public var elapsedSec: Double?
    public var layer: Int?
    public var layers: Int?
    public var file: String?
    public var message: String?
    public var bed: Double?
    public var bedTarget: Double?
    public var chamber: Double?
    public var tools: [PrinterTool]
    public var nozzle: Double?
    public var nozzleTarget: Double?
    public var errorCode: Int64?

    enum CodingKeys: String, CodingKey {
        case status, percent, remainingSec, remainingMin, remainingAt, elapsedSec, layer, layers, file, message, bed,
             bedTarget, chamber, tools, nozzle, nozzleTarget, errorCode
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = c.lenient(.status)
        percent = c.lenientInt(.percent).map(Int.init)
        remainingSec = c.lenient(.remainingSec, Double.self) ?? c.lenient(.remainingMin, Double.self).map { $0 * 60 }
        remainingAt = c.lenientInt(.remainingAt)
        elapsedSec = c.lenient(.elapsedSec)
        layer = c.lenientInt(.layer).map(Int.init)
        layers = c.lenientInt(.layers).map(Int.init)
        file = c.lenient(.file, String.self).flatMap { $0.isEmpty ? nil : $0 }
        message = c.lenient(.message, String.self).flatMap { $0.isEmpty ? nil : $0 }
        bed = c.lenient(.bed)
        bedTarget = c.lenient(.bedTarget)
        chamber = c.lenient(.chamber)
        tools = c.lenient(.tools) ?? []
        nozzle = c.lenient(.nozzle)
        nozzleTarget = c.lenient(.nozzleTarget)
        errorCode = c.lenientInt(.errorCode)
    }
}

public struct PrinterStatus: Decodable, Equatable, Sendable {
    public var name: String
    /// `off`, `connecting`, `connected`, `error`.
    public var state: String
    public var errorKind: String?
    public var updated: Int64?
    /// Kept through errors; shown only while connected.
    public var job: PrinterJob?

    enum CodingKeys: String, CodingKey { case name, state, errorKind, updated, job }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.lenient(.name) ?? "Printer"
        state = c.lenient(.state) ?? "off"
        errorKind = c.lenient(.errorKind)
        updated = c.lenientInt(.updated)
        job = c.lenient(.job)
    }
}

/// One printer as the card draws it.
public struct PrinterCard: Equatable, Sendable {
    public enum Phase: String, Equatable, Sendable {
        case printing, paused, preparing, finished, cancelled, failed, idle, starting, notConnected
        case offline, connecting, off
    }

    public enum Tone: Equatable, Sendable { case good, busy, warning, bad, off }

    public struct Temperature: Equatable, Sendable {
        public var label: String
        public var temp: Double
        public var target: Double?
        public var color: String?
        public var active: Bool
        public var material: String?

        /// "220/220°" or "26°" (whole degrees; no target when it is 0).
        public var text: String {
            let t = Int(temp.rounded())
            if let target, target > 0 { return "\(t)/\(Int(target.rounded()))°" }
            return "\(t)°"
        }
    }

    public var name: String
    public var phase: Phase
    /// "Printing · 42%".
    public var label: String
    public var tone: Tone
    /// 0…1, nil for no bar.
    public var progress: Double?
    /// Seconds left now, while printing (frozen while paused or preparing).
    public var remaining: Double?
    /// When the print should finish, while printing.
    public var doneAt: Date?
    public var layer: String?
    public var file: String?
    /// Klipper's message, a Bambu error code or why the computer cannot reach the printer.
    public var note: String?
    public var temperatures: [Temperature]

    public init(_ printer: PrinterStatus, kind: PrinterKind, now: Date) {
        name = printer.name
        temperatures = []
        layer = nil
        file = nil
        note = nil
        progress = nil
        remaining = nil
        doneAt = nil
        guard printer.state == "connected", let job = printer.job else {
            switch printer.state {
            case "error":
                phase = .offline
                label = L("Offline")
                tone = .bad
                note = Self.errorText(printer.errorKind, kind: kind)
            case "connecting":
                phase = .connecting
                label = L("Connecting…")
                tone = .busy
            default:
                phase = .off
                label = L("Off")
                tone = .off
            }
            return
        }
        phase = Self.phase(job.status, kind: kind)
        let active = phase == .printing || phase == .paused || phase == .preparing
        switch phase {
        case .printing: label = L("Printing"); tone = .good
        case .paused: label = L("Paused"); tone = .warning
        case .preparing: label = L("Preparing"); tone = .busy
        case .finished: label = L("Finished"); tone = .good
        case .cancelled: label = L("Cancelled"); tone = .off
        case .failed: label = kind == .bambu ? L("Failed") : L("Error"); tone = .bad
        case .starting: label = L("Starting"); tone = .busy
        case .notConnected: label = L("Not connected"); tone = .off
        default: label = L("Idle"); tone = .off
        }
        if active, let percent = job.percent { label += " · \(percent)%" }
        if phase != .notConnected {
            if phase == .finished { progress = 1 } else if active { progress = Double(job.percent ?? 0) / 100 } else { progress = 0 }
        }
        if active, let seconds = job.remainingSec, let at = job.remainingAt {
            let elapsed = phase == .printing ? max(0, now.timeIntervalSince1970 - Double(at) / 1000) : 0
            let left = max(0, seconds - elapsed)
            remaining = left
            if phase == .printing { doneAt = now.addingTimeInterval(left) }
        }
        if active, let l = job.layer, let total = job.layers, total > 0 { layer = L("Layer \(l)/\(total)") }
        if active || [.finished, .cancelled, .failed].contains(phase) { file = job.file }
        if phase == .failed, kind == .bambu, let code = job.errorCode, code != 0 {
            note = L("Printer error \(String(code, radix: 16, uppercase: true))")
        } else if phase == .failed || phase == .starting, let message = job.message {
            note = message
        }
        if kind == .bambu {
            if let n = job.nozzle { temperatures.append(Temperature(label: L("Nozzle"), temp: n, target: job.nozzleTarget, active: false)) }
        } else if job.tools.count > 1 {
            temperatures += job.tools.compactMap { tool in
                tool.temp.map { Temperature(label: "T\(tool.index)", temp: $0, target: tool.target, color: tool.color,
                                            active: tool.active, material: tool.material) }
            }
        } else if let tool = job.tools.first, let temp = tool.temp {
            temperatures.append(Temperature(label: L("Nozzle"), temp: temp, target: tool.target, color: tool.color,
                                            active: false, material: tool.material))
        }
        if let bed = job.bed { temperatures.append(Temperature(label: L("Bed"), temp: bed, target: job.bedTarget, active: false)) }
        if let chamber = job.chamber { temperatures.append(Temperature(label: L("Chamber"), temp: chamber, target: nil, active: false)) }
    }

    static func phase(_ status: String?, kind: PrinterKind) -> Phase {
        let s = status ?? ""
        if kind == .bambu {
            switch s.uppercased() {
            case "RUNNING": return .printing
            case "PREPARE", "SLICING", "INIT": return .preparing
            case "PAUSE": return .paused
            case "FINISH": return .finished
            case "FAILED": return .failed
            default: return .idle
            }
        }
        switch s {
        case "printing": return .printing
        case "paused": return .paused
        case "complete": return .finished
        case "cancelled": return .cancelled
        case "error", "shutdown": return .failed
        case "startup": return .starting
        case "offline": return .notConnected
        default: return .idle
        }
    }

    static func errorText(_ kind: String?, kind printer: PrinterKind) -> String {
        switch kind ?? "" {
        case "dns", "refused", "timeout": return L("The computer cannot reach the printer. Check its address and the network.")
        case "auth":
            switch printer {
            case .bambu: return L("The printer refused the access code.")
            case .octoprint: return L("OctoPrint refused the API key.")
            case .klipper: return L("Moonraker refused the API key.")
            }
        case "notLocal": return L("The printer’s address is not on the local network.")
        case "notMoonraker": return L("That address does not answer like Moonraker.")
        case "notOctoPrint": return L("That address does not answer like OctoPrint.")
        case "tls": return L("The printer’s certificate was not accepted.")
        case "pinChanged": return L("The printer’s certificate changed. Check it in the computer’s settings.")
        case "config": return L("Set the printer’s serial number and access code in the computer’s settings.")
        default:
            return printer == .bambu
                ? L("The printer did not answer. Turn on LAN Only mode and Developer Mode on the printer.")
                : L("The printer did not answer as expected.")
        }
    }

    /// "1 h 25 min", "12 min", "45 s".
    public static func duration(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        if s < 60 { return L("\(s) s") }
        let h = s / 3600, m = (s % 3600) / 60
        if h == 0 { return L("\(m) min") }
        return m == 0 ? L("\(h) h") : L("\(h) h \(m) min")
    }
}

/// The printer widgets' options: `printer` (a name, empty for all), `file`, `temps`.
public struct PrinterOptions: Sendable {
    public var printer: String?
    public var file: Bool
    public var temps: Bool

    public init(_ options: JSONValue) {
        let o = DeckOptions(options)
        printer = o.string("printer")
        file = o.bool("file") ?? true
        temps = o.bool("temps") ?? true
    }

    public enum Body: Equatable, Sendable {
        case message(String)
        case printers([PrinterStatus])
    }

    public func body(_ answer: PrintersAnswer, kind: PrinterKind) -> Body {
        guard answer.enabled else { return .message(kind.turnOn) }
        let shown = printer.map { name in answer.printers.filter { $0.name.lowercased() == name.lowercased() } } ?? answer.printers
        if shown.isEmpty {
            return .message(printer == nil ? L("Add a printer in the computer’s settings (General).") : L("No printer with this name."))
        }
        return .printers(shown)
    }
}
