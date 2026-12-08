#if canImport(Darwin)
import Darwin
import Foundation

/// Sends one magic packet with a BSD UDP socket bound to the link's interface (`IP_BOUND_IF`), so the packet leaves
/// on that network only. Network framework does not send UDP broadcasts, so this uses sockets.
public enum WakeSocket {
    public static func send(_ packet: [UInt8], to destination: WakeDestination) -> WakeSendError? {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return WakeSendError(call: "socket", code: errno) }
        defer { close(fd) }
        var index = if_nametoindex(destination.link.interface)
        guard index != 0 else { return WakeSendError(call: "if_nametoindex", code: errno) }
        if setsockopt(fd, IPPROTO_IP, IP_BOUND_IF, &index, socklen_t(MemoryLayout<UInt32>.size)) != 0 {
            return WakeSendError(call: "IP_BOUND_IF", code: errno)
        }
        if destination.isBroadcast {
            var on: Int32 = 1
            if setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &on, socklen_t(MemoryLayout<Int32>.size)) != 0 {
                return WakeSendError(call: "SO_BROADCAST", code: errno)
            }
        }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = WakePacket.port.bigEndian
        guard inet_pton(AF_INET, destination.address, &address.sin_addr) == 1 else {
            return WakeSendError(call: "inet_pton", code: EINVAL)
        }
        let sent = packet.withUnsafeBytes { bytes in
            withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    sendto(fd, bytes.baseAddress, bytes.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        return sent == packet.count ? nil : WakeSendError(call: "sendto", code: sent < 0 ? errno : EMSGSIZE)
    }
}
#endif
