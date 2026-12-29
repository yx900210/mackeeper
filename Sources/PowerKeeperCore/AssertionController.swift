import Foundation
import IOKit
import IOKit.pwr_mgt

public enum PowerAssertionKind: String, Equatable, Sendable {
    case display = "PreventUserIdleDisplaySleep"
    case systemIdle = "PreventUserIdleSystemSleep"
    case userActivity = "UserIsActive"
}

public struct HeldAssertion: Equatable, Sendable {
    public let id: IOPMAssertionID
    public let kind: PowerAssertionKind
    public let name: String
    public let createdAt: Date

    public init(id: IOPMAssertionID, kind: PowerAssertionKind, name: String, createdAt: Date = Date()) {
        self.id = id
        self.kind = kind
        self.name = name
        self.createdAt = createdAt
    }
}

public struct AssertionFailure: Error, Equatable, Sendable {
    public let code: Int32
    public let operation: String

    public var description: String {
        "\(operation) failed with IOReturn \(code)"
    }
}

public enum AssertionNames {
    public static let display = "PowerKeeper: keep display awake"
    public static let systemIdle = "PowerKeeper: prevent idle system sleep"
    public static let userActivity = "PowerKeeper: wake display"
}

/// Owns process-scoped IOKit power assertions.
///
/// Only `PreventUserIdleDisplaySleep` and `PreventUserIdleSystemSleep` are
/// created for keeping awake. `PreventSystemSleep` is deliberately not used:
/// Apple's SDK header marks it deprecated and unsupported.
public final class AssertionController {
    public private(set) var displayAssertion: HeldAssertion?
    public private(set) var systemIdleAssertion: HeldAssertion?
    public private(set) var userActivityAssertion: HeldAssertion?

    public init() {}

    deinit {
        releaseAll()
    }

    public var heldAssertions: [HeldAssertion] {
        [displayAssertion, systemIdleAssertion, userActivityAssertion].compactMap { $0 }
    }

    @discardableResult
    public func acquireDisplay() -> Result<HeldAssertion, AssertionFailure> {
        if let existing = displayAssertion { return .success(existing) }
        let result = createAssertion(
            type: kIOPMAssertionTypePreventUserIdleDisplaySleep,
            kind: .display,
            name: AssertionNames.display
        )
        if case .success(let assertion) = result {
            displayAssertion = assertion
        }
        return result
    }

    @discardableResult
    public func acquireSystemIdle() -> Result<HeldAssertion, AssertionFailure> {
        if let existing = systemIdleAssertion { return .success(existing) }
        let result = createAssertion(
            type: kIOPMAssertionTypePreventUserIdleSystemSleep,
            kind: .systemIdle,
            name: AssertionNames.systemIdle
        )
        if case .success(let assertion) = result {
            systemIdleAssertion = assertion
        }
        return result
    }

    /// Acquires both keep-awake assertions atomically. On failure, any
    /// assertion already created in this call is released.
    @discardableResult
    public func acquireKeepAwake() -> Result<[HeldAssertion], AssertionFailure> {
        switch acquireDisplay() {
        case .failure(let failure):
            return .failure(failure)
        case .success(let display):
            switch acquireSystemIdle() {
            case .failure(let failure):
                _ = release(display)
                displayAssertion = nil
                return .failure(failure)
            case .success(let systemIdle):
                return .success([display, systemIdle])
            }
        }
    }

    /// Declares the user active, which lights an already-asleep display and
    /// postpones display sleep. It does not unlock an already-locked screen.
    @discardableResult
    public func declareUserActivity() -> Result<HeldAssertion, AssertionFailure> {
        var assertionID: IOPMAssertionID = 0
        let result = IOPMAssertionDeclareUserActivity(
            AssertionNames.userActivity as CFString,
            kIOPMUserActiveLocal,
            &assertionID
        )
        guard result == kIOReturnSuccess else {
            return .failure(AssertionFailure(code: result, operation: "IOPMAssertionDeclareUserActivity"))
        }
        let assertion = HeldAssertion(id: assertionID, kind: .userActivity, name: AssertionNames.userActivity)
        userActivityAssertion = assertion
        return .success(assertion)
    }

    @discardableResult
    public func releaseUserActivity() -> Bool {
        guard let assertion = userActivityAssertion else { return true }
        let released = release(assertion)
        userActivityAssertion = nil
        return released
    }

    /// Releases every assertion held by this controller. Returns false if any
    /// IOKit release call failed.
    @discardableResult
    public func releaseAll() -> Bool {
        var allReleased = true
        if let assertion = systemIdleAssertion {
            allReleased = release(assertion) && allReleased
            systemIdleAssertion = nil
        }
        if let assertion = displayAssertion {
            allReleased = release(assertion) && allReleased
            displayAssertion = nil
        }
        if let assertion = userActivityAssertion {
            allReleased = release(assertion) && allReleased
            userActivityAssertion = nil
        }
        return allReleased
    }

    private func createAssertion(
        type: String,
        kind: PowerAssertionKind,
        name: String
    ) -> Result<HeldAssertion, AssertionFailure> {
        var assertionID: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(
            type as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            name as CFString,
            &assertionID
        )
        guard result == kIOReturnSuccess else {
            return .failure(AssertionFailure(code: result, operation: "IOPMAssertionCreateWithName(\(kind.rawValue))"))
        }
        return .success(HeldAssertion(id: assertionID, kind: kind, name: name))
    }

    private func release(_ assertion: HeldAssertion) -> Bool {
        IOPMAssertionRelease(assertion.id) == kIOReturnSuccess
    }
}
