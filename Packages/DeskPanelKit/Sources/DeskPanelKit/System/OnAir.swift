// Rules adapted from PhoneBox android/app/src/main/assets/www/widgets/pc.js (`W.onair`, also `meeting-status`).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// The On air and Meeting status widgets: lit while the microphone or camera is in use, OBS streams or records, or
/// a pushed value is on.
public struct OnAirModel: Equatable, Sendable {
    public enum Source: String, Sendable { case both, mic, camera, obs, push }

    public var isOn: Bool
    public var mic: Bool
    public var camera: Bool
    /// "OBS live" or "OBS recording" while that lights it.
    public var obs: String?
    /// Apps using the microphone or camera, or the pushed text.
    public var detail: String
    /// The sign: `options.text` (On air), `options.title` (Meeting status), else "ON AIR".
    public var text: String
    /// The computer cannot tell whether the chosen device is in use.
    public var notDetectable: Bool

    public init(state: AgentState?, push: PushValues?, options: JSONValue, defaultText: String = L("ON AIR")) {
        let source = options["source"]?.stringValue.flatMap(Source.init(rawValue:)) ?? .both
        let privacy = state?.readings.privacy
        mic = (source == .both || source == .mic) && privacy?.mic == true
        camera = (source == .both || source == .camera) && privacy?.camera == true
        let live = state?.readings.obs
        let obsOn = (source == .both || source == .obs) && (live?.isLive ?? false)
        obs = obsOn ? (live?.streaming == true ? L("OBS live") : L("OBS recording")) : nil
        // the catalog's default key is "onair"; an emptied field means no pushed value
        let key = options["key"]?.stringValue ?? "onair"
        let pushed = key.isEmpty ? nil : Self.pushedValue(push?.items[key])
        let pushOn = pushed.map(Self.isTruthy) ?? false
        isOn = mic || camera || obsOn || pushOn
        var apps: [String] = []
        if mic { apps += privacy?.micApps ?? [] }
        if camera { apps += privacy?.cameraApps ?? [] }
        var seen = Set<String>()
        apps = apps.filter { seen.insert($0).inserted }
        if !apps.isEmpty { detail = apps.joined(separator: ", ") }
        else if pushOn, case let .string(s)? = pushed { detail = s }
        else { detail = "" }
        let custom = [options["text"]?.stringValue, options["title"]?.stringValue].compactMap { $0 }.first { !$0.isEmpty }
        text = custom ?? defaultText
        notDetectable = (source == .mic && privacy?.mic == nil) || (source == .camera && privacy?.camera == nil)
    }

    /// The pushed item's `data`, or its `data.value` when it is an object with one.
    static func pushedValue(_ item: JSONValue?) -> JSONValue? {
        guard let data = item?["data"] else { return nil }
        if let value = data["value"] { return value }
        return data
    }

    /// Off: null, false, 0, "", "0", "false", "off", "no" (any case). Anything else is on.
    static func isTruthy(_ value: JSONValue) -> Bool {
        switch value {
        case .null: return false
        case let .bool(b): return b
        case let .number(n): return n != 0
        case let .string(s): return !["", "0", "false", "off", "no"].contains(s.lowercased())
        case .array, .object: return true
        }
    }

    /// The line under the sign.
    public var caption: String {
        if isOn {
            return [mic ? L("Microphone") : nil, camera ? L("Camera") : nil, obs, detail.isEmpty ? nil : detail]
                .compactMap { $0 }.joined(separator: " · ")
        }
        return notDetectable ? L("Not detectable on this computer") : L("Off air")
    }
}
