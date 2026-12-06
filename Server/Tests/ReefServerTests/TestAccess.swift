@testable import ReefServerLib

extension AccessPolicy {
    /// For tests of the API itself: no session needed (every request of a real server needs one, see `SecurityTests`).
    static var noLogin: AccessPolicy {
        var p = AccessPolicy()
        p.loginExempt = true
        return p
    }
}
