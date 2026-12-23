import LatticeKit
import Foundation

@MainActor
private func wait(_ label: String, until test: () -> Bool) async throws {
    for _ in 0..<300 {
        if test() { print("PASS", label); return }
        try await Task.sleep(for: .milliseconds(40))
    }
    require(false, label)
}

@MainActor
func verifyDevices(_ trusted: Account, new: Account) async throws {
    let source = Verification(), target = Verification()
    let a = Task { await source.watch(trusted) }
    let b = Task { await target.watch(new) }
    defer { a.cancel(); b.cancel() }
    try await wait("verification listeners") { source.ready && target.ready }
    require(await new.security().trust != .verified, "new session starts unverified")
    for reject in [true, false] {
        await target.request()
        try await wait("verification invitation identifies requesting device") {
            if case let .invited(id, _) = source.phase { return id == new.credentials.device }
            return false
        }
        await source.accept()
        try await wait("independent devices show the same verification sequence") {
            if case let .comparing(values) = source.phase {
                return target.phase == source.phase && [3, 7].contains(values.count)
            }
            return false
        }
        guard case let .comparing(values) = source.phase else { throw Problem.noSecrets }
        if reject {
            await source.respond(to: values, match: false)
            try await wait("remote mismatch cancelled") { target.phase == .cancelled }
            require(await new.security().trust != .verified, "rejected device remains unverified")
            await source.cancel()
            await target.cancel()
        } else {
            await target.respond(to: [], match: true)
            require(target.phase == .comparing(values), "ignore stale match action")
            await target.respond(to: values, match: true)
            await source.respond(to: values, match: true)
            try await wait("verification completed") { target.phase == .finished && source.phase == .finished }
        }
    }
    for _ in 0..<50 {
        if await new.security().trust == .verified { break }
        try await Task.sleep(for: .milliseconds(100))
    }
    require(await new.security().trust == .verified, "verified trust reported by SDK")
}
