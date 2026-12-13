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

final class Box {
    let lock = NSLock()
    var sem = DispatchSemaphore(value: 0)
    var out = Data()
    var why: Error?
    var want = 0
}

nonisolated(unsafe) var live: (Sess, Box)?
nonisolated(unsafe) var turn = 0
let gate = DispatchQueue(label: "zai.gate")

func open(_ host: String?) throws -> (Sess, Box) {
    if let l = live, !l.0.over { return l }
    guard let me = ident() else { throw Fail(msg: "This Mac is not paired. Open Zircon RC and pair first.") }
    let via: Via
    if let h = host {
        via = .net(Peer(name: h, host: h))
    } else {
        guard let d = try? USBMux.devs().first else { throw Fail(msg: "No iPhone on USB. Plug it in, or use --host.") }
        via = .usb(d)
    }
    let sess: Sess
    do { sess = try Sess(via: via, ident: me) } catch { throw Fail(msg: error.localizedDescription) }
    let box = Box()
    sess.onair = { d in
        let n = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["id"] as? Int
        box.lock.lock()
        defer { box.lock.unlock() }
        if let n, n != box.want { return }
        box.out = d
        box.sem.signal()
    }
    sess.onend = { e in
        box.lock.lock()
        box.why = e
        box.sem.signal()
        box.lock.unlock()
    }
    sess.go()
    live = (sess, box)
    return (sess, box)
}

func wire(_ q: [String: Any], host: String?) throws -> Data {
    var q = q
    let (sess, box) = try open(host)
    turn += 1
    box.lock.lock()
    box.want = turn
    box.out = Data()
    box.sem = DispatchSemaphore(value: 0)
    let sem = box.sem
    box.lock.unlock()
    q["id"] = turn
    let body = try JSONSerialization.data(withJSONObject: q)
    if body.count > 4096 { throw Fail(msg: "The request is too long") }
    sess.send(.ask, body)
    let late = sem.wait(timeout: .now() + 15) == .timedOut
    box.lock.lock()
    defer { box.lock.unlock() }
    if !box.out.isEmpty { return box.out }
    sess.onend = nil
    sess.stop()
    live = nil
    throw Fail(msg: late ? "No answer from the iPhone" : box.why?.localizedDescription ?? "The session ended")
}

func mail(_ q: [String: Any], _ p: String) throws -> Data {
    let rq = p + ".req", rs = p + ".res"
    try? FileManager.default.removeItem(atPath: rs)
    try JSONSerialization.data(withJSONObject: q).write(to: URL(fileURLWithPath: rq), options: .atomic)
    for _ in 0 ..< 400 {
        usleep(20000)
        if let d = FileManager.default.contents(atPath: rs), !d.isEmpty { return d }
    }
    throw Fail(msg: "No answer from the mailbox")
}

func ask(_ q: [String: Any], host: String?) throws -> Data {
    try gate.sync {
        if let p = ProcessInfo.processInfo.environment["ZAI_MAILBOX"] { return try mail(q, p) }
        let fresh = live == nil || live!.0.over
        do { return try wire(q, host: host) } catch {
            if fresh || ["trace", "calls"].contains(q["op"] as? String ?? "") { throw error }
            return try wire(q, host: host)
        }
    }
}

func hang() {
    gate.sync {
        live?.0.onend = nil
        live?.0.stop()
        live = nil
    }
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
