import Foundation

/// Which terminals have been told they are off screen. A terminal in a hidden tab or
/// workspace keeps its shell running but stops drawing: Ghostty skips the work of a
/// surface it knows is covered, and nothing else tells it about tabs it has never heard of.
struct WorkspaceParking: Equatable {
    /// Surfaces told they are covered because their tab is not the one on screen.
    private(set) var parked: Set<UUID> = []

    struct Change: Equatable {
        /// Surfaces to tell they are covered.
        var park: Set<UUID> = []
        /// Surfaces back on screen, to tell whether the window can be seen.
        var unpark: Set<UUID> = []
    }

    /// Takes every surface the window holds and the ones on screen, and returns who to
    /// tell what. Each surface is told once per change; closed surfaces are forgotten.
    mutating func update(all: Set<UUID>, onScreen: Set<UUID>) -> Change {
        let hidden = all.subtracting(onScreen)
        let change = Change(park: hidden.subtracting(parked), unpark: parked.intersection(onScreen))
        parked = hidden
        return change
    }
}
