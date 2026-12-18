import Foundation

/// Where the Details panel sits in the main window: beside the list or under it.
enum InspectorPosition: String, CaseIterable, Identifiable {
    case right, bottom

    static let storageKey = "inspectorPosition"

    var id: String { rawValue }

    /// English source key for `loc`.
    var title: String {
        switch self {
        case .right: return "Right"
        case .bottom: return "Bottom"
        }
    }

    var systemImage: String {
        switch self {
        case .right: return "sidebar.right"
        case .bottom: return "rectangle.bottomhalf.inset.filled"
        }
    }
}
