import Cocoa

enum SettingsPage: String, CaseIterable, Identifiable {
    case general
    case efficiencyTools
    case permissions
    case fileTypes
    case finder
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return L("通用")
        case .efficiencyTools: return L("效率工具")
        case .permissions: return L("权限与扩展")
        case .fileTypes: return L("新建文件类型")
        case .finder: return L("访达操作")
        case .about: return L("关于")
        }
    }

    var systemImage: String {
        switch self {
        case .general: return "gearshape"
        case .efficiencyTools: return "bolt.fill"
        case .permissions: return "checkmark.shield"
        case .fileTypes: return "doc.text"
        case .finder: return "folder"
        case .about: return "info.circle"
        }
    }
}

enum QuickDocDisplayMode: String, CaseIterable, Identifiable {
    case menuBarOnly
    case hiddenBoth
    case dockOnly
    case menuBarAndDock

    var id: String { rawValue }

    var title: String {
        switch self {
        case .menuBarOnly:
            return L("仅在菜单栏显示")
        case .hiddenBoth:
            return L("隐藏菜单栏和 Dock")
        case .dockOnly:
            return L("仅在 Dock 栏显示")
        case .menuBarAndDock:
            return L("菜单栏和 Dock 同时显示")
        }
    }

    var subtitle: String {
        switch self {
        case .menuBarOnly:
            return L("默认推荐，常驻状态栏，点击图标可快速打开设置。")
        case .hiddenBoth:
            return L("后台静默运行，不显示菜单栏与 Dock，可通过再次启动应用重新打开。")
        case .dockOnly:
            return L("保留当前传统窗口应用行为，仅通过 Dock 使用。")
        case .menuBarAndDock:
            return L("同时保留菜单栏入口与 Dock 图标，适合双入口习惯。")
        }
    }

    var activationPolicy: NSApplication.ActivationPolicy {
        switch self {
        case .menuBarOnly, .hiddenBoth:
            return .accessory
        case .dockOnly, .menuBarAndDock:
            return .regular
        }
    }

    var showsStatusItem: Bool {
        switch self {
        case .menuBarOnly, .menuBarAndDock:
            return true
        case .hiddenBoth, .dockOnly:
            return false
        }
    }
}

enum QuickDocAppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return L("跟随系统")
        case .light: return L("浅色")
        case .dark: return L("深色")
        }
    }

    var subtitle: String {
        switch self {
        case .system: return L("随 macOS 自动切换")
        case .light: return L("始终使用浅色外观")
        case .dark: return L("始终使用深色外观")
        }
    }

    var systemImage: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.fill"
        }
    }

    var appearance: NSAppearance? {
        switch self {
        case .system:
            return nil
        case .light:
            return NSAppearance(named: .aqua)
        case .dark:
            return NSAppearance(named: .darkAqua)
        }
    }
}

struct FileType: Identifiable, Hashable {
    let id: String
    private let storedTitle: String
    private let storedMenuTitle: String
    private let storedShortMenuTitle: String
    let pathExtension: String?
    let enabledByDefault: Bool

    var title: String { L(storedTitle) }
    var menuTitle: String { L(storedMenuTitle) }
    var shortMenuTitle: String { L(storedShortMenuTitle) }

    init(
        id: String,
        title: String,
        menuTitle: String,
        shortMenuTitle: String,
        pathExtension: String?,
        enabledByDefault: Bool
    ) {
        self.id = id
        self.storedTitle = title
        self.storedMenuTitle = menuTitle
        self.storedShortMenuTitle = shortMenuTitle
        self.pathExtension = pathExtension
        self.enabledByDefault = enabledByDefault
    }
}

struct MenuPreviewItem: Identifiable, Hashable {
    let id: String
    let title: String
    let templateCount: Int
}

struct CustomTemplate: Identifiable, Hashable {
    let id: String
    var displayName: String
    var fileTypeID: String
    var storedFileName: String
    var originalFileName: String
    var isVisibleInContextMenu: Bool

    var plistRepresentation: [String: Any] {
        [
            "id": id,
            "displayName": displayName,
            "fileTypeID": fileTypeID,
            "storedFileName": storedFileName,
            "originalFileName": originalFileName,
            "isVisibleInContextMenu": isVisibleInContextMenu
        ]
    }

    init(
        id: String,
        displayName: String,
        fileTypeID: String,
        storedFileName: String,
        originalFileName: String,
        isVisibleInContextMenu: Bool
    ) {
        self.id = id
        self.displayName = displayName
        self.fileTypeID = fileTypeID
        self.storedFileName = storedFileName
        self.originalFileName = originalFileName
        self.isVisibleInContextMenu = isVisibleInContextMenu
    }

    init?(plist: [String: Any]) {
        guard let id = plist["id"] as? String,
              let displayName = plist["displayName"] as? String,
              let fileTypeID = plist["fileTypeID"] as? String,
              let storedFileName = plist["storedFileName"] as? String,
              !storedFileName.contains("/"),
              storedFileName != ".",
              storedFileName != ".." else {
            return nil
        }

        self.id = id
        self.displayName = displayName
        self.fileTypeID = fileTypeID
        self.storedFileName = storedFileName
        self.originalFileName = plist["originalFileName"] as? String ?? storedFileName
        self.isVisibleInContextMenu = plist["isVisibleInContextMenu"] as? Bool ?? true
    }
}

struct TemplateFileType: Identifiable, Hashable {
    let id: String
    let title: String
    let pathExtension: String
}

enum TemplateMoveDirection {
    case up
    case down
}

struct OpenWithApplication: Identifiable, Hashable {
    let id: String
    var displayName: String
    var bundleIdentifier: String?
    var applicationPath: String
    var iconFileName: String?

    var plistRepresentation: [String: Any] {
        var payload: [String: Any] = [
            "id": id,
            "displayName": displayName,
            "applicationPath": applicationPath
        ]
        if let bundleIdentifier, !bundleIdentifier.isEmpty {
            payload["bundleIdentifier"] = bundleIdentifier
        }
        if let iconFileName, !iconFileName.isEmpty {
            payload["iconFileName"] = iconFileName
        }
        return payload
    }

    init(
        id: String,
        displayName: String,
        bundleIdentifier: String?,
        applicationPath: String,
        iconFileName: String?
    ) {
        self.id = id
        self.displayName = displayName
        self.bundleIdentifier = bundleIdentifier
        self.applicationPath = URL(fileURLWithPath: applicationPath).standardizedFileURL.path
        self.iconFileName = iconFileName
    }

    init?(plist: [String: Any]) {
        guard let id = plist["id"] as? String,
              !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let displayName = plist["displayName"] as? String,
              !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let rawPath = plist["applicationPath"] as? String else {
            return nil
        }

        let trimmedPath = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedPath.hasPrefix("/") else {
            return nil
        }

        let rawIconFileName = (plist["iconFileName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let validatedIconFileName: String?
        if let rawIconFileName, !rawIconFileName.isEmpty {
            guard !rawIconFileName.contains("/"),
                  rawIconFileName != ".",
                  rawIconFileName != ".." else {
                return nil
            }
            validatedIconFileName = rawIconFileName
        } else {
            validatedIconFileName = nil
        }

        let rawBundleID = (plist["bundleIdentifier"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.id = id
        self.displayName = displayName
        self.bundleIdentifier = (rawBundleID?.isEmpty == false) ? rawBundleID : nil
        self.applicationPath = URL(fileURLWithPath: trimmedPath).standardizedFileURL.path
        self.iconFileName = validatedIconFileName
    }
}
