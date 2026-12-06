// A command-line client for the Toque companion protocol. Not part of the ToqueKit package (not a product).
//
// Exists so the Swift implementation can be tried against a real robot from a Mac, with no iPhone,
// no simulator and no signing. Same wire code and same proof as the app; nothing here is iOS-only.
//
// Build it from the repository root, with the ToqueKit sources compiled in the same module:
//
//   swiftc -swift-version 6 -o /tmp/toque-probe scripts/toque-probe/main.swift $(find ToqueKit/Sources/ToqueKit -name '*.swift')
//   /tmp/toque-probe hello  [host] [port]
//   /tmp/toque-probe pair   <code> [host] [port]     (robot: Réglages › Téléphone › Appairer)
//   /tmp/toque-probe state  [host] [port]            (uses the token saved by `pair`)
//   /tmp/toque-probe watch  <seconds> [host] [port]
//   /tmp/toque-probe pause|resume|stop [host] [port]
//
// The token lives in ~/.config/toque/probe.json (directory 0700, file 0600), never in the working directory.
// Nothing is written to the robot except the pairing, and `pause`/`resume`/`stop` only when the robot says the phone may.

import Foundation

let args = Array(CommandLine.arguments.dropFirst())
guard let command = args.first else {
    FileHandle.standardError.write(Data("usage: toque-probe hello|pair <code>|state|watch <s>|pause|resume|stop [host] [port]\n".utf8))
    exit(64)
}
let rest = Array(args.dropFirst())

/// Positional arguments differ per command; defaults keep the common case short.
func hostAndPort(_ rest: [String], index: Int = 0) -> (String, Int) {
    let host = rest.count > index ? rest[index] : "10.0.30.164"
    let port = rest.count > index + 1 ? (Int(rest[index + 1]) ?? ToqueConfig.defaultPort) : ToqueConfig.defaultPort
    return (host, port)
}

/// The token store: outside any repository, readable by this user only (it is a bearer token).
let storeURL = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent(".config/toque/probe.json")

func loadConfig() -> ToqueConfig? {
    guard let data = try? Data(contentsOf: storeURL) else { return nil }
    return try? JSONDecoder().decode(ToqueConfig.self, from: data)
}

func saveConfig(_ config: ToqueConfig) throws {
    let data = try JSONEncoder().encode(config)
    let directory = storeURL.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                            attributes: [.posixPermissions: 0o700])
    // Created with mode 0600 from the start (no window where it is world-readable); an old file is replaced.
    try? FileManager.default.removeItem(at: storeURL)
    guard FileManager.default.createFile(atPath: storeURL.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
        throw CocoaError(.fileWriteUnknown)
    }
}

func line(_ text: String) { print(text) }

/// Proof before token, every run: the token is only sent to the robot that proves it holds it.
func verified(_ client: ToqueClient, config: ToqueConfig, host: String) async throws -> Bool {
    guard let token = config.token, let robotId = config.robotId else { return false }
    let nonce = Proof.randomNonce()
    let reply = try await client.prove(nonce: nonce)
    let ok = Proof.check(token: token, nonce: nonce, robotId: robotId, localAddress: host, proof: reply.proof)
    line(ok ? "proof: OK (robot proves it holds the token, at \(host))" : "proof: WRONG — not the robot we paired with")
    return ok
}

func summary(_ s: StateWire) -> String {
    var parts = ["link=\(s.machine.link)", "rev=\(s.revision)"]
    if let job = s.job {
        parts.append("job=\(job.state) \(job.label) left=\(job.remainingMs)ms \(job.tempC)°C v\(job.speed)")
    } else {
        parts.append("job=none")
    }
    parts.append("bowl=\(s.machine.bowlDetected) lid=\(s.machine.lidOpen ? "open" : "closed") temp=\(s.machine.tempC)°C weight=\(s.machine.weightG)g")
    if let session = s.session {
        parts.append("recipe=\"\(session.title)\" step=\(session.current + 1)/\(session.stepCount) waiting=\(session.waitingFor)")
    }
    if let armed = s.schedule {
        parts.append("armed startAt=\(armed.startAt) by=\(armed.armedBy.name) \(armed.seconds)s \(armed.tempC)°C v\(armed.speed)")
    }
    let can = s.can
    let allowed = [
        can.pause.allowed ? "pause" : nil,
        can.resume.allowed ? "resume" : nil,
        can.stop.allowed ? "stop" : nil,
        can.start.allowed ? "start" : nil,
        can.schedule.allowed ? "schedule" : nil,
    ].compactMap { $0 }
    parts.append("can=[\(allowed.joined(separator: ","))]")
    return parts.joined(separator: "  ")
}

do {
    switch command {
    case "hello":
        let (host, port) = hostAndPort(rest)
        let client = ToqueClient(config: ToqueConfig(host: host, port: port))
        let hello = try await client.hello()
        line("hello: service=\(hello.service) protocol=\(hello.protocolVersion) pairingOpen=\(hello.pairing) at \(host):\(port)")

    case "pair":
        guard let code = rest.first else {
            FileHandle.standardError.write(Data("usage: toque-probe pair <6-digit code> [host] [port]\n".utf8)); exit(64)
        }
        let (host, port) = hostAndPort(rest, index: 1)
        let client = ToqueClient(config: ToqueConfig(host: host, port: port))
        let hello = try await client.hello()
        line("hello: protocol=\(hello.protocolVersion) pairingOpen=\(hello.pairing)")
        guard hello.pairing else { line("the robot is not showing a pairing code (open Réglages › Téléphone › Appairer un téléphone)"); exit(3) }
        let reply = try await client.pair(code: code)
        line("paired: robot=\"\(reply.robot.name)\" id=\(reply.robot.id) model=\(reply.robot.model) app=\(reply.robot.appVersion) phone=\(reply.phone.name) #\(reply.phone.number)")
        let config = ToqueConfig(host: host, port: port, token: reply.token, phoneId: reply.phone.id, robotId: reply.robot.id)
        let authed = ToqueClient(config: config)
        guard try await verified(authed, config: config, host: host) else { exit(2) }
        try saveConfig(config)
        line("token saved in ~/.config/toque/probe.json — next: /tmp/toque-probe state")
        let me = try await authed.robot()
        line("robot(): \(me.robot.name) v\(me.robot.appVersion) lang=\(me.robot.language)")

    case "state":
        let (host, port) = hostAndPort(rest)
        var config = loadConfig() ?? ToqueConfig(host: host, port: port)
        config.host = host; config.port = port
        let client = ToqueClient(config: config)
        guard try await verified(client, config: config, host: host) else { exit(2) }
        let state = try await client.state(wait: 5)
        line(summary(state))

    case "watch":
        let seconds = Int(rest.first ?? "30") ?? 30
        let (host, port) = hostAndPort(rest, index: 1)
        var config = loadConfig() ?? ToqueConfig(host: host, port: port)
        config.host = host; config.port = port
        let client = ToqueClient(config: config)
        guard try await verified(client, config: config, host: host) else { exit(2) }
        let end = Date().addingTimeInterval(TimeInterval(seconds))
        var since: Int?
        while Date() < end {
            let state = try await client.state(since: since, wait: 20)
            since = state.revision
            line("\(Date().formatted(date: .omitted, time: .standard))  \(summary(state))")
        }

    case "pause", "resume", "stop":
        let (host, port) = hostAndPort(rest)
        var config = loadConfig() ?? ToqueConfig(host: host, port: port)
        config.host = host; config.port = port
        let client = ToqueClient(config: config)
        guard try await verified(client, config: config, host: host) else { exit(2) }
        let reply: CommandReply = switch command {
        case "pause": try await client.pause()
        case "resume": try await client.resume()
        default: try await client.stop()
        }
        line("\(command): ok=\(reply.ok) rev=\(reply.revision)")

    default:
        FileHandle.standardError.write(Data("unknown command \(command)\n".utf8)); exit(64)
    }
} catch let error as ToqueError {
    FileHandle.standardError.write(Data("toque error: \(error)\n".utf8)); exit(1)
} catch {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8)); exit(1)
}
