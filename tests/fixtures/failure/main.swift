// Fixture for the Swift 6 `Failure` associated type on iOS 16 (library/adapters/swiftruntime/
// Sources/assoc_failure.c, engine step 1b). Built for iOS 18 (tests/fixtures/failure/build.sh), so the
// compiler uses AsyncSequence.Failure without availability checks, as Gemini does. Patched by Zircon
// and run on the iOS 16 simulator it must print "FIXTURE OK"; unpatched for Failure it crashes in
// swift_getAssociatedTypeWitness like Gemini 1.2026.4770304 did after sign-in.
import Foundation

struct MyErr: Error, Equatable { let code: Int }

// An app sequence with a concrete typed Failure: its witness is a plain type name.
struct Typed: AsyncSequence {
    typealias Element = Int
    typealias Failure = MyErr
    let fail: Bool
    struct AsyncIterator: AsyncIteratorProtocol {
        var n = 0
        let fail: Bool
        mutating func next() async throws(MyErr) -> Int? {
            n += 1
            if fail && n == 2 { throw MyErr(code: 7) }
            return n <= 3 ? n : nil
        }
    }
    func makeAsyncIterator() -> AsyncIterator { AsyncIterator(fail: fail) }
}

// An app wrapper whose Failure is Base.Failure: its witness names a generic parameter's Failure,
// which the iOS 16 demangler cannot evaluate.
struct Wrap<Base: AsyncSequence>: AsyncSequence {
    typealias Element = Base.Element
    typealias Failure = Base.Failure
    let base: Base
    struct AsyncIterator: AsyncIteratorProtocol {
        var it: Base.AsyncIterator
        mutating func next() async throws(Base.Failure) -> Base.Element? {
            try await it.next(isolation: nil)
        }
    }
    func makeAsyncIterator() -> AsyncIterator { AsyncIterator(it: base.makeAsyncIterator()) }
}

// Like AsyncShareSequence's state: a stored property whose layout depends on Base.Failure, so the
// type's metadata completion asks the runtime for the associated type.
struct Holder<Base: AsyncSequence> {
    var last: Result<Base.Element, Base.Failure>?
}

@inline(never) @_optimize(none)
func failureName<S: AsyncSequence>(_: S.Type) -> String { "\(S.Failure.self)" }

@inline(never) @_optimize(none)
func iteratorFailureName<I: AsyncIteratorProtocol>(_: I.Type) -> String { "\(I.Failure.self)" }

@inline(never) @_optimize(none)
func failureAsError<I: AsyncIteratorProtocol>(_: I.Type) -> any Error.Type { I.Failure.self }

@inline(never) @_optimize(none)
func holderSize<S: AsyncSequence>(_: S.Type) -> Int { MemoryLayout<Holder<S>>.size }

var failures = 0
func check(_ what: String, _ got: String, _ want: String) {
    let ok = got == want
    if !ok { failures += 1 }
    print("\(ok ? "PASS" : "FAIL") \(what): \(got)\(ok ? "" : " (want \(want))")")
}

let stream = AsyncStream<Int> { c in c.yield(1); c.finish() }
let throwing = AsyncThrowingStream<Int, any Error> { c in c.yield(1); c.finish() }

check("AsyncStream.Failure", failureName(AsyncStream<Int>.self), "Never")
check("AsyncThrowingStream.Failure", failureName(AsyncThrowingStream<Int, any Error>.self), "Error")
check("map(AsyncStream).Failure", failureName(AsyncMapSequence<AsyncStream<Int>, Int>.self), "Never")
check("Typed.Failure", failureName(Typed.self), "MyErr")
check("Wrap<Typed>.Failure", failureName(Wrap<Typed>.self), "MyErr")
check("Wrap<AsyncStream>.Failure", failureName(Wrap<AsyncStream<Int>>.self), "Never")
check("Typed.Iterator.Failure", iteratorFailureName(Typed.AsyncIterator.self), "MyErr")
check("Wrap<Typed>.Iterator.Failure", iteratorFailureName(Wrap<Typed>.AsyncIterator.self), "MyErr")
check("Wrap<AsyncStream>.Iterator.Failure", iteratorFailureName(Wrap<AsyncStream<Int>>.AsyncIterator.self), "Never")
check("Failure: Error", "\(failureAsError(Typed.AsyncIterator.self))", "MyErr")
check("Holder<Typed> size", "\(holderSize(Typed.self))", "\(MemoryLayout<Result<Int, MyErr>?>.size)")
check("Holder<Wrap<AsyncStream>> size", "\(holderSize(Wrap<AsyncStream<Int>>.self))",
      "\(MemoryLayout<Result<Int, Never>?>.size)")

// Iteration (next(isolation:)) with values and with a typed error.
var sum = 0
for try await x in Wrap(base: Typed(fail: false)) { sum += x }
check("iterate Wrap<Typed>", "\(sum)", "6")
var caught = "none"
do {
    for try await _ in Wrap(base: Typed(fail: true)) {}
} catch {
    caught = "\(error)"
}
check("typed error through Wrap<Typed>", caught, "\(MyErr(code: 7))")
var n = 0
for await x in stream { n += x }
check("iterate AsyncStream", "\(n)", "1")

print(failures == 0 ? "FIXTURE OK" : "FIXTURE FAILED \(failures)")
exit(failures == 0 ? 0 : 1)
