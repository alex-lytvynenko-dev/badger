import Foundation

/// Why a tunnel isn't up.
public enum Problem: Equatable, Sendable {
    case unknownHost(fingerprint: String?)
    case changedHostKey
    case signInRefused
    case localPortBusy(Int?)
    case localPortNotAllowed
    case remotePortBusy(Int?)
    case nameNotFound
    case refused
    case unreachable
    case timedOut
    case connectionLost
    case other(String)

    public var message: String {
        switch self {
        case .unknownHost: "This Mac hasn't connected to this computer before. Confirm that you trust it."
        case .changedHostKey: "The remote computer's identity key has changed. If you expected that, remove the old key with ssh-keygen -R."
        case .signInRefused: "The remote computer refused the sign-in. Check the user name and SSH key."
        case .localPortBusy(let port): "Port \(port.map(String.init) ?? "") on this Mac is used by another program.".replacingOccurrences(of: "  ", with: " ")
        case .localPortNotAllowed: "macOS doesn't allow listening on this port. Use a port above 1023."
        case .remotePortBusy(let port): "The remote computer couldn't open port \(port.map(String.init) ?? "").".replacingOccurrences(of: " .", with: ".")
        case .nameNotFound: "The remote computer's name can't be found."
        case .refused: "The remote computer is on, but isn't accepting SSH connections."
        case .unreachable: "The remote computer can't be reached. If it's on your local network, check that this app is allowed in Privacy & Security, Local Network."
        case .timedOut: "The remote computer isn't answering."
        case .connectionLost: "The connection was lost."
        case .other(let text): text
        }
    }

    /// True when waiting is unlikely to help and the person has to do something.
    public var needsAttention: Bool {
        switch self {
        case .unknownHost, .changedHostKey, .signInRefused, .localPortBusy, .localPortNotAllowed: true
        default: false
        }
    }
}

public struct RetryPolicy: Sendable {
    /// Short and flat, so the tunnel is back seconds after the remote computer is.
    public var transient: [TimeInterval] = [1, 2, 5]
    /// Slow, because servers often ban addresses that keep failing to sign in.
    public var signIn: [TimeInterval] = [15, 60, 300]

    public init() {}

    /// - Parameter failures: consecutive failed attempts so far, at least 1.
    public func delay(after problem: Problem, failures: Int) -> TimeInterval {
        let steps = switch problem {
        case .signInRefused, .unknownHost, .changedHostKey: signIn
        default: transient
        }
        return steps[min(max(failures, 1), steps.count) - 1]
    }
}
