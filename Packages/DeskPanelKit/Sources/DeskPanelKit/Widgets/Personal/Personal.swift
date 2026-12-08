// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/widgets/time.js` (`breathe`, `quote` and
// QUOTES), `widgets/pet-mood.js` (petOptions, readSignals, petMood, worstCi) and `widgets/pet.js` (rawSignals, the
// faces).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
// Changes: value types with an explicit time; the pet's signals come from the host's `HostSession`.
import Foundation

// MARK: - Breathe

/// A breathing pattern: phases of inhale, hold and exhale, in seconds.
public struct BreathePattern: Equatable, Sendable {
    public enum Phase: String, Sendable { case inhale = "Inhale", hold = "Hold", exhale = "Exhale" }

    public var phases: [(phase: Phase, seconds: Double)]

    public static func == (a: Self, b: Self) -> Bool {
        a.phases.map { "\($0.phase.rawValue)\($0.seconds)" } == b.phases.map { "\($0.phase.rawValue)\($0.seconds)" }
    }

    /// `pattern`: `box` (4-4-4-4, the default), `relax` (4-7-8) or `calm` (5-5).
    public init(options: JSONValue) {
        switch options["pattern"]?.stringValue {
        case "relax": phases = [(.inhale, 4), (.hold, 7), (.exhale, 8)]
        case "calm": phases = [(.inhale, 5), (.exhale, 5)]
        default: phases = [(.inhale, 4), (.hold, 4), (.exhale, 4), (.hold, 4)]
        }
    }

    public var cycle: Double { phases.reduce(0) { $0 + $1.seconds } }

    /// The phase `elapsed` seconds after the start: which one, its length and the seconds left in it (rounded up).
    public func position(elapsed: TimeInterval) -> (index: Int, phase: Phase, seconds: Double, left: Int) {
        var t = elapsed.truncatingRemainder(dividingBy: cycle)
        var i = 0
        while i < phases.count - 1, t >= phases[i].seconds {
            t -= phases[i].seconds
            i += 1
        }
        return (i, phases[i].phase, phases[i].seconds, Int((phases[i].seconds - t).rounded(.up)))
    }
}

// MARK: - Quote

public enum Quotes {
    public static let builtIn: [(text: LocalizedText, author: LocalizedText)] = [
        (LT("The best way out is always through."), LT("Robert Frost")),
        (LT("Simplicity is the ultimate sophistication."), LT("Leonardo da Vinci")),
        (LT("Well begun is half done."), LT("Aristotle")),
        (LT("Premature optimization is the root of all evil."), LT("Donald Knuth")),
        (LT("Talk is cheap. Show me the code."), LT("Linus Torvalds")),
        (LT("First, solve the problem. Then, write the code."), LT("John Johnson")),
        (LT("Programs must be written for people to read."), LT("Harold Abelson")),
        (LT("Make it work, make it right, make it fast."), LT("Kent Beck")),
        (LT("Deleted code is debugged code."), LT("Jeff Sickel")),
        (LT("Waste no more time arguing what a good man should be. Be one."), LT("Marcus Aurelius")),
        (LT("What stands in the way becomes the way."), LT("Marcus Aurelius")),
        (LT("We suffer more often in imagination than in reality."), LT("Seneca")),
        (LT("Luck is what happens when preparation meets opportunity."), LT("Seneca")),
        (LT("Do what you can, with what you have, where you are."), LT("Theodore Roosevelt")),
        (LT("Nothing in life is to be feared, it is only to be understood."), LT("Marie Curie")),
        (LT("Imagination is more important than knowledge."), LT("Albert Einstein")),
        (LT("Knowledge is power."), LT("Francis Bacon")),
        (LT("Measure twice, cut once."), LT("Proverb")),
        (LT("Rome wasn’t built in a day."), LT("Proverb")),
        (LT("Drop by drop, a lake is formed."), LT("Turkish proverb")),
        (LT("Patience is bitter, but its fruit is sweet."), LT("Proverb")),
        (LT("A journey of a thousand miles begins with a single step."), LT("Laozi")),
    ]

    /// The widget's own quotes (`text — author`, one per line), or the built-in list.
    public static func list(_ options: JSONValue) -> [(text: String, author: String)] {
        let own = OptionLines.read(options["quotes"], default: []).map { line -> (String, String) in
            if let r = line.range(of: " — ", options: .backwards), r.lowerBound != line.startIndex {
                return (String(line[..<r.lowerBound]), String(line[r.upperBound...]))
            }
            return (line, "")
        }
        return own.isEmpty ? builtIn.map { (text: L($0.text), author: L($0.author)) } : own
    }

    /// `minutes` between changes (default 30, at least 1).
    public static func minutes(_ options: JSONValue) -> Double {
        let m = options["minutes"]?.lenientDouble ?? 30
        return max(1, m == 0 ? 30 : m)
    }

    /// The quote shown at `now`, moved on by `taps`.
    public static func index(count: Int, minutes: Double, taps: Int, now: Date) -> Int {
        guard count > 0 else { return 0 }
        let slot = Int((now.timeIntervalSince1970 / (minutes * 60)).rounded(.down))
        return ((slot + taps) % count + count) % count
    }
}

// MARK: - Pet

/// The Pet's face.
public enum PetMood: String, CaseIterable, Sendable {
    case idle, happy, surprised, sad, angry, love, sleepy, focused, hot, headphones
}

public struct PetOptions: Equatable, Sendable {
    public var reactAi: Bool
    public var reactPc: Bool
    public var reactCi: Bool
    public var reactMusic: Bool
    public var reactQuota: Bool
    public var cpuHigh: Double
    public var sleepAfter: TimeInterval

    public init(options o: JSONValue) {
        func num(_ key: String, _ d: Double, _ lo: Double, _ hi: Double) -> Double {
            guard let n = o[key]?.lenientDouble else { return d }
            return min(hi, max(lo, n))
        }
        reactAi = o["reactAi"]?.boolValue != false
        reactPc = o["reactPc"]?.boolValue != false
        reactCi = o["reactCi"]?.boolValue != false
        reactMusic = o["reactMusic"]?.boolValue != false
        reactQuota = o["reactQuota"]?.boolValue != false
        cpuHigh = num("cpuHigh", 85, 50, 100)
        sleepAfter = num("sleepAfter", 5, 1, 120) * 60
    }
}

/// What the computer is doing, as the pet reads it. Any part may be missing.
public struct PetRawSignals: Equatable, Sendable {
    /// `work.sessions`: id → status; nil when the feed is not there.
    public var sessions: [(id: String, status: String)]?
    public var approvalPending = false
    public var cpu: Double?
    public var ram: Double?
    public var gpuTemp: Double?
    /// `work.github.myPrs[].ci`; nil without GitHub.
    public var prChecks: [String]?
    public var musicPlaying = false
    public var quotaMax: Double?

    public init() {}

    public static func == (a: Self, b: Self) -> Bool {
        a.sessions?.map { $0.id + $0.status } == b.sessions?.map { $0.id + $0.status } && a.approvalPending == b.approvalPending
            && a.cpu == b.cpu && a.ram == b.ram && a.gpuTemp == b.gpuTemp && a.prChecks == b.prChecks
            && a.musicPlaying == b.musicPlaying && a.quotaMax == b.quotaMax
    }

    /// From a host's live data: `state.pc` (cpu, RAM, GPU temperatures), `work` (sessions and GitHub CI), the
    /// waiting approvals and the quotas (`providers[].limits[].percent`).
    public init(state: AgentState?, work: JSONValue?, approvalsWaiting: Bool, quotas: JSONValue?, musicPlaying: Bool,
                options: PetOptions) {
        let pc = state?.pc
        cpu = pc?.cpu
        if let total = pc?.ramTotalGb, total > 0, let used = pc?.ramUsedGb { ram = used / total * 100 }
        let gpus = (pc?.gpus?.isEmpty == false ? pc?.gpus : pc?.gpu.map { [$0] }) ?? []
        gpuTemp = gpus.compactMap(\.temp).max()
        if let work {
            sessions = (work["sessions"]?.arrayValue ?? []).compactMap { s in
                guard let id = s["id"].map(OptionLines.text), s["id"] != .null else { return nil }
                return (id, s["status"]?.stringValue ?? "")
            }
            if let github = work["github"], github != .null {
                prChecks = (github["myPrs"]?.arrayValue ?? []).map { $0["ci"]?.stringValue ?? "" }
            }
        }
        approvalPending = approvalsWaiting
        self.musicPlaying = musicPlaying
        if options.reactQuota {
            for p in quotas?["providers"]?.arrayValue ?? [] {
                for l in p["limits"]?.arrayValue ?? [] {
                    if let percent = l["percent"]?.lenientDouble { quotaMax = max(quotaMax ?? 0, percent) }
                }
            }
        }
    }
}

/// The pet's mood rules: the highest rule that applies, with memory of the last reading to notice a turn that ended
/// or a CI that turned green.
public struct PetBrain: Sendable {
    public static let touchTime: TimeInterval = 1.5
    public static let cheerTime: TimeInterval = 8
    public static let gpuHot = 80.0
    public static let ramHigh = 90.0
    public static let quotaHigh = 90.0

    public var options: PetOptions
    private var sessions: [String: String]?
    private var ci: String??
    public private(set) var aiDoneAt: Date?
    public private(set) var ciPassedAt: Date?
    public private(set) var signals = PetRawSignals()
    public var touchAt: Date?
    public var touchMood: PetMood = .happy
    public var activeAt: Date
    public var freeMood: PetMood = .idle

    public init(options: PetOptions, born: Date) {
        self.options = options
        activeAt = born
    }

    static func worstCi(_ checks: [String]) -> String? {
        var worst: String?, rank = 0
        for c in checks {
            let r = ["FAILURE": 3, "ERROR": 3, "PENDING": 2, "EXPECTED": 2, "SUCCESS": 1][c.uppercased()] ?? 0
            if r > rank { rank = r; worst = r == 3 ? "FAILURE" : r == 2 ? "PENDING" : "SUCCESS" }
        }
        return worst
    }

    /// Takes a new reading.
    public mutating func read(_ raw: PetRawSignals, at now: Date) {
        if let list = raw.sessions {
            var next: [String: String] = [:]
            for s in list {
                if let before = sessions?[s.id], ["busy", "shell"].contains(before), s.status == "idle" { aiDoneAt = now }
                next[s.id] = s.status
            }
            sessions = next
        }
        if let checks = raw.prChecks {
            let worst = Self.worstCi(checks)
            if let old = ci, let was = old, was != "SUCCESS", worst == "SUCCESS" { ciPassedAt = now }
            ci = .some(worst)
        }
        signals = raw
    }

    /// The face to pull now and why (`touch`, `ai-waiting`, `ci-failed`, `pc-hot`, `ai-busy`, `quota-high`, `music`,
    /// `ai-done`, `ci-passed`, `sleep`, `free`).
    public mutating func mood(at now: Date) -> (mood: PetMood, reason: String) {
        let r = decide(at: now)
        if !["free", "sleep", "touch"].contains(r.reason) { activeAt = now }
        return r
    }

    func decide(at now: Date) -> (mood: PetMood, reason: String) {
        let s = signals
        let list = s.sessions ?? []
        if let touchAt, now.timeIntervalSince(touchAt) < Self.touchTime { return (touchMood, "touch") }
        if options.reactAi, s.approvalPending || list.contains(where: { $0.status == "waiting" }) { return (.surprised, "ai-waiting") }
        if options.reactCi, (ci ?? nil) == "FAILURE" { return (.sad, "ci-failed") }
        if options.reactPc, (s.gpuTemp ?? 0) >= Self.gpuHot || (s.cpu ?? 0) >= options.cpuHigh || (s.ram ?? 0) >= Self.ramHigh {
            return (.hot, "pc-hot")
        }
        if options.reactAi, list.contains(where: { ["busy", "shell"].contains($0.status) }) { return (.focused, "ai-busy") }
        if options.reactQuota, (s.quotaMax ?? 0) >= Self.quotaHigh { return (.sad, "quota-high") }
        if options.reactMusic, s.musicPlaying { return (.headphones, "music") }
        if options.reactAi, let aiDoneAt, now.timeIntervalSince(aiDoneAt) < Self.cheerTime { return (.happy, "ai-done") }
        if options.reactCi, let ciPassedAt, now.timeIntervalSince(ciPassedAt) < Self.cheerTime { return (.happy, "ci-passed") }
        let since = max(touchAt ?? .distantPast, activeAt)
        if now.timeIntervalSince(since) >= options.sleepAfter { return (.sleepy, "sleep") }
        return (freeMood, "free")
    }

    /// A tap: a face for a moment (surprised when it was asleep).
    public mutating func poke(at now: Date, random: Double) {
        let asleep = decide(at: now).mood == .sleepy
        touchMood = asleep ? .surprised : random < 0.5 ? .happy : random < 0.8 ? .love : .surprised
        touchAt = now
    }
}
