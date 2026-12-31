import Cocoa
import DiskArbitration
import FinderSync
import os

private let quickDocSettingsDidChangeNotification = "com.skyimplied.QuickDoc.settingsDidChange" as CFString

private func quickDocSettingsDidChange(
    _ center: CFNotificationCenter?,
    _ observer: UnsafeMutableRawPointer?,
    _ name: CFNotificationName?,
    _ object: UnsafeRawPointer?,
    _ userInfo: CFDictionary?
) {
    guard let observer else { return }
    let sync = Unmanaged<FinderSync>.fromOpaque(observer).takeUnretainedValue()
    DispatchQueue.main.async {
        sync.refreshMonitoredDirectories(reason: "settings notification")
    }
}

private struct CustomTemplateDefinition {
    let id: String
    let displayName: String
    let fileTypeID: String
    let storedFileName: String
    let isVisibleInContextMenu: Bool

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
        self.isVisibleInContextMenu = plist["isVisibleInContextMenu"] as? Bool ?? true
    }
}

private struct OpenWithApplicationDefinition {
    let id: String
    let displayName: String
    let bundleIdentifier: String?
    let applicationPath: String
    let iconFileName: String?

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

private struct OpenWithMenuAction {
    let application: OpenWithApplicationDefinition
    let selection: FinderActionSelection
}

private typealias SharedSettings = (
    enabledFileTypes: [String]?,
    customExtensions: [String]?,
    customTemplates: [CustomTemplateDefinition]?,
    menuOrder: [String]?,
    terminalDirectEnabled: Bool?,
    selectedTerminalAppPath: String?,
    pathCopyEnabled: Bool?,
    quickActionsEnabled: Bool?,
    quickActionsExpanded: Bool?,
    copyActionEnabled: Bool?,
    pasteActionEnabled: Bool?,
    cutActionEnabled: Bool?,
    permanentDeleteEnabled: Bool?,
    externalVolumeContextMenuEnabled: Bool?,
    contextMenuIconsEnabled: Bool?,
    simplifiedMenuNames: Bool?,
    openWithAppsEnabled: Bool?,
    openWithApps: [OpenWithApplicationDefinition]?
)

private struct FinderActionSelection {
    let urls: [URL]
    let context: String?
}

private struct StoredMenuActionContext {
    let origin: FinderMenuOrigin
    let rememberedDirectoryPath: String?
    let rememberedSelectionPaths: [String]
}

private struct ToolbarFrontWindowSnapshot {
    let directory: FinderFrontWindowQuery
    let selection: FinderSelectionQuery
}

private struct SettingsFileSignature: Equatable {
    let path: String
    let device: UInt64
    let inode: UInt64
    let modificationSeconds: Int64
    let modificationNanoseconds: Int64
    let size: Int64
}

final class FinderSync: FIFinderSync {
    private let logger = Logger(subsystem: "com.skyimplied.QuickDoc", category: "FinderSync")
    private var menuDefinitionsByTag: [Int: FileDefinition] = [:]
    private var actionSelectionsByTag: [Int: FinderActionSelection] = [:]
    private var openWithActionsByTag: [Int: OpenWithMenuAction] = [:]
    private var nextActionSelectionTag = 10_000
    private var menuActionContext = StoredMenuActionContext(origin: .other, rememberedDirectoryPath: nil, rememberedSelectionPaths: [])
    private lazy var menuIcon: NSImage = {
        if let image = Self.iconImage(named: "新建文件icon", size: NSSize(width: 18, height: 18)) {
            return image
        }

        let fallback = NSImage(systemSymbolName: "doc.badge.plus", accessibilityDescription: L("新建文件")) ?? NSImage()
        fallback.size = NSSize(width: 18, height: 18)
        fallback.isTemplate = true
        return fallback
    }()
    private lazy var toolbarIcon: NSImage = {
        if let image = Self.fixedSizeIcon(named: "工具栏", size: NSSize(width: 18, height: 18), isTemplate: true) {
            return image
        }

        let fallback = NSImage(systemSymbolName: "doc.badge.plus", accessibilityDescription: "QuickDoc") ?? NSImage()
        fallback.size = NSSize(width: 18, height: 18)
        fallback.isTemplate = true
        return fallback
    }()
    private lazy var terminalIcon: NSImage = {
        Self.iconImage(named: "终端直达", size: NSSize(width: 18, height: 18))
        ?? NSImage(systemSymbolName: "terminal", accessibilityDescription: L("在终端中打开"))
        ?? NSImage()
    }()
    private lazy var openWithIcon: NSImage = {
        if let image = Self.iconImage(named: "使用其他应用打开", size: NSSize(width: 18, height: 18)) {
            return image
        }

        let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
        let fallback = NSImage(systemSymbolName: "arrow.up.forward.app", accessibilityDescription: L("使用其他应用打开"))?
            .withSymbolConfiguration(config)
            ?? NSImage()
        fallback.isTemplate = true
        return fallback
    }()
    private lazy var pathCopyIcon: NSImage = {
        Self.iconImage(named: "文件路径", size: NSSize(width: 18, height: 18))
        ?? NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: L("复制当前路径"))
        ?? NSImage()
    }()
    private lazy var quickActionsIcon: NSImage = {
        Self.iconImage(named: "快捷操作", size: NSSize(width: 18, height: 18))
        ?? NSImage(systemSymbolName: "wrench.and.screwdriver", accessibilityDescription: L("快捷操作"))
        ?? NSImage()
    }()
    private lazy var copyActionIcon: NSImage = {
        Self.iconImage(named: "复制", size: NSSize(width: 18, height: 18))
        ?? NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: L("拷贝"))
        ?? NSImage()
    }()
    private lazy var pasteActionIcon: NSImage = {
        Self.iconImage(named: "粘贴", size: NSSize(width: 18, height: 18))
        ?? NSImage(systemSymbolName: "clipboard", accessibilityDescription: L("粘贴"))
        ?? NSImage()
    }()
    private lazy var cutActionIcon: NSImage = {
        Self.iconImage(named: "剪切", size: NSSize(width: 18, height: 18))
        ?? NSImage(systemSymbolName: "scissors", accessibilityDescription: L("剪切"))
        ?? NSImage()
    }()
    private lazy var permanentDeleteIcon: NSImage = {
        Self.iconImage(named: "彻底删除", size: NSSize(width: 18, height: 18))
        ?? NSImage(systemSymbolName: "trash.slash", accessibilityDescription: L("彻底删除"))
        ?? NSImage()
    }()
    private var menuItemIconsByID: [String: NSImage] = [:]
    private var cachedSharedSettings: SharedSettings?
    private var cachedSettingsFileSignature: SettingsFileSignature?
    private var lastMonitoredSettingsSignature: SettingsFileSignature?
    private var cachedSelectedItemURLs: [URL]?
    private var cachedPasteboardChangeCount = -1
    private var cachedPasteboardURLs: [URL] = []
    private var openWithAppIconsByFileName: [String: NSImage] = [:]

    private static let enabledFileTypesKey = "enabledFileTypes"
    private static let customExtensionsKey = "customExtensions"
    private static let customTemplatesKey = "customTemplates"
    private static let menuOrderKey = "menuOrder"
    private static let terminalDirectEnabledKey = "terminalDirectEnabled"
    private static let selectedTerminalAppPathKey = "selectedTerminalAppPath"
    private static let pathCopyEnabledKey = "pathCopyEnabled"
    private static let quickActionsEnabledKey = "quickActionsEnabled"
    private static let quickActionsExpandedKey = "quickActionsExpanded"
    private static let copyActionEnabledKey = "copyActionEnabled"
    private static let pasteActionEnabledKey = "pasteActionEnabled"
    private static let cutActionEnabledKey = "cutActionEnabled"
    private static let permanentDeleteEnabledKey = "permanentDeleteEnabled"
    private static let externalVolumeContextMenuEnabledKey = FinderMenuTargetPolicy.externalVolumeContextMenuEnabledKey
    private static let contextMenuIconsEnabledKey = "contextMenuIconsEnabled"
    private static let simplifiedMenuNamesKey = "simplifiedMenuNames"
    private static let openWithAppsEnabledKey = FinderMenuTargetPolicy.openWithAppsEnabledKey
    private static let openWithAppsKey = FinderMenuTargetPolicy.openWithAppsKey
    private static let settingsDidChangeNotification = CFNotificationName(quickDocSettingsDidChangeNotification)
    private static let diagnosticsEnabled = ProcessInfo.processInfo.environment["QUICKDOC_FINDER_DIAGNOSTICS"] == "1"
    private static let maximumDiagnosticLogSize: UInt64 = 1_000_000
    private static let quickDocCutPasteboardType = NSPasteboard.PasteboardType("com.skyimplied.QuickDoc.cut-files")
    private static let finderNodeReferencePasteboardType = NSPasteboard.PasteboardType("com.apple.finder.noderef")
    private static let permanentDeleteHost = "permanent-delete"
    private static let permanentDeleteRequestQueryKey = "request"
    private static let finderErrorHost = "finder-error"
    private static let finderErrorMessageQueryKey = "message"
    private static let finderNoticeHost = "finder-notice"
    private static let finderNoticeActionQueryKey = "action"
    private static let openEfficiencyActionValue = "open-efficiency"
    private static let openWithHost = "open-with"
    private static let openWithRequestQueryKey = "request"
    private static let customMenuIDPrefix = "custom."
    private static let finderBundleIdentifier = "com.apple.finder"
    private static let mainAppBundleIdentifier = "com.skyimplied.QuickDoc"
    private static let systemTerminalBundleIdentifier = "com.apple.Terminal"
    private static let builtInIconResourceNames: [String: String] = [
        "txt": "txt",
        "md": "md",
        "docx": "word_icon",
        "xlsx": "excel",
        "csv": "CSV",
        "pptx": "PPT",
        "json": "json",
        "blank": "空白",
        "py": "python",
        "html": "html",
        "sh": "shell",
        "rtf": "rtf"
    ]
    private static let builtInShortTitleKeys: [String: String] = [
        "txt": "TXT",
        "md": "Markdown",
        "docx": "Word",
        "xlsx": "Excel",
        "csv": "CSV",
        "pptx": "PowerPoint",
        "json": "JSON",
        "blank": "空白文件",
        "py": "Python",
        "html": "HTML",
        "sh": "Shell",
        "rtf": "RTF"
    ]
    private static var resourceBundle: Bundle {
        Bundle(for: FinderSync.self)
    }

    private var monitoringSignalsStarted = false
    private var settingsDirectorySource: DispatchSourceFileSystemObject?
    private var workspaceObservers: [NSObjectProtocol] = []

    private func monitoredDirectoryURLs() -> [URL] {
        let settings = readSharedSettings()
        let enabled = FinderMenuTargetPolicy.externalVolumeContextMenuEnabled(
            sharedValue: settings.externalVolumeContextMenuEnabled
        )
        let paths = FinderMenuTargetPolicy.monitoredDirectoryPaths(
            homePath: "/Users/\(NSUserName())",
            externalContextMenuEnabled: enabled,
            volumes: enabled ? externalVolumeCandidates() : []
        )
        return existingDirectoryURLs(at: paths)
    }

    private func existingDirectoryURLs(at paths: [String]) -> [URL] {
        let fileManager = FileManager.default
        return paths.compactMap { path in
            let standardizedURL = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: standardizedURL.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else {
                return nil
            }
            return standardizedURL
        }
    }

    /// Mount points only. Resource values and DiskArbitration describe the
    /// volume; they do not list or write anything inside it.
    private func externalVolumeCandidates() -> [ExternalVolumeAttributes] {
        let keys: Set<URLResourceKey> = [
            .volumeIsLocalKey,
            .volumeIsInternalKey,
            .volumeIsBrowsableKey,
            .volumeIsRootFileSystemKey
        ]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: [.skipHiddenVolumes]) ?? []
        guard let session = DASessionCreate(kCFAllocatorDefault) else { return [] }

        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: keys),
                  values.volumeIsRootFileSystem != true,
                  let isLocal = values.volumeIsLocal,
                  let isInternal = values.volumeIsInternal,
                  let isBrowsable = values.volumeIsBrowsable,
                  let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, url as CFURL),
                  let description = DADiskCopyDescription(disk) as? [String: Any],
                  let deviceInternal = description[kDADiskDescriptionDeviceInternalKey as String] as? Bool,
                  let deviceProtocol = description[kDADiskDescriptionDeviceProtocolKey as String] as? String else {
                return nil
            }
            return ExternalVolumeAttributes(
                path: url.standardizedFileURL.path,
                isLocal: isLocal,
                isInternal: isInternal,
                isBrowsable: isBrowsable,
                deviceInternal: deviceInternal,
                deviceProtocol: deviceProtocol
            )
        }
    }

    private func startMonitoringSignals() {
        guard !monitoringSignalsStarted else { return }
        monitoringSignalsStarted = true

        let center = NSWorkspace.shared.notificationCenter
        let names = [
            NSWorkspace.didMountNotification,
            NSWorkspace.didUnmountNotification,
            NSWorkspace.didRenameVolumeNotification
        ]
        workspaceObservers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.refreshMonitoredDirectories(reason: "volume \(name.rawValue)")
            }
        }

        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            Unmanaged.passUnretained(self).toOpaque(),
            quickDocSettingsDidChange,
            Self.settingsDidChangeNotification.rawValue,
            nil,
            .deliverImmediately
        )
        watchSettingsDirectory()
    }

    private func watchSettingsDirectory() {
        let directory = Self.sharedSettingsURL.deletingLastPathComponent()
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return
        }
        let descriptor = open(directory.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write, .rename, .delete],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            self?.refreshMonitoredDirectories(reason: "settings file")
        }
        source.setCancelHandler {
            close(descriptor)
        }
        settingsDirectorySource = source
        source.resume()
    }

    private func stopMonitoringSignals() {
        guard monitoringSignalsStarted else { return }
        monitoringSignalsStarted = false
        CFNotificationCenterRemoveObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            Unmanaged.passUnretained(self).toOpaque(),
            Self.settingsDidChangeNotification,
            nil
        )
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.forEach { center.removeObserver($0) }
        workspaceObservers.removeAll()
        settingsDirectorySource?.cancel()
        settingsDirectorySource = nil
    }

    private let builtInDefinitions: [FileDefinition] = [
        FileDefinition(id: "txt", title: "新建 TXT 文件", baseName: "新建 TXT 文件", pathExtension: "txt"),
        FileDefinition(id: "md", title: "新建 Markdown 文件", baseName: "新建 Markdown 文件", pathExtension: "md"),
        FileDefinition(id: "docx", title: "新建 Word 文档", baseName: "新建 Word 文档", pathExtension: "docx", bundledTemplateExtension: "docx"),
        FileDefinition(id: "xlsx", title: "新建 Excel 表格", baseName: "新建 Excel 表格", pathExtension: "xlsx", bundledTemplateExtension: "xlsx"),
        FileDefinition(id: "csv", title: "新建 CSV 表格", baseName: "新建 CSV 表格", pathExtension: "csv", text: "\u{FEFF}Column A,Column B\r\n"),
        FileDefinition(id: "pptx", title: "新建 PowerPoint 演示文稿", baseName: "新建 PowerPoint 演示文稿", pathExtension: "pptx", bundledTemplateExtension: "pptx"),
        FileDefinition(id: "json", title: "新建 JSON 文件", baseName: "新建 JSON 文件", pathExtension: "json", text: "{\n  \n}\n"),
        FileDefinition(id: "blank", title: "新建空白文件", baseName: "新建文件", pathExtension: nil),
        FileDefinition(id: "py", title: "新建 Python 文件", baseName: "新建 Python 文件", pathExtension: "py", text: "#!/usr/bin/env python3\n\n"),
        FileDefinition(id: "html", title: "新建 HTML 文件", baseName: "新建 HTML 文件", pathExtension: "html", textProvider: FinderSync.defaultHTMLDocument),
        FileDefinition(id: "sh", title: "新建 Shell 文件", baseName: "新建 Shell 文件", pathExtension: "sh", text: "#!/usr/bin/env bash\n\n", shouldBeExecutable: true),
        FileDefinition(
            id: "rtf",
            title: "新建 RTF 文件",
            baseName: "新建 RTF 文件",
            pathExtension: "rtf",
            text: "{\\rtf1\\ansi\\ansicpg1252\\uc1\\deff0\n{\\fonttbl{\\f0\\fswiss\\fcharset0 Helvetica;}}\n{\\colortbl;\\red255\\green255\\blue255;}\n\\viewkind4\\uc1\\pard\\f0\\fs24 \n}\n"
        )
    ]

    private static func defaultHTMLDocument() -> String {
        let lang = htmlLanguageTag(for: QuickDocLocalization.resolvedCode())
        return """
        <!DOCTYPE html>
        <html lang="\(lang)">
        <head>
          <meta charset="UTF-8">
          <meta name="viewport" content="width=device-width, initial-scale=1.0">
          <title></title>
        </head>
        <body>

        </body>
        </html>

        """
    }

    private static func htmlLanguageTag(for localizationCode: String) -> String {
        switch localizationCode {
        case "zh-Hans":
            return "zh-CN"
        case "zh-Hant":
            return "zh-TW"
        case "ja":
            return "ja"
        default:
            return "en"
        }
    }

    private let defaultEnabledFileTypeIDs: Set<String> = ["txt", "md", "docx", "xlsx", "csv", "pptx", "json", "blank"]

    override init() {
        super.init()
        startMonitoringSignals()
        refreshMonitoredDirectories(reason: "initial load")
        logger.info("QuickDoc Finder Sync extension loaded")
        diagnosticLog("QuickDoc Finder Sync extension loaded")
    }

    deinit {
        stopMonitoringSignals()
    }

    override var toolbarItemName: String {
        "QuickDoc"
    }

    override var toolbarItemToolTip: String {
        L("新建文件")
    }

    override var toolbarItemImage: NSImage {
        toolbarIcon
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        refreshMonitoredDirectoriesIfSettingsFileChanged()
        diagnosticLog("Finder requested menu kind \(menuKind.rawValue)")
        switch menuKind {
        case .contextualMenuForContainer, .contextualMenuForItems, .toolbarItemMenu:
            return makeNewFileMenu(menuKind: menuKind)
        default:
            return nil
        }
    }

    override func beginObservingDirectory(at url: URL) {
        diagnosticLog("Begin observing directory: \(url.path)")
        refreshMonitoredDirectories(reason: "begin observing \(url.path)")
    }

    private func refreshMonitoredDirectoriesIfSettingsFileChanged() {
        guard Self.settingsFileSignature() != lastMonitoredSettingsSignature else { return }
        refreshMonitoredDirectories(reason: "settings file changed")
    }

    fileprivate func refreshMonitoredDirectories(reason: String) {
        lastMonitoredSettingsSignature = Self.settingsFileSignature()
        let monitoredURLs = monitoredDirectoryURLs()
        let monitoredURLSet = Set(monitoredURLs)
        let finderSyncController = FIFinderSyncController.default()
        guard finderSyncController.directoryURLs != monitoredURLSet else {
            return
        }

        finderSyncController.directoryURLs = monitoredURLSet
        diagnosticLog("Refreshed monitored directories for \(reason); count=\(monitoredURLs.count); paths=\(monitoredURLs.map(\.path).joined(separator: ", "))")
    }

    private func makeNewFileMenu(menuKind: FIMenuKind) -> NSMenu {
        diagnosticLog("Building Finder menu")
        let menu = NSMenu(title: "QuickDoc")
        menuDefinitionsByTag.removeAll()
        actionSelectionsByTag.removeAll()
        cachedSelectedItemURLs = nil
        openWithActionsByTag.removeAll()
        let origin = FinderMenuOrigin(menuKind)
        let rememberedDirectory = resolveMenuTargetDirectory(for: origin)
        let rememberedSelectionPaths = origin == .items
            ? finderSyncSelectedItemURLs().map(\.standardizedFileURL.path)
            : []
        menuActionContext = StoredMenuActionContext(
            origin: origin,
            rememberedDirectoryPath: rememberedDirectory?.standardizedFileURL.path,
            rememberedSelectionPaths: rememberedSelectionPaths
        )

        let actionItems = buildActionItems(menuKind: menuKind)
        actionItems.forEach { menu.addItem($0) }

        diagnosticLog("Finder menu contains \(actionItems.count) top-level item(s)")
        return menu
    }

    private func buildActionItems(menuKind: FIMenuKind) -> [NSMenuItem] {
        var items: [NSMenuItem] = []
        let sharedSettings = readSharedSettings()
        let showsIcons = settingValue(sharedSettings.contextMenuIconsEnabled, key: Self.contextMenuIconsEnabledKey, fallback: true)
        let simplifiedNames = settingValue(sharedSettings.simplifiedMenuNames, key: Self.simplifiedMenuNamesKey, fallback: false)

        let parent = NSMenuItem(title: L("新建文件"), action: nil, keyEquivalent: "")
        parent.image = showsIcons ? menuIcon : nil
        let submenu = NSMenu(title: L("新建文件"))
        var nextTag = 0

        enabledDefinitions(sharedSettings: sharedSettings).forEach { definition in
            let templates = contextMenuCustomTemplates(for: definition, sharedSettings: sharedSettings)
            let title = localizedMenuTitle(definition, simplifiedNames: simplifiedNames)
            if templates.isEmpty {
                addCreateItem(
                    title: title,
                    definition: definition,
                    iconDefinition: definition,
                    showsIcons: showsIcons,
                    to: submenu,
                    nextTag: &nextTag
                )
                return
            }

            let typeItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            configureIcon(for: typeItem, definition: definition, showsIcons: showsIcons)

            let templateMenu = NSMenu(title: title)
            addCreateItem(
                title: L("空白默认文档"),
                definition: definition,
                iconDefinition: definition,
                showsIcons: showsIcons,
                to: templateMenu,
                nextTag: &nextTag
            )
            templates.forEach { template in
                guard FileManager.default.fileExists(atPath: templateFileURL(for: template).path) else {
                    let missingItem = NSMenuItem(title: LF("%@（文件缺失）", template.displayName), action: nil, keyEquivalent: "")
                    missingItem.isEnabled = false
                    configureIcon(for: missingItem, definition: definition, showsIcons: showsIcons)
                    templateMenu.addItem(missingItem)
                    diagnosticLog("Custom template file missing: \(template.displayName) -> \(templateFileURL(for: template).path)")
                    return
                }

                let templateDefinition = FileDefinition(
                    id: "template.\(template.id)",
                    title: template.displayName,
                    baseName: template.displayName,
                    pathExtension: definition.pathExtension,
                    templateFileURL: templateFileURL(for: template)
                )
                addCreateItem(
                    title: template.displayName,
                    definition: templateDefinition,
                    iconDefinition: definition,
                    showsIcons: showsIcons,
                    to: templateMenu,
                    nextTag: &nextTag
                )
            }

            typeItem.submenu = templateMenu
            submenu.addItem(typeItem)
        }

        if submenu.items.isEmpty {
            let disabledItem = NSMenuItem(title: L("未启用新建文件类型"), action: nil, keyEquivalent: "")
            disabledItem.isEnabled = false
            submenu.addItem(disabledItem)
        }

        parent.submenu = submenu
        items.append(parent)

        if settingValue(sharedSettings.terminalDirectEnabled, key: Self.terminalDirectEnabledKey, fallback: true) {
            let terminalItem = NSMenuItem(title: L("在终端中打开"), action: #selector(openInTerminal(_:)), keyEquivalent: "")
            terminalItem.target = self
            terminalItem.image = showsIcons ? terminalIcon : nil
            items.append(terminalItem)
        }

        if FinderMenuTargetPolicy.openWithAppsEnabled(sharedValue: sharedSettings.openWithAppsEnabled) {
            items.append(makeOpenWithMenuItem(menuKind: menuKind, sharedSettings: sharedSettings, showsIcons: showsIcons))
        }

        if settingValue(sharedSettings.pathCopyEnabled, key: Self.pathCopyEnabledKey, fallback: true) {
            let pathItem = NSMenuItem(title: L("复制当前路径"), action: #selector(copyCurrentPath(_:)), keyEquivalent: "")
            pathItem.target = self
            pathItem.image = showsIcons ? pathCopyIcon : nil
            items.append(pathItem)
        }

        let quickActionItems = makeQuickActionMenuItems(menuKind: menuKind, sharedSettings: sharedSettings, showsIcons: showsIcons)
        if !quickActionItems.isEmpty {
            if settingValue(sharedSettings.quickActionsExpanded, key: Self.quickActionsExpandedKey, fallback: false) {
                items.append(contentsOf: quickActionItems)
            } else {
                items.append(makeQuickActionsMenuItem(items: quickActionItems, showsIcons: showsIcons))
            }
        }

        return items
    }

    private func makeOpenWithMenuItem(menuKind: FIMenuKind, sharedSettings: SharedSettings, showsIcons: Bool) -> NSMenuItem {
        let apps = sharedSettings.openWithApps ?? []
        let activeIconFiles = Set(apps.compactMap(\.iconFileName))
        openWithAppIconsByFileName = openWithAppIconsByFileName.filter { activeIconFiles.contains($0.key) }

        guard !apps.isEmpty else {
            let emptyItem = NSMenuItem(title: L("使用其他应用打开"), action: #selector(handleEmptyOpenWithApps(_:)), keyEquivalent: "")
            emptyItem.target = self
            emptyItem.image = showsIcons ? openWithIcon : nil
            return emptyItem
        }

        let parent = NSMenuItem(title: L("使用其他应用打开"), action: nil, keyEquivalent: "")
        parent.image = showsIcons ? openWithIcon : nil

        let submenu = NSMenu(title: L("使用其他应用打开"))
        let selection = actionSelection(for: menuKind)
        for app in apps {
            let appItem = NSMenuItem(title: app.displayName, action: #selector(openWithConfiguredApplication(_:)), keyEquivalent: "")
            appItem.target = self
            appItem.image = showsIcons ? openWithAppIcon(for: app) : nil
            let tag = nextActionSelectionTag
            nextActionSelectionTag += 1
            appItem.tag = tag
            openWithActionsByTag[tag] = OpenWithMenuAction(application: app, selection: selection)
            submenu.addItem(appItem)
        }

        parent.submenu = submenu
        return parent
    }

    private func openWithAppIcon(for app: OpenWithApplicationDefinition) -> NSImage {
        let iconSize = NSSize(width: 18, height: 18)
        if let iconFileName = app.iconFileName {
            if let cached = openWithAppIconsByFileName[iconFileName] {
                return cached
            }
            let iconURL = Self.openWithAppIconsDirectory.appendingPathComponent(iconFileName)
            if let image = NSImage(contentsOf: iconURL) {
                image.size = iconSize
                image.isTemplate = false
                openWithAppIconsByFileName[iconFileName] = image
                return image
            }
        }

        if let appURL = resolvedOpenWithApplicationURL(for: app) {
            let icon = NSWorkspace.shared.icon(forFile: appURL.path)
            icon.size = iconSize
            icon.isTemplate = false
            return icon
        }

        let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)
        let fallback = NSImage(systemSymbolName: "app", accessibilityDescription: app.displayName)?
            .withSymbolConfiguration(config)
            ?? NSImage()
        fallback.isTemplate = true
        return fallback
    }

    private func makeQuickActionsMenuItem(items: [NSMenuItem], showsIcons: Bool) -> NSMenuItem {
        let parent = NSMenuItem(title: L("快捷操作"), action: nil, keyEquivalent: "")
        parent.image = showsIcons ? quickActionsIcon : nil

        let submenu = NSMenu(title: L("快捷操作"))
        items.forEach { submenu.addItem($0) }

        parent.submenu = submenu
        return parent
    }

    private func makeQuickActionMenuItems(menuKind: FIMenuKind, sharedSettings: SharedSettings, showsIcons: Bool) -> [NSMenuItem] {
        let quickActionsEnabled = settingValue(sharedSettings.quickActionsEnabled, key: Self.quickActionsEnabledKey, fallback: true)
        let permanentDeleteEnabled = settingValue(sharedSettings.permanentDeleteEnabled, key: Self.permanentDeleteEnabledKey, fallback: false)
        guard quickActionsEnabled || permanentDeleteEnabled else { return [] }

        let actionSelection = actionSelection(for: menuKind)
        let selectionActionsEnabled = FinderMenuTargetPolicy.selectionActionsEnabled(
            origin: FinderMenuOrigin(menuKind),
            finderSyncSelectionCount: actionSelection.urls.count
        )
        var items: [NSMenuItem] = []

        if quickActionsEnabled {
            if settingValue(sharedSettings.copyActionEnabled, key: Self.copyActionEnabledKey, fallback: true) {
                let copyItem = NSMenuItem(title: L("拷贝"), action: #selector(copySelectedItems(_:)), keyEquivalent: "")
                copyItem.target = self
                copyItem.image = showsIcons ? copyActionIcon : nil
                bind(actionSelection, to: copyItem)
                copyItem.isEnabled = selectionActionsEnabled
                items.append(copyItem)
            }

            if settingValue(sharedSettings.pasteActionEnabled, key: Self.pasteActionEnabledKey, fallback: true) {
                let pasteItem = NSMenuItem(title: L("粘贴"), action: #selector(pasteItems(_:)), keyEquivalent: "")
                pasteItem.target = self
                pasteItem.image = showsIcons ? pasteActionIcon : nil
                pasteItem.isEnabled = !pasteboardFileURLs().isEmpty
                items.append(pasteItem)
            }

            if settingValue(sharedSettings.cutActionEnabled, key: Self.cutActionEnabledKey, fallback: true) {
                let cutItem = NSMenuItem(title: L("剪切"), action: #selector(cutSelectedItems(_:)), keyEquivalent: "")
                cutItem.target = self
                cutItem.image = showsIcons ? cutActionIcon : nil
                bind(actionSelection, to: cutItem)
                cutItem.isEnabled = selectionActionsEnabled
                items.append(cutItem)
            }
        }

        if permanentDeleteEnabled {
            let deleteItem = NSMenuItem(title: L("彻底删除"), action: #selector(permanentlyDeleteSelectedItems(_:)), keyEquivalent: "")
            deleteItem.target = self
            deleteItem.image = showsIcons ? permanentDeleteIcon : nil
            bind(actionSelection, to: deleteItem)
            deleteItem.isEnabled = selectionActionsEnabled
            items.append(deleteItem)
        }

        return items
    }

    private func bind(_ selection: FinderActionSelection, to item: NSMenuItem) {
        let tag = nextActionSelectionTag
        nextActionSelectionTag += 1
        item.tag = tag
        actionSelectionsByTag[tag] = selection
    }

    private func addCreateItem(
        title: String,
        definition: FileDefinition,
        iconDefinition: FileDefinition,
        showsIcons: Bool,
        to menu: NSMenu,
        nextTag: inout Int
    ) {
        let item = NSMenuItem(title: title, action: #selector(createConfiguredFile(_:)), keyEquivalent: "")
        item.target = self
        item.tag = nextTag
        configureIcon(for: item, definition: iconDefinition, showsIcons: showsIcons)
        menuDefinitionsByTag[nextTag] = definition
        nextTag += 1
        menu.addItem(item)
    }

    private func configureIcon(for item: NSMenuItem, definition: FileDefinition, showsIcons: Bool) {
        guard showsIcons else {
            item.image = nil
            return
        }

        guard let icon = menuItemIcon(for: definition) else {
            item.image = NSImage(systemSymbolName: "doc", accessibilityDescription: localizedBuiltInTitle(definition))
            return
        }

        item.image = icon
    }

    private func menuItemIcon(for definition: FileDefinition) -> NSImage? {
        if let cachedIcon = menuItemIconsByID[definition.id] {
            return cachedIcon
        }

        let resourceName: String?
        if let builtInResourceName = Self.builtInIconResourceNames[definition.id] {
            resourceName = builtInResourceName
        } else if definition.id.hasPrefix(Self.customMenuIDPrefix) {
            resourceName = "空白"
        } else {
            resourceName = nil
        }

        if let resourceName,
           let image = Self.iconImage(named: resourceName, size: NSSize(width: 18, height: 18)) {
            menuItemIconsByID[definition.id] = image
            return image
        }

        diagnosticLog("Using default icon for \(definition.id)")
        return nil
    }

    private static func iconImage(named resourceName: String, size: NSSize) -> NSImage? {
        guard let url = resourceBundle.url(forResource: resourceName, withExtension: "png"),
              let image = NSImage(contentsOf: url) else {
            return nil
        }
        image.size = size
        image.isTemplate = false
        return image
    }

    private static func fixedSizeIcon(named resourceName: String, size: NSSize, isTemplate: Bool) -> NSImage? {
        guard let url = resourceBundle.url(forResource: resourceName, withExtension: "png"),
              let sourceImage = NSImage(contentsOf: url) else {
            return nil
        }

        let image = NSImage(size: size)
        image.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        sourceImage.draw(
            in: NSRect(origin: .zero, size: size),
            from: .zero,
            operation: .sourceOver,
            fraction: 1
        )
        image.unlockFocus()
        image.isTemplate = isTemplate
        return image
    }

    private func enabledDefinitions(sharedSettings: SharedSettings) -> [FileDefinition] {
        let enabledIDs = Set(sharedSettings.enabledFileTypes ?? UserDefaults.standard.stringArray(forKey: Self.enabledFileTypesKey) ?? Array(defaultEnabledFileTypeIDs))
        let builtIns = builtInDefinitions.filter { enabledIDs.contains($0.id) }
        let customDefinitions = (sharedSettings.customExtensions ?? UserDefaults.standard.stringArray(forKey: Self.customExtensionsKey) ?? []).map { fileExtension in
            FileDefinition(
                id: "custom.\(fileExtension)",
                title: LF("新建 %@ 文件", fileExtension.uppercased()),
                baseName: LF("新建 %@ 文件", fileExtension.uppercased()),
                pathExtension: fileExtension
            )
        }

        return orderedDefinitions(builtIns + customDefinitions, menuOrder: sharedSettings.menuOrder)
    }

    private func contextMenuCustomTemplates(for definition: FileDefinition, sharedSettings: SharedSettings) -> [CustomTemplateDefinition] {
        let templates = sharedSettings.customTemplates ?? Self.decodeCustomTemplates(UserDefaults.standard.array(forKey: Self.customTemplatesKey))
        let matchingTemplates = templates.filter { template in
            template.fileTypeID == definition.id && template.isVisibleInContextMenu
        }
        if !matchingTemplates.isEmpty {
            diagnosticLog("Found \(matchingTemplates.count) custom template(s) for \(definition.id)")
        }
        return matchingTemplates
    }

    private func orderedDefinitions(_ definitions: [FileDefinition], menuOrder: [String]?) -> [FileDefinition] {
        guard let menuOrder else { return definitions }

        let definitionsByID = Dictionary(uniqueKeysWithValues: definitions.map { ($0.id, $0) })
        let orderedDefinitions = menuOrder.compactMap { definitionsByID[$0] }
        let orderedIDs = Set(orderedDefinitions.map(\.id))
        let remainingDefinitions = definitions.filter { !orderedIDs.contains($0.id) }

        return orderedDefinitions + remainingDefinitions
    }

    private static func settingsFileSignature() -> SettingsFileSignature? {
        for url in sharedSettingsURLs {
            var info = stat()
            let succeeded = url.path.withCString { stat($0, &info) == 0 }
            guard succeeded else { continue }
            return SettingsFileSignature(
                path: url.path,
                device: UInt64(info.st_dev),
                inode: UInt64(info.st_ino),
                modificationSeconds: Int64(info.st_mtimespec.tv_sec),
                modificationNanoseconds: Int64(info.st_mtimespec.tv_nsec),
                size: Int64(info.st_size)
            )
        }
        return nil
    }

    private func readSharedSettings() -> SharedSettings {
        let signature = Self.settingsFileSignature()
        if let cachedSharedSettings, signature == cachedSettingsFileSignature {
            return cachedSharedSettings
        }
        let settings = loadSharedSettingsFromDisk()
        cachedSharedSettings = settings
        cachedSettingsFileSignature = signature
        return settings
    }

    private func loadSharedSettingsFromDisk() -> SharedSettings {
        for url in Self.sharedSettingsURLs {
            guard let data = try? Data(contentsOf: url),
                  let payload = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
                continue
            }

            return (
                payload[Self.enabledFileTypesKey] as? [String],
                payload[Self.customExtensionsKey] as? [String],
                Self.decodeCustomTemplates(payload[Self.customTemplatesKey]),
                payload[Self.menuOrderKey] as? [String],
                payload[Self.terminalDirectEnabledKey] as? Bool,
                payload[Self.selectedTerminalAppPathKey] as? String,
                payload[Self.pathCopyEnabledKey] as? Bool,
                payload[Self.quickActionsEnabledKey] as? Bool,
                payload[Self.quickActionsExpandedKey] as? Bool,
                payload[Self.copyActionEnabledKey] as? Bool,
                payload[Self.pasteActionEnabledKey] as? Bool,
                payload[Self.cutActionEnabledKey] as? Bool,
                payload[Self.permanentDeleteEnabledKey] as? Bool,
                payload[Self.externalVolumeContextMenuEnabledKey] as? Bool,
                payload[Self.contextMenuIconsEnabledKey] as? Bool,
                payload[Self.simplifiedMenuNamesKey] as? Bool,
                payload[Self.openWithAppsEnabledKey] as? Bool,
                Self.decodeOpenWithApps(payload[Self.openWithAppsKey])
            )
        }

        return (nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil)
    }

    private func settingValue(_ sharedValue: Bool?, key: String, fallback: Bool) -> Bool {
        sharedValue ?? UserDefaults.standard.object(forKey: key) as? Bool ?? fallback
    }

    private static let sharedSettingsURLs: [URL] = {
        let username = NSUserName()
        return [
            URL(fileURLWithPath: "/Users/\(username)")
                .appendingPathComponent("Library/Application Support/QuickDoc/settings.plist"),
            FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/QuickDoc/settings.plist")
        ]
    }()

    private static let sharedSettingsURL: URL = sharedSettingsURLs[0]

    private static let customTemplatesDirectory: URL = sharedSettingsURL
        .deletingLastPathComponent()
        .appendingPathComponent("Templates", isDirectory: true)

    private static let permanentDeleteRequestsDirectory: URL = sharedSettingsURL
        .deletingLastPathComponent()
        .appendingPathComponent("PermanentDeleteRequests", isDirectory: true)

    private static var openWithAppIconsDirectory: URL {
        sharedSettingsURL
            .deletingLastPathComponent()
            .appendingPathComponent("OpenWithAppIcons", isDirectory: true)
    }

    private static var openWithRequestsDirectory: URL {
        sharedSettingsURL
            .deletingLastPathComponent()
            .appendingPathComponent("OpenWithRequests", isDirectory: true)
    }

    private static func decodeOpenWithApps(_ value: Any?) -> [OpenWithApplicationDefinition] {
        guard let rawApps = value as? [[String: Any]] else { return [] }
        return rawApps.compactMap(OpenWithApplicationDefinition.init(plist:))
    }

    private func templateFileURL(for template: CustomTemplateDefinition) -> URL {
        Self.customTemplatesDirectory.appendingPathComponent(template.storedFileName)
    }

    private static func decodeCustomTemplates(_ value: Any?) -> [CustomTemplateDefinition] {
        guard let rawTemplates = value as? [[String: Any]] else { return [] }
        return rawTemplates.compactMap(CustomTemplateDefinition.init(plist:))
    }

    @objc private func createConfiguredFile(_ sender: NSMenuItem) {
        diagnosticLog("Menu action invoked with tag \(sender.tag), title \(sender.title)")

        guard let definition = menuDefinitionsByTag[sender.tag] else {
            logger.error("Create file action invoked without a file definition for tag \(sender.tag)")
            diagnosticLog("Missing file definition for tag \(sender.tag)")
            return
        }
        performOnResolvedTarget { [weak self] context in
            self?.createFile(from: definition, context: context)
        }
    }

    private func createFile(from definition: FileDefinition, context: StoredMenuActionContext) {
        logger.info("Create file action invoked for \(definition.id, privacy: .public)")
        diagnosticLog("Create file requested: \(definition.id)")

        let directory: URL
        switch resolveDirectory(context: context) {
        case .cancel(let reason):
            logger.error("Unable to resolve target directory")
            diagnosticLog("Unable to resolve target directory: \(String(describing: reason))")
            showError(message: FinderMenuTargetPolicy.userMessage(for: reason, action: L("新建文件")))
            return
        case .usePath(let path):
            directory = URL(fileURLWithPath: path, isDirectory: true)
        }

        if let readOnlyMessage = readOnlyVolumeMessage(for: directory) {
            logger.error("Create file blocked because target volume is read-only: \(directory.path, privacy: .public)")
            diagnosticLog("Create file blocked because target volume is read-only: \(directory.path)")
            showError(message: readOnlyMessage)
            return
        }

        do {
            logger.info("Resolved target directory \(directory.path, privacy: .public)")
            diagnosticLog("Resolved target directory: \(directory.path)")
            let fileURL = try uniqueFileURL(in: directory, definition: definition)
            try definition.contents().write(to: fileURL, options: .withoutOverwriting)
            if definition.shouldBeExecutable {
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fileURL.path)
            }
            logger.info("Created file at \(fileURL.path, privacy: .public)")
            diagnosticLog("Created file: \(fileURL.path)")
            if !directory.isDesktopDirectory {
                NSWorkspace.shared.activateFileViewerSelecting([fileURL])
            }
        } catch {
            logger.error("Create file failed: \(error.localizedDescription, privacy: .public)")
            diagnosticLog("Create file failed: \(error.localizedDescription)")
            showError(message: LF("创建文件失败：%@", error.localizedDescription))
        }
    }

    @objc private func openInTerminal(_ sender: NSMenuItem) {
        performOnResolvedTarget { [weak self] context in
            guard let self else { return }
            switch self.resolveTerminalDirectory(context: context) {
            case .cancel(let reason):
                self.showError(message: FinderMenuTargetPolicy.userMessage(for: reason, action: L("打开终端")))
            case .usePath(let path):
                self.openDirectoryInTerminal(URL(fileURLWithPath: path, isDirectory: true))
            }
        }
    }

    @objc private func handleEmptyOpenWithApps(_ sender: NSMenuItem) {
        showNotice(message: L("请先在QuickDoc内添加应用程序"), opensEfficiencySettings: true)
    }

    @objc private func openWithConfiguredApplication(_ sender: NSMenuItem) {
        guard let action = openWithActionsByTag[sender.tag] else {
            return
        }
        performOnResolvedTarget { [weak self] context in
            self?.openTargets(with: action.application, selection: action.selection, context: context)
        }
    }

    private func openTargets(
        with app: OpenWithApplicationDefinition,
        selection: FinderActionSelection,
        context: StoredMenuActionContext
    ) {
        let targetPaths: [String]
        switch resolveOpenWith(selection: selection, context: context) {
        case .cancel(let reason):
            showError(message: FinderMenuTargetPolicy.userMessage(for: reason, action: L("使用其他应用打开")))
            return
        case .openPaths(let paths):
            targetPaths = paths
        }

        let fileManager = FileManager.default
        var targetURLs: [URL] = []
        var needsHostFallback = false
        for path in targetPaths {
            var isDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: path, isDirectory: &isDirectory) {
                targetURLs.append(URL(fileURLWithPath: path, isDirectory: isDirectory.boolValue).standardizedFileURL)
            } else {
                needsHostFallback = true
                targetURLs.append(URL(fileURLWithPath: path).standardizedFileURL)
            }
        }
        guard !targetURLs.isEmpty else {
            showError(message: FinderMenuTargetPolicy.userMessage(for: .unresolved, action: L("使用其他应用打开")))
            return
        }

        if needsHostFallback {
            submitOpenWithRequestToMainApp(
                app: app,
                targetURLs: targetURLs,
                fallbackErrorMessage: FinderMenuTargetPolicy.userMessage(for: .unresolved, action: L("使用其他应用打开"))
            )
            return
        }

        guard let applicationURL = resolvedOpenWithApplicationURL(for: app) else {
            submitOpenWithRequestToMainApp(
                app: app,
                targetURLs: targetURLs,
                fallbackErrorMessage: LF("未找到应用“%@”，请检查该应用是否已被移动或删除。", app.displayName)
            )
            return
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.promptsUserIfNeeded = true
        NSWorkspace.shared.open(targetURLs, withApplicationAt: applicationURL, configuration: configuration) { [weak self] runningApplication, error in
            if let error {
                self?.diagnosticLog("Direct open-with failed for \(app.displayName): \(error.localizedDescription)")
                DispatchQueue.main.async {
                    self?.submitOpenWithRequestToMainApp(
                        app: app,
                        targetURLs: targetURLs,
                        fallbackErrorMessage: LF("使用“%@”打开失败：%@", app.displayName, error.localizedDescription)
                    )
                }
                return
            }

            runningApplication?.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
            self?.diagnosticLog("Opened \(targetURLs.count) target(s) with \(app.displayName)")
        }
    }

    private func resolvedOpenWithApplicationURL(for app: OpenWithApplicationDefinition) -> URL? {
        if FileManager.default.fileExists(atPath: app.applicationPath) {
            return URL(fileURLWithPath: app.applicationPath, isDirectory: true)
        }
        if let bundleIdentifier = app.bundleIdentifier,
           let resolved = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier),
           FileManager.default.fileExists(atPath: resolved.path) {
            return resolved
        }
        return nil
    }

    private func submitOpenWithRequestToMainApp(
        app: OpenWithApplicationDefinition,
        targetURLs: [URL],
        fallbackErrorMessage: String
    ) {
        do {
            let requestID = UUID()
            let requestDirectory = Self.openWithRequestsDirectory
            try FileManager.default.createDirectory(
                at: requestDirectory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )

            let payload: [String: Any] = [
                "appID": app.id,
                "paths": targetURLs.map(\.path),
                "createdAt": Date()
            ]
            let requestData = try PropertyListSerialization.data(
                fromPropertyList: payload,
                format: .binary,
                options: 0
            )
            let requestURL = requestDirectory.appendingPathComponent("\(requestID.uuidString).plist")
            try requestData.write(to: requestURL, options: .atomic)

            var components = URLComponents()
            components.scheme = "quickdoc"
            components.host = Self.openWithHost
            components.queryItems = [
                URLQueryItem(name: Self.openWithRequestQueryKey, value: requestID.uuidString)
            ]
            guard let actionURL = components.url, NSWorkspace.shared.open(actionURL) else {
                try? FileManager.default.removeItem(at: requestURL)
                throw CocoaError(.fileNoSuchFile)
            }
            diagnosticLog("Forwarded open-with request for \(app.displayName) to host app")
        } catch {
            logger.error("Unable to forward open-with request: \(error.localizedDescription, privacy: .public)")
            showError(message: fallbackErrorMessage)
        }
    }

    private func resolveOpenWith(selection: FinderActionSelection, context: StoredMenuActionContext) -> FinderOpenWithPlan {
        if context.origin == .toolbar {
            let snapshot = queryToolbarFrontWindow()
            let currentDirectory: String?
            if case .directory(let path) = snapshot.directory {
                currentDirectory = path
            } else {
                currentDirectory = nil
            }
            let selectionPlan = FinderMenuTargetPolicy.selectionForAction(
                origin: .toolbar,
                rememberedPaths: [],
                liveSelection: snapshot.selection,
                directory: snapshot.directory,
                currentDirectoryPath: currentDirectory
            )
            let directoryPlan = FinderMenuTargetPolicy.directoryForAction(
                origin: .toolbar,
                rememberedPath: nil,
                frontWindow: snapshot.directory
            )
            return FinderMenuTargetPolicy.openWithPlan(origin: .toolbar, selection: selectionPlan, directory: directoryPlan)
        }

        let selectionPlan = FinderMenuTargetPolicy.selectionForAction(
            origin: context.origin,
            rememberedPaths: selection.urls.map(\.standardizedFileURL.path),
            liveSelection: .paths([]),
            directory: .failed,
            currentDirectoryPath: nil
        )
        let directoryPlan = FinderMenuTargetPolicy.directoryForAction(
            origin: context.origin,
            rememberedPath: context.rememberedDirectoryPath,
            frontWindow: .failed
        )
        return FinderMenuTargetPolicy.openWithPlan(origin: context.origin, selection: selectionPlan, directory: directoryPlan)
    }

    @objc private func copyCurrentPath(_ sender: NSMenuItem) {
        performOnResolvedTarget { [weak self] context in
            self?.copyResolvedPath(context: context)
        }
    }

    @objc private func copySelectedItems(_ sender: NSMenuItem) {
        guard let selection = capturedSelection(for: sender, verb: L("拷贝")) else { return }
        performOnResolvedTarget { [weak self] context in
            self?.writeSelectedItemsToPasteboard(selection: selection, context: context, isCut: false)
        }
    }

    @objc private func cutSelectedItems(_ sender: NSMenuItem) {
        guard let selection = capturedSelection(for: sender, verb: L("剪切")) else { return }
        performOnResolvedTarget { [weak self] context in
            self?.writeSelectedItemsToPasteboard(selection: selection, context: context, isCut: true)
        }
    }

    @objc private func permanentlyDeleteSelectedItems(_ sender: NSMenuItem) {
        guard let selection = capturedSelection(for: sender, verb: L("彻底删除")) else { return }
        performOnResolvedTarget { [weak self] context in
            self?.permanentlyDelete(selection: selection, context: context)
        }
    }

    private func permanentlyDelete(selection: FinderActionSelection, context: StoredMenuActionContext) {
        let selectedURLs: [URL]
        switch resolvedSelectionURLs(selection: selection, context: context, removeCurrentDirectory: true) {
        case .cancel(let reason):
            showError(message: FinderMenuTargetPolicy.userMessage(for: reason, action: L("彻底删除")))
            return
        case .usePaths(let paths):
            guard selection.context != nil, !paths.isEmpty else {
                showError(message: L("请先选择要彻底删除的文件或文件夹。"))
                return
            }
            selectedURLs = paths.map { URL(fileURLWithPath: $0) }
        }
        guard let selectionContext = selection.context else { return }

        do {
            let requestID = UUID()
            let requestDirectory = Self.permanentDeleteRequestsDirectory
            try FileManager.default.createDirectory(
                at: requestDirectory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )

            let payload: [String: Any] = [
                "paths": selectedURLs.map(\.path),
                "selectionContext": selectionContext,
                "createdAt": Date()
            ]
            let requestData = try PropertyListSerialization.data(
                fromPropertyList: payload,
                format: .binary,
                options: 0
            )
            let requestURL = requestDirectory.appendingPathComponent("\(requestID.uuidString).plist")
            try requestData.write(to: requestURL, options: .atomic)

            var components = URLComponents()
            components.scheme = "quickdoc"
            components.host = Self.permanentDeleteHost
            components.queryItems = [
                URLQueryItem(name: Self.permanentDeleteRequestQueryKey, value: requestID.uuidString)
            ]
            guard let actionURL = components.url, NSWorkspace.shared.open(actionURL) else {
                try? FileManager.default.removeItem(at: requestURL)
                throw CocoaError(.fileNoSuchFile)
            }
            diagnosticLog("Submitted permanent deletion request for \(selectedURLs.count) selected item(s)")
        } catch {
            logger.error("Unable to submit permanent deletion request: \(error.localizedDescription, privacy: .public)")
            showError(message: LF("无法启动彻底删除操作：%@", error.localizedDescription))
        }
    }

    private func writeSelectedItemsToPasteboard(
        selection: FinderActionSelection,
        context: StoredMenuActionContext,
        isCut: Bool
    ) {
        let verb = isCut ? L("剪切") : L("拷贝")
        let selectedURLs: [URL]
        switch resolvedSelectionURLs(selection: selection, context: context, removeCurrentDirectory: true) {
        case .cancel(let reason):
            showError(message: FinderMenuTargetPolicy.userMessage(for: reason, action: verb))
            return
        case .usePaths(let paths):
            guard selection.context != nil, !paths.isEmpty else {
                showError(message: LF("请先选择要%@的文件或文件夹。", verb))
                return
            }
            selectedURLs = paths.map { URL(fileURLWithPath: $0) }
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects(selectedURLs as [NSURL])
        pasteboard.setData(Data([1]), forType: Self.finderNodeReferencePasteboardType)
        if isCut {
            pasteboard.setString("cut", forType: Self.quickDocCutPasteboardType)
        }
        diagnosticLog("\(isCut ? "Cut" : "Copied") \(selectedURLs.count) item(s)")
    }

    @objc private func pasteItems(_ sender: NSMenuItem) {
        let sourceURLs = pasteboardFileURLs()
        guard !sourceURLs.isEmpty else {
            showError(message: L("剪贴板中没有可粘贴的文件或文件夹。"))
            return
        }
        let capturedURLs = sourceURLs
        performOnResolvedTarget { [weak self] context in
            self?.pasteCapturedItems(capturedURLs, context: context)
        }
    }

    private func pasteCapturedItems(_ sourceURLs: [URL], context: StoredMenuActionContext) {
        let directory: URL
        switch resolveDirectory(context: context) {
        case .cancel(let reason):
            showError(message: FinderMenuTargetPolicy.userMessage(for: reason, action: L("粘贴")))
            return
        case .usePath(let path):
            directory = URL(fileURLWithPath: path, isDirectory: true)
        }

        let shouldMove = NSPasteboard.general.string(forType: Self.quickDocCutPasteboardType) != nil
        var pastedURLs: [URL] = []
        var failures: [String] = []

        for sourceURL in sourceURLs {
            do {
                if shouldMove,
                   sourceURL.deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL {
                    pastedURLs.append(sourceURL)
                    continue
                }

                let destinationURL = uniqueDestinationURL(in: directory, sourceURL: sourceURL)
                if shouldMove {
                    try FileManager.default.moveItem(at: sourceURL, to: destinationURL)
                } else {
                    try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
                }
                pastedURLs.append(destinationURL)
            } catch {
                failures.append("\(sourceURL.lastPathComponent)：\(error.localizedDescription)")
            }
        }

        if shouldMove && failures.isEmpty {
            NSPasteboard.general.clearContents()
        }
        if !pastedURLs.isEmpty && !directory.isDesktopDirectory {
            NSWorkspace.shared.activateFileViewerSelecting(pastedURLs)
        }
        if !failures.isEmpty {
            showError(message: LF("部分项目粘贴失败：\n%@", failures.joined(separator: "\n")))
        }
        diagnosticLog("\(shouldMove ? "Moved" : "Pasted") \(pastedURLs.count) item(s) into \(directory.path)")
    }

    private func pasteboardFileURLs() -> [URL] {
        let pasteboard = NSPasteboard.general
        let changeCount = pasteboard.changeCount
        if changeCount == cachedPasteboardChangeCount {
            return cachedPasteboardURLs
        }

        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true
        ]
        let urls = (pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL]) ?? []
        cachedPasteboardChangeCount = changeCount
        cachedPasteboardURLs = urls
        return urls
    }

    private func performOnResolvedTarget(_ work: @escaping (StoredMenuActionContext) -> Void) {
        let context = menuActionContext
        guard context.origin == .toolbar else {
            work(context)
            return
        }

        // Finder's main thread is blocked in this action's synchronous reply.
        // An AppleEvent sent before the reply returns cannot be answered.
        DispatchQueue.main.async {
            work(context)
        }
    }

    private func capturedSelection(for sender: NSMenuItem, verb: String) -> FinderActionSelection? {
        guard let selection = actionSelectionsByTag[sender.tag] else {
            showError(message: LF("请先选择要%@的文件或文件夹。", verb))
            return nil
        }
        return selection
    }

    private func copyResolvedPath(context: StoredMenuActionContext) {
        switch resolvePathCopy(context: context) {
        case .cancel(let reason):
            showError(message: FinderMenuTargetPolicy.userMessage(for: reason, action: L("复制路径")))
        case .copyPath(let path):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(path, forType: .string)
            diagnosticLog("Copied path: \(path)")
        }
    }

    private func resolveDirectory(context: StoredMenuActionContext) -> FinderDirectoryActionPlan {
        let snapshot = context.origin == .toolbar ? queryToolbarFrontWindow() : nil
        let plan = FinderMenuTargetPolicy.directoryForAction(
            origin: context.origin,
            rememberedPath: context.rememberedDirectoryPath,
            frontWindow: snapshot?.directory ?? .failed
        )
        switch plan {
        case .usePath(let path):
            diagnosticLog("Resolved action directory: \(path)")
        case .cancel(let reason):
            diagnosticLog("Cancelled directory lookup: \(String(describing: reason))")
        }
        return plan
    }

    private func resolveTerminalDirectory(context: StoredMenuActionContext) -> FinderDirectoryActionPlan {
        let plan: FinderDirectoryActionPlan
        if context.origin == .toolbar {
            let snapshot = queryToolbarFrontWindow()
            let currentDirectory: String?
            if case .directory(let path) = snapshot.directory {
                currentDirectory = path
            } else {
                currentDirectory = nil
            }
            let selection = FinderMenuTargetPolicy.selectionForAction(
                origin: .toolbar,
                rememberedPaths: [],
                liveSelection: snapshot.selection,
                directory: snapshot.directory,
                currentDirectoryPath: currentDirectory
            )
            let directory = FinderMenuTargetPolicy.directoryForAction(
                origin: .toolbar,
                rememberedPath: nil,
                frontWindow: snapshot.directory
            )
            plan = FinderMenuTargetPolicy.terminalDirectoryPlan(
                origin: .toolbar,
                selection: selection,
                directory: directory,
                resolveItemDirectory: terminalDirectoryPath(forItemAtPath:)
            )
        } else {
            let selection = FinderMenuTargetPolicy.selectionForAction(
                origin: context.origin,
                rememberedPaths: context.rememberedSelectionPaths,
                liveSelection: .paths([]),
                directory: .failed,
                currentDirectoryPath: nil
            )
            let directory = FinderMenuTargetPolicy.directoryForAction(
                origin: context.origin,
                rememberedPath: context.rememberedDirectoryPath,
                frontWindow: .failed
            )
            plan = FinderMenuTargetPolicy.terminalDirectoryPlan(
                origin: context.origin,
                selection: selection,
                directory: directory,
                resolveItemDirectory: terminalDirectoryPath(forItemAtPath:)
            )
        }

        switch plan {
        case .usePath(let path):
            diagnosticLog("Resolved terminal directory: \(path)")
        case .cancel(let reason):
            diagnosticLog("Cancelled terminal directory lookup: \(String(describing: reason))")
        }
        return plan
    }

    private func terminalDirectoryPath(forItemAtPath path: String) -> String? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
            return nil
        }

        let itemURL = URL(fileURLWithPath: path).standardizedFileURL
        let isPackage = isDirectory.boolValue
            && (try? itemURL.resolvingSymlinksInPath().resourceValues(forKeys: [.isPackageKey]).isPackage) == true
        return FinderMenuTargetPolicy.terminalDirectoryPath(
            forItemAtPath: itemURL.path,
            isDirectory: isDirectory.boolValue,
            isPackage: isPackage
        )
    }

    private func resolvedSelectionURLs(
        selection: FinderActionSelection,
        context: StoredMenuActionContext,
        removeCurrentDirectory: Bool
    ) -> FinderSelectionActionPlan {
        let snapshot = context.origin == .toolbar ? queryToolbarFrontWindow() : nil
        let currentDirectory: String?
        if removeCurrentDirectory, let snapshot, case .directory(let path) = snapshot.directory {
            currentDirectory = path
        } else {
            currentDirectory = nil
        }
        return FinderMenuTargetPolicy.selectionForAction(
            origin: context.origin,
            rememberedPaths: selection.urls.map(\.standardizedFileURL.path),
            liveSelection: snapshot?.selection ?? .failed,
            directory: snapshot?.directory ?? .failed,
            currentDirectoryPath: currentDirectory
        )
    }

    private func resolvePathCopy(context: StoredMenuActionContext) -> FinderPathCopyPlan {
        if context.origin == .toolbar {
            let snapshot = queryToolbarFrontWindow()
            let currentDirectory: String?
            if case .directory(let path) = snapshot.directory {
                currentDirectory = path
            } else {
                currentDirectory = nil
            }
            let selection = FinderMenuTargetPolicy.selectionForAction(
                origin: .toolbar,
                rememberedPaths: [],
                liveSelection: snapshot.selection,
                directory: snapshot.directory,
                currentDirectoryPath: currentDirectory
            )
            let directory = FinderMenuTargetPolicy.directoryForAction(
                origin: .toolbar,
                rememberedPath: nil,
                frontWindow: snapshot.directory
            )
            return FinderMenuTargetPolicy.pathCopyPlan(selection: selection, directory: directory)
        }

        let selection = FinderMenuTargetPolicy.selectionForAction(
            origin: context.origin,
            rememberedPaths: context.rememberedSelectionPaths,
            liveSelection: .paths([]),
            directory: .failed,
            currentDirectoryPath: nil
        )
        let directory = FinderMenuTargetPolicy.directoryForAction(
            origin: context.origin,
            rememberedPath: context.rememberedDirectoryPath,
            frontWindow: .failed
        )
        return FinderMenuTargetPolicy.pathCopyPlan(selection: selection, directory: directory)
    }

    private func resolveMenuTargetDirectory(for origin: FinderMenuOrigin) -> URL? {
        switch FinderMenuTargetPolicy.menuBuildPlan(for: origin) {
        case .deferDirectoryUntilAction:
            // menu(for:) cannot send an AppleEvent back to Finder. targetedURL()
            // is also the wrong write target here: outside a monitored volume it
            // is nil, and when Finder still reports a monitored root it is the
            // home folder rather than the external disk on screen.
            diagnosticLog("Deferring toolbar target until after menu(for:) returns")
            return nil
        case .rememberFinderSyncTarget:
            if let targetedURL = FIFinderSyncController.default().targetedURL() {
                let directory = directoryURL(for: targetedURL).standardizedFileURL
                diagnosticLog("Resolved menu target from Finder Sync: \(directory.path)")
                return directory
            }
            if let selectedURL = finderSyncSelectedItemURLs().first {
                return directoryURL(for: selectedURL).standardizedFileURL
            }
            return nil
        }
    }

    private func finderSyncSelectedItemURLs() -> [URL] {
        // This value is only meaningful during menu(for:) or its action.
        // A nil result must not fall back to AppleScript: menu construction
        // calls this method while Finder is waiting for the menu.
        if let cachedSelectedItemURLs {
            return cachedSelectedItemURLs
        }
        guard let selectedURLs = FIFinderSyncController.default().selectedItemURLs() else {
            cachedSelectedItemURLs = []
            return []
        }
        cachedSelectedItemURLs = selectedURLs
        return selectedURLs
    }

    private func actionSelection(for menuKind: FIMenuKind) -> FinderActionSelection {
        switch FinderMenuOrigin(menuKind) {
        case .items:
            return FinderActionSelection(urls: finderSyncSelectedItemURLs(), context: "items")
        case .toolbar:
            return FinderActionSelection(urls: [], context: "toolbar")
        case .container, .other:
            // Finder may report the current folder as its selection when the
            // contextual menu comes from an empty area. Never treat that
            // container as an explicit file selection.
            return FinderActionSelection(urls: [], context: nil)
        }
    }

    private func queryToolbarFrontWindow() -> ToolbarFrontWindowSnapshot {
        let source = FinderMenuTargetPolicy.frontWindowScript(bundleIdentifier: Self.finderBundleIdentifier)
        guard let script = NSAppleScript(source: source) else {
            diagnosticLog("Unable to create Finder front-window AppleScript")
            return failedToolbarSnapshot(number: nil)
        }

        var errorInfo: NSDictionary?
        let descriptor = script.executeAndReturnError(&errorInfo)
        if let errorInfo {
            let number = appleEventErrorNumber(errorInfo)
            logger.error("Finder front-window AppleEvent failed: \(number ?? -1, privacy: .public)")
            diagnosticLog("Finder front-window AppleScript failed: \(errorInfo)")
            return failedToolbarSnapshot(number: number)
        }

        guard let snapshot = toolbarSnapshot(from: descriptor) else {
            diagnosticLog("Finder front-window AppleScript returned an unexpected reply")
            return failedToolbarSnapshot(number: nil)
        }
        return snapshot
    }

    private func appleEventErrorNumber(_ errorInfo: NSDictionary) -> Int? {
        let value = errorInfo[NSAppleScript.errorNumber]
        if let number = value as? Int {
            return number
        }
        if let number = value as? NSNumber {
            return number.intValue
        }
        return nil
    }

    private func failedToolbarSnapshot(number: Int?) -> ToolbarFrontWindowSnapshot {
        let failure = FinderMenuTargetPolicy.transportFailure(number: number)
        return ToolbarFrontWindowSnapshot(directory: failure.0, selection: failure.1)
    }

    private func toolbarSnapshot(from descriptor: NSAppleEventDescriptor) -> ToolbarFrontWindowSnapshot? {
        guard descriptor.descriptorType == typeAEList, descriptor.numberOfItems >= 3 else {
            return nil
        }

        let state: FinderDirectoryScriptState
        switch descriptor.atIndex(1)?.stringValue {
        case "no-window":
            state = .noWindow
        case "unavailable":
            state = .unavailable
        case "ok":
            state = .path(standardizedPath(descriptor.atIndex(2)?.stringValue) ?? "")
        default:
            return nil
        }

        let selectionPaths = descriptor.atIndex(3).map { Self.stringValues(from: $0) } ?? []
        return ToolbarFrontWindowSnapshot(
            directory: FinderMenuTargetPolicy.directoryQuery(
                state: state,
                pathIsDirectory: pathIsDirectory(state)
            ),
            selection: .paths(selectionPaths.compactMap { standardizedPath($0) })
        )
    }

    private func pathIsDirectory(_ state: FinderDirectoryScriptState) -> Bool {
        guard case .path(let path) = state, !path.isEmpty else {
            return false
        }
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    private func standardizedPath(_ path: String?) -> String? {
        guard let path else { return nil }
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return URL(fileURLWithPath: trimmed).standardizedFileURL.path
    }

    private static func stringValues(from descriptor: NSAppleEventDescriptor) -> [String] {
        guard descriptor.descriptorType == typeAEList else {
            return descriptor.stringValue.map { [$0] } ?? []
        }

        guard descriptor.numberOfItems > 0 else {
            return []
        }

        return (1...descriptor.numberOfItems).compactMap { index in
            descriptor.atIndex(index)?.stringValue
        }
    }

    private func directoryURL(for url: URL) -> URL {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            return url
        }

        return isDirectory.boolValue ? url : url.deletingLastPathComponent()
    }

    private func uniqueDestinationURL(in directory: URL, sourceURL: URL) -> URL {
        let fileManager = FileManager.default
        let originalName = sourceURL.deletingPathExtension().lastPathComponent
        let pathExtension = sourceURL.pathExtension
        var candidate = directory.appendingPathComponent(sourceURL.lastPathComponent)
        var index = 2

        while fileManager.fileExists(atPath: candidate.path) {
            let nextName = "\(originalName) \(index)"
            candidate = directory.appendingPathComponent(nextName)
            if !pathExtension.isEmpty {
                candidate.appendPathExtension(pathExtension)
            }
            index += 1
        }

        return candidate
    }

    private func openDirectoryInTerminal(_ directory: URL) {
        guard let terminalURL = terminalApplicationURL(sharedSettings: readSharedSettings()) else {
            showError(message: L("未找到可用终端应用。"))
            return
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.addsToRecentItems = false
        configuration.promptsUserIfNeeded = true

        NSWorkspace.shared.open([directory], withApplicationAt: terminalURL, configuration: configuration) { [weak self] runningApplication, error in
            if let error {
                self?.showError(message: LF("打开终端失败：%@", error.localizedDescription))
                return
            }

            runningApplication?.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
            self?.diagnosticLog("Opened terminal directly for path: \(directory.path)")
        }
    }

    private func terminalApplicationURL(sharedSettings: SharedSettings) -> URL? {
        if let selectedPath = validTerminalApplicationPath(sharedSettings.selectedTerminalAppPath) {
            return URL(fileURLWithPath: selectedPath, isDirectory: true)
        }

        if let selectedPath = validTerminalApplicationPath(legacySelectedTerminalAppPath()) {
            return URL(fileURLWithPath: selectedPath, isDirectory: true)
        }

        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.systemTerminalBundleIdentifier)
    }

    private func validTerminalApplicationPath(_ path: String?) -> String? {
        guard let selectedPath = path?.trimmingCharacters(in: .whitespacesAndNewlines),
              !selectedPath.isEmpty,
              FileManager.default.fileExists(atPath: selectedPath) else {
            return nil
        }

        return selectedPath
    }

    private func legacySelectedTerminalAppPath() -> String? {
        let preferencesURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences")
            .appendingPathComponent("\(Self.mainAppBundleIdentifier).plist")

        guard let data = try? Data(contentsOf: preferencesURL),
              let payload = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return nil
        }

        return payload[Self.selectedTerminalAppPathKey] as? String
    }

    private func uniqueFileURL(in directory: URL, definition: FileDefinition) throws -> URL {
        let fileManager = FileManager.default
        let baseName = sanitizedBaseName(localizedBaseName(definition))
        var candidate = directory.appendingPathComponent(baseName)
        if let pathExtension = definition.pathExtension {
            candidate.appendPathExtension(pathExtension)
        }

        if !fileManager.fileExists(atPath: candidate.path) {
            return candidate
        }

        for index in 2...999 {
            var next = directory.appendingPathComponent("\(baseName) \(index)")
            if let pathExtension = definition.pathExtension {
                next.appendPathExtension(pathExtension)
            }
            if !fileManager.fileExists(atPath: next.path) {
                return next
            }
        }

        throw CocoaError(.fileWriteFileExists)
    }

    private func localizedBuiltInTitle(_ definition: FileDefinition) -> String {
        if definition.id.hasPrefix("custom.") || definition.id.hasPrefix("template.") {
            return definition.title
        }
        return L(definition.title)
    }

    private func localizedMenuTitle(_ definition: FileDefinition, simplifiedNames: Bool) -> String {
        guard simplifiedNames else { return localizedBuiltInTitle(definition) }

        if let shortTitleKey = Self.builtInShortTitleKeys[definition.id] {
            return L(shortTitleKey)
        }
        if definition.id.hasPrefix("custom."), let pathExtension = definition.pathExtension {
            return pathExtension.uppercased()
        }
        return definition.title
    }

    private func localizedBaseName(_ definition: FileDefinition) -> String {
        if definition.id.hasPrefix("custom.") || definition.id.hasPrefix("template.") {
            return definition.baseName
        }
        return L(definition.baseName)
    }

    private func sanitizedBaseName(_ value: String) -> String {
        var sanitized = value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: " ")
            .replacingOccurrences(of: ":", with: " ")
        while sanitized.contains("  ") {
            sanitized = sanitized.replacingOccurrences(of: "  ", with: " ")
        }
        return sanitized.isEmpty ? L("新建文件") : sanitized
    }

    private func readOnlyVolumeMessage(for directory: URL) -> String? {
        guard let values = try? directory.resourceValues(forKeys: [.volumeIsReadOnlyKey, .volumeNameKey]),
              values.volumeIsReadOnly == true else {
            return nil
        }

        let volumeName = values.volumeName ?? directory.lastPathComponent
        return LF("宗卷“%@”当前以只读方式挂载，无法新建文件。请改用可写宗卷，或使用支持 NTFS 写入的驱动后重新挂载。", volumeName)
    }

    private func showNotice(message: String, opensEfficiencySettings: Bool) {
        var components = URLComponents()
        components.scheme = "quickdoc"
        components.host = Self.finderNoticeHost
        var queryItems = [
            URLQueryItem(name: Self.finderErrorMessageQueryKey, value: message)
        ]
        if opensEfficiencySettings {
            queryItems.append(URLQueryItem(name: Self.finderNoticeActionQueryKey, value: Self.openEfficiencyActionValue))
        }
        components.queryItems = queryItems
        if let url = components.url, NSWorkspace.shared.open(url) {
            return
        }

        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = "QuickDoc"
            alert.informativeText = message
            alert.alertStyle = .informational
            alert.addButton(withTitle: L("好的"))
            alert.runModal()
        }
    }

    private func showError(message: String) {
        var components = URLComponents()
        components.scheme = "quickdoc"
        components.host = Self.finderErrorHost
        components.queryItems = [
            URLQueryItem(name: Self.finderErrorMessageQueryKey, value: message)
        ]
        if let url = components.url, NSWorkspace.shared.open(url) {
            return
        }

        let alert = NSAlert()
        alert.messageText = "QuickDoc"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.runModal()
    }

    private func diagnosticLog(_ message: @autoclosure () -> String) {
        guard Self.diagnosticsEnabled else { return }
        let message = message()

        let timestamp = ISO8601DateFormatter().string(from: Date())
        let line = "[\(timestamp)] \(message)\n"

        guard let data = line.data(using: .utf8) else { return }

        for url in Self.diagnosticLogURLs {
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                if !FileManager.default.fileExists(atPath: url.path) {
                    try data.write(to: url)
                } else {
                    let handle = try FileHandle(forWritingTo: url)
                    defer { try? handle.close() }
                    let currentSize = try handle.seekToEnd()
                    if currentSize >= Self.maximumDiagnosticLogSize {
                        try handle.truncate(atOffset: 0)
                    }
                    try handle.write(contentsOf: data)
                }
                return
            } catch {
                continue
            }
        }
    }

    private static var diagnosticLogURLs: [URL] {
        [
            URL(fileURLWithPath: "/Users/\(NSUserName())")
                .appendingPathComponent("Library/Application Support/QuickDoc/finder-sync.log"),
            FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/QuickDoc/finder-sync.log")
        ]
    }
}

private extension FinderMenuOrigin {
    init(_ menuKind: FIMenuKind) {
        switch menuKind {
        case .contextualMenuForItems:
            self = .items
        case .contextualMenuForContainer:
            self = .container
        case .toolbarItemMenu:
            self = .toolbar
        default:
            self = .other
        }
    }
}

private extension URL {
    var isDesktopDirectory: Bool {
        let realDesktopPath = "/Users/\(NSUserName())/Desktop"
        return path == realDesktopPath
    }
}

private final class FileDefinition: NSObject {
    let id: String
    let title: String
    let baseName: String
    let pathExtension: String?
    private let bundledTemplateExtension: String?
    private let templateFileURL: URL?
    private let text: String?
    private let textProvider: (() -> String)?
    let shouldBeExecutable: Bool

    init(
        id: String,
        title: String,
        baseName: String,
        pathExtension: String?,
        bundledTemplateExtension: String? = nil,
        templateFileURL: URL? = nil,
        text: String? = nil,
        textProvider: (() -> String)? = nil,
        shouldBeExecutable: Bool = false
    ) {
        self.id = id
        self.title = title
        self.baseName = baseName
        self.pathExtension = pathExtension
        self.bundledTemplateExtension = bundledTemplateExtension
        self.templateFileURL = templateFileURL
        self.text = text
        self.textProvider = textProvider
        self.shouldBeExecutable = shouldBeExecutable
    }

    func contents() throws -> Data {
        if let templateFileURL {
            return try Data(contentsOf: templateFileURL)
        }

        if let bundledTemplateExtension {
            guard let url = Bundle(for: FileDefinition.self).url(forResource: "blank", withExtension: bundledTemplateExtension) else {
                throw CocoaError(.fileReadNoSuchFile)
            }
            return try Data(contentsOf: url)
        }

        let resolvedText = textProvider?() ?? text
        return resolvedText?.data(using: .utf8) ?? Data()
    }
}
