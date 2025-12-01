import Foundation
import Combine

/// Observable server state for UI updates
@MainActor
final class ServerStatus: ObservableObject {
    static let shared = ServerStatus()

    enum State: Equatable {
        case stopped
        case starting
        case running(port: UInt16)
        case error(String)

        var isRunning: Bool {
            if case .running = self { return true }
            return false
        }

        var statusText: String {
            switch self {
            case .stopped: return "Server stopped"
            case .starting: return "Starting..."
            case .running(let port): return "Running on port \(port)"
            case .error(let msg): return "Error: \(msg)"
            }
        }
    }

    enum ModelState: Equatable {
        case notLoaded
        case loading
        case loaded
        case error(String)

        var isReady: Bool {
            self == .loaded
        }

        var statusText: String {
            switch self {
            case .notLoaded: return "Model not loaded"
            case .loading: return "Loading model..."
            case .loaded: return "Model ready"
            case .error(let msg): return "Model error: \(msg)"
            }
        }
    }

    @Published var serverState: State = .stopped
    @Published var modelState: ModelState = .notLoaded
    @Published var requestCount: Int = 0
    @Published var lastRequestTime: Date?

    private init() {}

    func incrementRequestCount() {
        requestCount += 1
        lastRequestTime = Date()
    }
}
