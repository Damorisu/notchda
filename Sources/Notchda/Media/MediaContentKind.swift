import AppKit
import Foundation

nonisolated enum MediaContentKind: String, Codable, Equatable, CaseIterable, Identifiable, Sendable {
    case music
    case video
    case spokenAudio
    case unknown

    var id: String { rawValue }

    var title: String {
        switch self {
        case .music: "음악"
        case .video: "영상"
        case .spokenAudio: "팟캐스트·음성"
        case .unknown: "미디어"
        }
    }
}

nonisolated enum MediaSourceOrnamentPolicy: String, Codable, Equatable, CaseIterable, Identifiable, Sendable {
    case automatic
    case alwaysMusic
    case alwaysHidden

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: "자동 (음악만 표시)"
        case .alwaysMusic: "음악으로 표시"
        case .alwaysHidden: "접힘 장식 숨김"
        }
    }

    func resolvesMusicOrnament(for classifiedKind: MediaContentKind) -> Bool {
        switch self {
        case .automatic:
            return classifiedKind == .music
        case .alwaysMusic:
            return true
        case .alwaysHidden:
            return false
        }
    }
}

