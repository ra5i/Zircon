import Foundation

private func text(_ d: String) -> [String: Any] { ["type": "string", "description": d] }
private func num(_ d: String) -> [String: Any] { ["type": "integer", "description": d] }
private let appArg = text("Bundle ID of an app listed under Zircon MCP in Settings. Leave out for the home screen (SpringBoard).")

private func tool(_ n: String, _ d: String, _ p: [String: Any] = [:], _ need: [String] = []) -> [String: Any] {
    ["name": n, "description": d, "inputSchema": ["type": "object", "properties": p, "required": need] as [String: Any]]
}

private let tools: [[String: Any]] = [
    tool("screen_tree", "Views on screen with class, frame, text and view controller. Secure fields are not read.",
         ["depth": num("Levels to include"), "app": appArg]),
    tool("system_state", "iOS version, front app, lock state, battery and loaded tweaks."),
    tool("allowed_apps", "Apps that can be inspected."),
    tool("class_info", "Superclasses and method names of one Objective-C class.", ["name": text("Class name"), "app": appArg], ["name"]),
    tool("find_in_runtime", "Find classes, or methods with in=sel, by part of their name.",
         ["find": text("Text to look for"), "in": text("sel to search method names"), "prefix": text("Class name prefix"), "app": appArg], ["find"]),
    tool("trace_method", "Record calls to one method for a while. Objects and integers only. Then use read_calls.",
         ["class": text("Class name"), "sel": text("Selector"), "static": ["type": "boolean", "description": "Class method"],
          "seconds": num("How long, up to 300"), "app": appArg], ["class", "sel"]),
    tool("read_calls", "Calls recorded since the last read.", ["stop": ["type": "boolean", "description": "Stop all tracing"], "app": appArg]),
    tool("crash_reports", "List crash reports, or read one by name.", ["name": text("File name")]),
]

private let ops = ["screen_tree": "tree", "system_state": "sys", "allowed_apps": "apps", "class_info": "class",
                   "find_in_runtime": "class", "trace_method": "trace", "read_calls": "calls", "crash_reports": "crashes"]

private let cap = 80_000

private func clip(_ s: String) -> String {
    s.count <= cap ? s : String(s.prefix(cap)) + "\n[cut: the answer is too long. Use a smaller depth, a longer search text or a class prefix]"
}

func serve(host: String?) {
    var idle: DispatchWorkItem?
    defer { hang() }
    while let line = readLine() {
        idle?.cancel()
        guard let m = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
              let method = m["method"] as? String, let id = m["id"] else { continue }
        let p = m["params"] as? [String: Any] ?? [:]
        var out: [String: Any] = ["jsonrpc": "2.0", "id": id]
        switch method {
        case "initialize":
            out["result"] = ["protocolVersion": p["protocolVersion"] as? String ?? "2025-06-18",
                             "capabilities": ["tools": [String: Any]()],
                             "serverInfo": ["name": "zircon", "version": "0.0.3"]] as [String: Any]
        case "ping": out["result"] = [String: Any]()
        case "tools/list": out["result"] = ["tools": tools]
        case "tools/call":
            let name = p["name"] as? String ?? ""
            var reply = "", bad = true
            if let op = ops[name] {
                var q = p["arguments"] as? [String: Any] ?? [:]
                q["op"] = op
                q["id"] = 1
                do {
                    let d = try ask(q, host: host)
                    reply = clip(String(decoding: d, as: UTF8.self))
                    bad = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["err"] != nil
                } catch let e as Fail { reply = e.msg } catch { reply = error.localizedDescription }
            } else {
                reply = "Unknown tool \(name)"
            }
            out["result"] = ["content": [["type": "text", "text": reply]], "isError": bad] as [String: Any]
        default: out["error"] = ["code": -32601, "message": "Method not found"] as [String: Any]
        }
        if let d = try? JSONSerialization.data(withJSONObject: out) {
            FileHandle.standardOutput.write(d + Data("\n".utf8))
        }
        let w = DispatchWorkItem { hang() }
        idle = w
        DispatchQueue.global().asyncAfter(deadline: .now() + 30, execute: w)
    }
}
