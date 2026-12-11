import Foundation

func die(_ m: String) -> Never {
    FileHandle.standardError.write(Data((m + "\n").utf8))
    exit(1)
}

let a = Array(CommandLine.arguments.dropFirst())
guard let op = a.first, op != "-h", op != "help" else {
    print("""
    zai tree [depth] | sys | class <Name> | find <text> [sel] | crashes [file] | raw '<json>'
    Options: --host <iPhone IP>  (default: USB)
    The iPhone needs Zircon AI switched on in Settings. Output is JSON.
    """)
    exit(0)
}
var rest = Array(a.dropFirst())
var host: String?
if let i = rest.firstIndex(of: "--host"), i + 1 < rest.count {
    host = rest[i + 1]
    rest.removeSubrange(i ... i + 1)
}
var q: [String: Any] = ["op": op, "id": 1]
switch op {
case "tree": if let d = rest.first, let n = Int(d) { q["depth"] = n }
case "sys": break
case "class": guard let n = rest.first else { die("give a class name") }; q["name"] = n
case "find": guard let n = rest.first else { die("give text") }; q["find"] = n; q["op"] = "class"; if rest.count > 1 { q["in"] = "sel" }
case "crashes": if let n = rest.first { q["name"] = n }
case "raw":
    guard let r = rest.first, let d = r.data(using: .utf8), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { die("bad json") }
    q = j
default: die("unknown command \(op)")
}
var found: Ident?
if let p = ProcessInfo.processInfo.environment["ZAI_KEY"], let s = try? String(contentsOfFile: p, encoding: .utf8) {
    let w = s.split(whereSeparator: \.isWhitespace).map(String.init)
    if w.count == 2, let k = Data(hexString: w[1]), k.count == 32 { found = Ident(id: w[0], key: .init(data: k)) }
} else {
    found = Ident.load()
}
guard let me = found else { die("This Mac is not paired. Open Zircon RC and pair first.") }
let via: Via
if let h = host {
    via = .net(Peer(name: h, host: h))
} else {
    guard let d = try? USBMux.devs().first else { die("No iPhone on USB. Plug it in, or use --host.") }
    via = .usb(d)
}
let sess: Sess
do { sess = try Sess(via: via, ident: me) } catch { die("\(error.localizedDescription)") }
let sem = DispatchSemaphore(value: 0)
nonisolated(unsafe) var out = Data()
sess.onair = { out = $0; sem.signal() }
sess.onend = { _ in sem.signal() }
sess.go()
sess.send(.ask, try! JSONSerialization.data(withJSONObject: q))
if sem.wait(timeout: .now() + 15) == .timedOut { die("No answer from the iPhone") }
if out.isEmpty { die("The session ended") }
FileHandle.standardOutput.write(out + Data("\n".utf8))
sess.stop()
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
