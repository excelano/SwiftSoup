import Foundation

/// Counts the parses in progress. Marks made while any parse runs are parser
/// bookkeeping, and the parser rewrites source ranges as it closes elements, so
/// nothing recorded about a chain of ancestors then can be trusted afterwards.
enum ParseActivity {
    private static let lock = Mutex()
    nonisolated(unsafe) private static var active = 0

    static var isActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return active > 0
    }

    static func begin() {
        lock.lock()
        active += 1
        lock.unlock()
    }

    static func end() {
        lock.lock()
        active -= 1
        lock.unlock()
    }
}
