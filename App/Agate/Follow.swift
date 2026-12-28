import Observation

/// Reads something for `owner`, now and each time what it read changes, and
/// hands it to `apply`, for AppKit's views: SwiftUI's do it by themselves.
/// Neither the reading nor what follows it keeps the owner.
@MainActor
func follow<Owner: AnyObject & Sendable, Value: Sendable>(
    _ owner: Owner, _ read: @escaping @MainActor (Owner) -> Value, _ apply: @escaping @MainActor (Owner, Value) -> Void
) {
    let value = withObservationTracking {
        read(owner)
    } onChange: { [weak owner] in
        Task { @MainActor [weak owner] in
            if let owner { follow(owner, read, apply) }
        }
    }
    apply(owner, value)
}
