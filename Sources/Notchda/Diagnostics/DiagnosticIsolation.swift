import Foundation

nonisolated enum DiagnosticIsolation {
    static var isActive: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains { argument in
            ["--motion-audit", "--qa-scene", "--readme-demo", "--animation-demo", "--performance-check", "--self-check",
             "--visual-audit", "--screen-info", "--spaces-check", "--media-check",
             "--now-playing-info"].contains(argument)
        } || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || arguments.contains { $0.contains(".xctest") || $0 == "--testing-library" }
    }
}
