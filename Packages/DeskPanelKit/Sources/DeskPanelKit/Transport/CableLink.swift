import Foundation

/// One paired computer's end of the USB cable relay (`USBRelay` in the app, a fake in tests).
///
/// While started, it reports a loopback port whenever the computer's agent holds at least one authenticated pipe to
/// this phone. A request sent over TLS to `https://127.0.0.1:<port>` then reaches that agent's own Wi-Fi listener
/// through the cable, with the same certificate pin and token as over Wi-Fi. It reports nil when the cable, the agent
/// or its relay goes away.
public protocol CableLink: AnyObject, Sendable {
    /// Starts accepting this host's pipes. `onChange` is called (on any thread) with the port, or nil, whenever the
    /// link comes up or goes down; never after `stop()`.
    func start(onChange: @escaping @Sendable (UInt16?) -> Void)
    /// Drops this host's pipes and the requests on them.
    func stop()
}

/// Makes the cable link for one host from its id and Wi-Fi key (the HMAC key of the handshake).
public typealias CableLinkFactory = @Sendable (_ host: HostID, _ token: String) -> any CableLink

/// How a host was reached.
public enum HostRoute: Equatable, Sendable {
    /// Over the USB cable relay.
    case cable
    /// Over Wi-Fi or Tailscale, at this address.
    case network(String)
}
