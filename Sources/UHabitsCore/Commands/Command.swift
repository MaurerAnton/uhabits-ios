// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Base protocol for all undoable/fire-and-forget commands matching `org.isoron.uhabits.core.commands.Command`.
public protocol Command: AnyObject {
    var name: String { get }
    func run()
}

public extension Command {
    var name: String { String(describing: type(of: self)) }
}

/// Executes commands synchronously or asynchronously and notifies listeners,
/// matching `org.isoron.uhabits.core.commands.CommandRunner` with additional undo stack support.
public final class CommandRunner {
    public final class ListenerToken {
        fileprivate let id = UUID()
        fileprivate let handler: (Command) -> Void
        fileprivate init(handler: @escaping (Command) -> Void) {
            self.handler = handler
        }
    }

    private var listeners: [ListenerToken] = []
    private var undoStack: [() -> Void] = []
    private let undoLimit: Int
    private let lock = NSLock()

    public init(undoLimit: Int = 50) {
        self.undoLimit = undoLimit
    }

    public func run(_ command: Command) {
        command.run()
        notifyListeners(command)
    }

    @discardableResult
    public func addListener(_ handler: @escaping (Command) -> Void) -> ListenerToken {
        let token = ListenerToken(handler: handler)
        lock.lock()
        listeners.append(token)
        lock.unlock()
        return token
    }

    public func removeListener(_ token: ListenerToken) {
        lock.lock()
        listeners.removeAll { $0 === token }
        lock.unlock()
    }

    public func notifyListeners(_ command: Command) {
        lock.lock()
        let snapshot = listeners
        lock.unlock()
        for l in snapshot {
            l.handler(command)
        }
    }

    public var canUndo: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !undoStack.isEmpty
    }

    public func pushUndo(_ block: @escaping () -> Void) {
        lock.lock()
        defer { lock.unlock() }
        undoStack.append(block)
        if undoStack.count > undoLimit {
            undoStack.removeFirst()
        }
    }

    public func undo() {
        lock.lock()
        let block = undoStack.popLast()
        lock.unlock()
        block?()
        notifyListeners(UndoCommand())
    }

    public func clearUndoStack() {
        lock.lock()
        undoStack.removeAll()
        lock.unlock()
    }
}

public final class UndoCommand: Command {
    public init() {}
    public func run() {}
}
