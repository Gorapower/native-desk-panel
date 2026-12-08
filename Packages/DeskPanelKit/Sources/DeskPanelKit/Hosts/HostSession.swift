import Foundation
import Observation

/// The live data of one paired computer: its newest `state`, its layout (`config`), pushed values, the coding-session
/// feed (`work`), waiting AI approvals, quotas, delivered events and the metrics history.
///
/// One per `HostConnection`, never shared and never a singleton: two computers shown side by side each have their
/// own. Views read it; only its connection writes to it. Applying data is synchronous and does no I/O — each `apply…`
/// returns the resources that should be loaded next, and the connection loads them.
@MainActor
@Observable
public final class HostSession {
    public nonisolated let hostID: HostID

    /// The newest state applied (a late or older answer never replaces a newer one).
    public private(set) var state: AgentState?
    /// Counts the states applied (a late or older answer that is not shown does not count).
    @ObservationIgnored public private(set) var stateRevision = 0
    public private(set) var config: AgentConfig?
    /// The pages `config` describes for this device, read once per config.
    public private(set) var layout: PanelLayout?
    public private(set) var push: PushValues?
    public private(set) var work: JSONValue?
    public private(set) var approvals: ApprovalList?
    /// When `approvals` arrived, on the monotonic clock (`ProcessInfo.systemUptime`), to move its `now` on.
    @ObservationIgnored public private(set) var approvalsReceivedUptime: TimeInterval?
    public private(set) var quotas: JSONValue?
    /// The latest spectrum bands (`{"b":[…]}` frames), while the agent's analyzer runs.
    public private(set) var spectrum: [Double]?
    /// When the last spectrum frame arrived (also when it carried the same bands as the one before).
    public private(set) var spectrumAt: Date?
    /// Delivered events, oldest first, at most `eventLogCapacity`. Each is delivered once, in order.
    public private(set) var recentEvents: [PanelEvent] = []
    /// Counts every delivered event (the log above is bounded).
    public private(set) var deliveredEventCount = 0
    public private(set) var history: MetricsHistory
    /// Resources this agent does not offer to this device (it answered 403, 404 or 501). Asked again after a
    /// reconnect or a `refresh` event.
    public private(set) var unavailable: Set<HostResource> = []

    /// Called for each delivered event, after the session's own handling. For features that react to events
    /// (notifications, page switches); set by whoever shows this host.
    @ObservationIgnored public var onEvent: (@MainActor (PanelEvent) -> Void)?
    /// The host's event router (`HostConnection.events`), called for each delivered event before `onEvent`.
    @ObservationIgnored var route: (@MainActor (PanelEvent) -> Void)?

    @ObservationIgnored public private(set) var sequencer = EventSequencer()
    @ObservationIgnored private var lastSampleIdentity: String?
    @ObservationIgnored private var hasSample = false
    @ObservationIgnored private var workEpoch = 0
    /// Counts `approval-done` events: a list request sent before one may still carry the card it took away.
    @ObservationIgnored private var approvalsEpoch = 0

    public static let eventLogCapacity = 50

    public init(hostID: HostID, history: MetricsHistory = MetricsHistory()) {
        self.hostID = hostID
        self.history = history
    }

    /// What applying something produced.
    public struct Update: Equatable, Sendable {
        /// A state was received (the agent answers), even if an older one than shown.
        public var received = false
        /// A new state is shown.
        public var applied = false
        /// It carried a new system sample (not the same one sent again).
        public var newSample = false
        /// Resources to load now.
        public var loads: Set<HostResource> = []
        /// Resources to load again even if a load is running (its answer may predate the change).
        public var forcedLoads: Set<HostResource> = []
    }

    // MARK: - State and events

    /// The query for the next `/api/state` poll.
    public var pollTicket: EventSequencer.PollTicket { sequencer.pollTicket() }

    func streamOpened() { sequencer.streamOpened() }

    /// Applies the answer to a poll made with `ticket`.
    func applyPolled(_ state: AgentState, ticket: EventSequencer.PollTicket, at date: Date) -> Update {
        let outcome = sequencer.applyPolled(state, ticket: ticket)
        return finish(outcome, state: state, at: date)
    }

    /// Applies one stream frame. Unknown frame names and undecodable data are ignored.
    func applyStream(_ frame: SSEFrame, at date: Date) -> Update {
        let data = Data(frame.data.utf8)
        switch frame.event {
        case "state":
            guard let state = try? AgentStateDecoder.decode(data) else { return Update() }
            return finish(sequencer.applyStreamed(state), state: state, at: date)
        case "event":
            guard let event = try? AgentStateDecoder.decode(PanelEvent.self, from: data) else { return Update() }
            var update = Update()
            deliver(sequencer.applyStreamed(event), into: &update)
            return update
        case "work":
            if let value = try? AgentStateDecoder.decode(JSONValue.self, from: data) { setWork(value) }
            return Update()
        case "spectrum":
            if let value = try? AgentStateDecoder.decode(JSONValue.self, from: data),
               let bands = value["b"]?.arrayValue {
                spectrum = bands.compactMap(\.doubleValue)
                spectrumAt = date
            }
            return Update()
        default:
            return Update()
        }
    }

    private func finish(_ outcome: EventSequencer.StateOutcome, state newState: AgentState, at date: Date) -> Update {
        var update = Update()
        update.received = true
        if outcome.isFresh {
            state = newState
            stateRevision += 1
            update.applied = true
            if let pc = newState.pc {
                // Agents without `seq` get every answer counted as a new sample.
                let identity = pc.sampleIdentity
                if identity == nil || identity != lastSampleIdentity || !hasSample {
                    lastSampleIdentity = identity
                    hasSample = true
                    update.newSample = true
                    history.append(MetricPoint(date: date, state: newState))
                }
            }
            if let version = newState.cfgVersion, version != config?.version {
                update.loads.insert(.config) // changed on the computer, or never loaded
            }
            if let version = newState.pushVersion, version != push?.version {
                update.loads.insert(.push)
            }
        }
        deliver(outcome.delivered, into: &update)
        return update
    }

    private func deliver(_ events: [PanelEvent], into update: inout Update) {
        for event in events {
            recentEvents.append(event)
            if recentEvents.count > Self.eventLogCapacity { recentEvents.removeFirst(recentEvents.count - Self.eventLogCapacity) }
            deliveredEventCount += 1
            switch event.kind {
            case "approval":
                update.forcedLoads.insert(.approvals)
            case "approval-done":
                // the card is answered or withdrawn: it leaves the list held now, not only once the reload is back
                if let id = event.data?["id"]?.stringValue, var list = approvals {
                    list.items.removeAll { $0["id"]?.stringValue == id }
                    approvals = list
                }
                approvalsEpoch += 1
                update.forcedLoads.insert(.approvals)
            case "push":
                if let load = applyPushChange(event.data) { update.loads.insert(load) }
            case "refresh":
                unavailable.removeAll()
                update.forcedLoads.formUnion([.config, .quotas, .work, .push])
            case "reload":
                unavailable.removeAll()
                update.forcedLoads.formUnion(HostResource.allCases)
            default:
                break
            }
            route?(event)
            onEvent?(event)
        }
    }

    /// A `push` event carries one change from `baseVersion` to `version`; applied in place when it follows the
    /// values held, otherwise the values are loaded again.
    private func applyPushChange(_ data: JSONValue?) -> HostResource? {
        guard let data, let version = data["version"]?.int64Value else { return nil }
        if let current = push?.version, version <= current { return nil }
        guard var values = push, data["baseVersion"]?.int64Value == values.version else { return .push }
        if data["clear"]?.boolValue == true { values.items.removeAll() }
        for key in data["remove"]?.arrayValue ?? [] {
            if let key = key.stringValue { values.items.removeValue(forKey: key) }
        }
        if let key = data["key"]?.stringValue {
            if let item = data["item"], case .object = item { values.items[key] = item } else { values.items.removeValue(forKey: key) }
        }
        values.version = version
        push = values
        return nil
    }

    // MARK: - Resources

    /// Opaque marker taken when a load starts; an answer whose marker is outdated is dropped.
    struct LoadMarker: Sendable {
        let pushVersion: Int64?
        let workEpoch: Int
        let approvalsEpoch: Int
    }

    func loadMarker() -> LoadMarker {
        LoadMarker(pushVersion: push?.version, workEpoch: workEpoch, approvalsEpoch: approvalsEpoch)
    }

    /// Applies a loaded resource. Returns false when the answer was outdated and dropped.
    @discardableResult
    func apply(_ resource: HostResource, body: Data, marker: LoadMarker) -> Bool {
        do {
            switch resource {
            case .config:
                let loaded = try AgentStateDecoder.decode(AgentConfig.self, from: body)
                config = loaded
                let newLayout = PanelLayout(loaded)
                if newLayout != layout { layout = newLayout }
            case .push:
                let values = try AgentStateDecoder.decode(PushValues.self, from: body)
                // A push event applied while this request was out is newer than an answer with a lower version.
                if let current = push?.version, current != marker.pushVersion, values.version < current { return false }
                push = values
            case .work:
                guard marker.workEpoch == workEpoch else { return false } // the stream sent a newer feed meanwhile
                setWork(try AgentStateDecoder.decode(JSONValue.self, from: body))
            case .approvals:
                // sent before an approval-done: it may bring back the card the event took away (the forced reload follows)
                guard marker.approvalsEpoch == approvalsEpoch else { return false }
                approvals = try AgentStateDecoder.decode(ApprovalList.self, from: body)
                approvalsReceivedUptime = ProcessInfo.processInfo.systemUptime
            case .quotas:
                quotas = try AgentStateDecoder.decode(JSONValue.self, from: body)
            }
            unavailable.remove(resource)
            return true
        } catch {
            return false
        }
    }

    func markUnavailable(_ resource: HostResource) {
        unavailable.insert(resource)
    }

    func clearUnavailable() {
        unavailable.removeAll()
    }

    private func setWork(_ value: JSONValue) {
        workEpoch += 1
        work = value
    }
}
