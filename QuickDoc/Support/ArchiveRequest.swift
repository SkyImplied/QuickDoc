import Foundation

struct ArchiveRequest: Codable {
    enum Action: String, Codable, CaseIterable {
        case zip, seven, rar, separateZip, separateSeven, separateRar, encrypted, here, folder

        var separate: Bool { self == .separateZip || self == .separateSeven || self == .separateRar }
        var format: String {
            switch self {
            case .rar, .separateRar: return "rar"
            case .seven, .separateSeven: return "7z"
            default: return "zip"
            }
        }
        var extracting: Bool { self == .here || self == .folder }
        var title: String {
            switch self {
            case .zip: return "压缩为 ZIP"
            case .seven: return "压缩为 7Z"
            case .rar: return "压缩为 RAR"
            case .separateRar: return "分别压缩为 RAR"
            case .separateZip: return "分别压缩为 ZIP"
            case .separateSeven: return "分别压缩为 7Z"
            case .encrypted: return "加密压缩…"
            case .here: return "解压到当前目录"
            case .folder: return "解压到同名文件夹"
            }
        }
    }
    let action: Action
    let paths: [String]
    var created = Date()

    static func supports(_ url: URL) -> Bool {
        !url.hasDirectoryPath && ["zip","7z","rar","tar","gz","bz2","xz","tgz","tbz","tbz2","txz"].contains(url.pathExtension.lowercased())
    }
}
