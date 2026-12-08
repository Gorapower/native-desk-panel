// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/main.js` (updatePhotoBg, bgLoadList, bgNext,
// loadWallpaper's retry).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// `GET /api/photos`: the Photo frame's picture ids.
public struct PhotoList: Equatable, Sendable {
    public var ids: [String]
    /// The computer is still looking through the folder.
    public var scanning: Bool

    public init(ids: [String], scanning: Bool = false) {
        self.ids = ids
        self.scanning = scanning
    }

    public init(data: Data) throws {
        let json = try JSONDecoder().decode(JSONValue.self, from: data)
        ids = (json["ids"]?.arrayValue ?? []).compactMap(\.stringValue)
        scanning = json["scanning"]?.boolValue == true
    }
}

/// The timing of a page's rotating photo background (DS-15): the list is asked for when the page first shows and
/// every 10 minutes, a new picture every minute, only while the page is on screen and the night screen is off. A
/// list that is empty, still scanning or failed is asked for again in a minute; a picture that failed, in 5 s.
public struct PhotoRotation: Equatable, Sendable {
    public static let every: TimeInterval = 60
    public static let listLifetime: TimeInterval = 600
    public static let listRetry: TimeInterval = 60
    public static let pictureRetry: TimeInterval = 5

    public private(set) var order: [String] = []
    public private(set) var position = 0
    public private(set) var listAt: Date?
    public private(set) var nextAt: Date = .distantPast
    /// A list or picture request is out.
    public private(set) var busy = false

    public init() {}

    /// What to do now.
    public enum Action: Equatable, Sendable {
        case none
        case loadList
        case loadPicture(id: String)
    }

    /// One look; `visible` is whether the page shows (and the night screen is off).
    public mutating func next(visible: Bool, at now: Date) -> Action {
        guard visible, !busy else { return .none }
        if listAt.map({ now.timeIntervalSince($0) > Self.listLifetime }) ?? true {
            listAt = now
            order = []
            position = 0
            busy = true
            return .loadList
        }
        guard !order.isEmpty, now >= nextAt else { return .none }
        nextAt = now.addingTimeInterval(Self.every)
        let id = order[position]
        position = (position + 1) % order.count
        busy = true
        return .loadPicture(id: id)
    }

    /// The list arrived (nil: it failed).
    public mutating func listLoaded(_ list: PhotoList?, at now: Date) {
        busy = false
        guard let list, !list.scanning, !list.ids.isEmpty else {
            // ask again in a minute
            listAt = now.addingTimeInterval(Self.listRetry - Self.listLifetime)
            return
        }
        order = list.ids
        position = 0
        nextAt = now
    }

    /// A picture arrived or failed.
    public mutating func pictureLoaded(ok: Bool, at now: Date) {
        busy = false
        if !ok { nextAt = now.addingTimeInterval(Self.pictureRetry) }
    }
}

/// The wait before loading a picture again after a failure: 5 s, doubled each time, at most 5 minutes.
public enum PictureRetry {
    public static func delay(afterFailures failures: Int) -> TimeInterval {
        guard failures > 0 else { return 0 }
        return min(300, 5 * pow(2, Double(min(failures - 1, 10))))
    }
}
