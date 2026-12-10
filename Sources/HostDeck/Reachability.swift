import Foundation
import Network

/// "Is this host up?": a TCP connection to its port opens within a few seconds.
enum Reachability {
    static func check(_ host: String, _ port: Int, timeout: TimeInterval = 3) async -> Bool {
        guard let p = NWEndpoint.Port(rawValue: UInt16(clamping: port)), !host.isEmpty else { return false }
        return await withCheckedContinuation { cont in
            let q = DispatchQueue(label: "hostdeck.reachability")
            let c = NWConnection(host: NWEndpoint.Host(host), port: p, using: .tcp)
            var done = false  // only touched on q
            let finish = { (ok: Bool) in
                guard !done else { return }
                done = true
                c.cancel()
                cont.resume(returning: ok)
            }
            c.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(true)
                case .failed, .waiting: finish(false)  // refused / no route shows up as waiting
                default: break
                }
            }
            q.asyncAfter(deadline: .now() + timeout) { finish(false) }
            c.start(queue: q)
        }
    }
}
