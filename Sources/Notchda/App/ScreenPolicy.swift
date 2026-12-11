import AppKit
import Foundation

enum ScreenPolicy: String, CaseIterable, Identifiable {
    case notchedDisplay
    case activeDisplay

    var id: String { rawValue }

    var title: String {
        switch self {
        case .notchedDisplay: "내장/노치 디스플레이"
        case .activeDisplay: "현재 디스플레이"
        }
    }
}

