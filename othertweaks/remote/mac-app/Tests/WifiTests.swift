import CryptoKit
import Foundation
import Testing
@testable import ZirconRC

private let live = ProcessInfo.processInfo.environment["ZRC_MOCK"] != nil

@MainActor @Test(.enabled(if: live)) func findAndJoin() async throws {
    let me = Ident(id: String(repeating: "a", count: 32), key: SymmetricKey(data: Data(repeating: 0x11, count: 32)))
    let box = Box()
    let f = Finder()
    f.run(hit: { box.add($0) }, done: { _ in box.fin() })
    for _ in 0..<80 where box.first == nil { try await Task.sleep(for: .milliseconds(100)) }
    f.halt()
    let p = try #require(box.first)
    #expect(p.name == "Mock iPhone")
    let s = try Sess(via: .net(p), ident: me)
    let end = Box()
    s.onend = { end.err = $0 }
    s.go()
    s.tap(.down, id: 0, x: 0.5, y: 0.25, at: 1)
    s.tap(.up, id: 0, x: 0.5, y: 0.25, at: 1.1)
    s.key(page: 7, use: 4, down: true)
    try await Task.sleep(for: .seconds(2))
    #expect(!s.over && end.err == nil)
    s.stop()
}

@Test(.enabled(if: live)) func unpairedProbe() throws {
    #expect(Finder.probe("127.0.0.1", ms: 1000) == "Mock iPhone")
    let me = Ident(id: String(repeating: "b", count: 32), key: SymmetricKey(data: Data(repeating: 1, count: 32)))
    #expect(throws: Sess.Fail.self) { try Sess(via: .net(Peer(name: "x", host: "127.0.0.1")), ident: me) }
}

final class Box: @unchecked Sendable {
    private let lock = NSLock()
    private var list = [Peer]()
    var err: Error?
    var first: Peer? { lock.lock(); defer { lock.unlock() }; return list.first }
    func add(_ p: Peer) { lock.lock(); list.append(p); lock.unlock() }
    func fin() {}
}
