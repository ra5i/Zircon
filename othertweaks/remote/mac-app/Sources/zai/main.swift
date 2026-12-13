import Foundation

func die(_ m: String) -> Never {
    FileHandle.standardError.write(Data((m + "\n").utf8))
    exit(1)
}

struct Fail: Error { let msg: String }

func ident() -> Ident? {
    if let p = ProcessInfo.processInfo.environment["ZAI_KEY"], let s = try? String(contentsOfFile: p, encoding: .utf8) {
        let w = s.split(whereSeparator: \.isWhitespace).map(String.init)
        guard w.count == 2, let k = Data(hexString: w[1]), k.count == 32 else { return nil }
        return Ident(id: w[0], key: .init(data: k))
    }
    return Ident.load()
}

func ask(_ q: [String: Any], host: String?) throws -> Data {
    guard let me = ident() else { throw Fail(msg: "This Mac is not paired. Open Zircon RC and pair first.") }
    let via: Via
    if let h = host {
        via = .net(Peer(name: h, host: h))
    } else {
        guard let d = try? USBMux.devs().first else { throw Fail(msg: "No iPhone on USB. Plug it in, or use --host.") }
        via = .usb(d)
    }
    let sess = try Sess(via: via, ident: me)
    let sem = DispatchSemaphore(value: 0)
    nonisolated(unsafe) var out = Data()
    sess.onair = { out = $0; sem.signal() }
    sess.onend = { _ in sem.signal() }
    sess.go()
    defer { sess.stop() }
    sess.send(.ask, try JSONSerialization.data(withJSONObject: q))
    if sem.wait(timeout: .now() + 15) == .timedOut { throw Fail(msg: "No answer from the iPhone") }
    if out.isEmpty { throw Fail(msg: "The session ended") }
    return out
}

var rest = Array(CommandLine.arguments.dropFirst())
var host: String?
if let i = rest.firstIndex(of: "--host"), i + 1 < rest.count {
    host = rest[i + 1]
    rest.removeSubrange(i ... i + 1)
}
var app: String?
if let i = rest.firstIndex(of: "--app"), i + 1 < rest.count {
    app = rest[i + 1]
    rest.removeSubrange(i ... i + 1)
}
guard let op = rest.first, op != "-h", op != "help" else {
    print("""
    zai mcp                      run as an MCP server over stdio
    zai tree [depth] | sys | class <Name> | find <text> [sel] | crashes [file]
    zai trace <Class> <selector> [seconds] | calls [stop] | apps | raw '<json>'
    Options: --host <iPhone IP> (default: USB), --app <bundle id> (inside an app you listed in Settings)
    The iPhone needs Zircon MCP switched on in Settings. Output is JSON.
    """)
    exit(0)
}
rest.removeFirst()
if op == "mcp" {
    serve(host: host)
    exit(0)
}
var q: [String: Any] = ["op": op, "id": 1]
if let p = app { q["app"] = p }
switch op {
case "tree": if let d = rest.first, let n = Int(d) { q["depth"] = n }
case "sys", "apps": break
case "class": guard let n = rest.first else { die("give a class name") }; q["name"] = n
case "find": guard let n = rest.first else { die("give text") }; q["find"] = n; q["op"] = "class"; if rest.count > 1 { q["in"] = "sel" }
case "crashes": if let n = rest.first { q["name"] = n }
case "trace":
    guard rest.count >= 2 else { die("give a class and a selector") }
    q["class"] = rest[0]; q["sel"] = rest[1]
    if rest.count > 2, let n = Int(rest[2]) { q["seconds"] = n }
case "calls": if rest.first == "stop" { q["stop"] = true }
case "raw":
    guard let r = rest.first, let d = r.data(using: .utf8), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { die("bad json") }
    q = j
default: die("unknown command \(op)")
}
do {
    FileHandle.standardOutput.write(try ask(q, host: host) + Data("\n".utf8))
} catch let e as Fail {
    die(e.msg)
} catch {
    die(error.localizedDescription)
}
exit(0)

extension Data {
    init?(hexString h: String) {
        guard h.count % 2 == 0 else { return nil }
        var d = Data()
        var i = h.startIndex
        while i < h.endIndex {
            let j = h.index(i, offsetBy: 2)
            guard let b = UInt8(h[i ..< j], radix: 16) else { return nil }
            d.append(b)
            i = j
        }
        self = d
    }
}
