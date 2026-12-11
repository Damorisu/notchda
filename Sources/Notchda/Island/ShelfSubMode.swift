import AppKit
import Foundation

enum ShelfSubMode: String, CaseIterable, Identifiable {
    case files = "파일"
    case clipboard = "클립"

    var id: String { rawValue }
}

