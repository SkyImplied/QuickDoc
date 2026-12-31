import Cocoa
import FinderSync
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class QuickDocSettingsModel: ObservableObject {
    private struct GitHubReleaseResponse: Decodable {
        let tagName: String
        let body: String?
        let assets: [GitHubReleaseAssetResponse]

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case body
            case assets
        }
    }

    private struct GitHubReleaseAssetResponse: Decodable {
        let name: String
        let downloadURL: URL
        let digest: String?

        enum CodingKeys: String, CodingKey {
            case name
            case downloadURL = "browser_download_url"
            case digest
        }
    }

    struct AlertContent {
        let title: String
        let message: String
        let style: NSAlert.Style
    }

    struct ExtensionStatus: Equatable {
        let isConfirmed: Bool

        var badgeTitle: String {
            isConfirmed ? L("已确认") : L("需确认")
        }

        var description: String {
            if isConfirmed {
                return L("QuickDoc Finder Sync 扩展已启用，可以正常显示在 Finder 右键菜单中。")
            }

            return L("请在 系统设置 > 隐私与安全性 > 登录项与扩展 中启用 QuickDoc 扩展")
        }

        var tint: Color {
            isConfirmed ? .green : .red
        }

        var backgroundTint: Color {
            tint.opacity(0.12)
        }
    }

    @Published var launchAtLogin: Bool {
        didSet {
            guard !isSynchronizingLaunchAtLogin else { return }
            setLaunchAtLogin(launchAtLogin)
        }
    }

    @Published var silentLaunchAtLogin: Bool {
        didSet {
            UserDefaults.standard.set(silentLaunchAtLogin, forKey: Self.silentLaunchAtLoginKey)
        }
    }

    @Published private(set) var displayMode: QuickDocDisplayMode {
        didSet {
            UserDefaults.standard.set(displayMode.rawValue, forKey: Self.displayModeKey)
            onDisplayModeDidChange?(displayMode)
        }
    }

    @Published private(set) var appearanceMode: QuickDocAppearanceMode {
        didSet {
            UserDefaults.standard.set(appearanceMode.rawValue, forKey: Self.appearanceModeKey)
            onAppearanceModeDidChange?(appearanceMode)
        }
    }

    @Published private(set) var extensionStatus = ExtensionStatus(isConfirmed: false)
    @Published private(set) var isRestartingFinder = false
    @Published private(set) var softwareUpdateState = SoftwareUpdateState.idle
    private var pendingUpdateAsset: GitHubReleaseAsset?
    private var pendingUpdateVersion: String?
    private var preparedSoftwareUpdate: PreparedSoftwareUpdate?
    private var activeUpdateTransfer: SoftwareUpdateTransfer?
    private var updateWindowController: SoftwareUpdateWindowController?
    private var updateCloseHandled = false

    @Published var enabledFileTypes: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(enabledFileTypes), forKey: Self.enabledFileTypesKey)
            writeSharedSettings()
        }
    }

    @Published var customExtensions: [String] {
        didSet {
            UserDefaults.standard.set(customExtensions, forKey: Self.customExtensionsKey)
            reconcileMenuOrder()
            writeSharedSettings()
        }
    }

    @Published var customTemplates: [CustomTemplate] {
        didSet {
            UserDefaults.standard.set(customTemplates.map(\.plistRepresentation), forKey: Self.customTemplatesKey)
            writeSharedSettings()
        }
    }

    @Published var terminalDirectEnabled: Bool {
        didSet {
            UserDefaults.standard.set(terminalDirectEnabled, forKey: Self.terminalDirectEnabledKey)
            writeSharedSettings()
        }
    }

    @Published private(set) var selectedTerminalAppPath: String {
        didSet {
            UserDefaults.standard.set(selectedTerminalAppPath, forKey: Self.selectedTerminalAppPathKey)
            cachedTerminalApplicationIcon = nil
            cachedTerminalApplicationIconPath = nil
            writeSharedSettings()
        }
    }

    @Published var pathCopyEnabled: Bool {
        didSet {
            UserDefaults.standard.set(pathCopyEnabled, forKey: Self.pathCopyEnabledKey)
            writeSharedSettings()
        }
    }

    @Published var quickActionsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(quickActionsEnabled, forKey: Self.quickActionsEnabledKey)
            writeSharedSettings()
        }
    }

    @Published var quickActionsExpanded: Bool {
        didSet {
            UserDefaults.standard.set(quickActionsExpanded, forKey: Self.quickActionsExpandedKey)
            writeSharedSettings()
        }
    }

    @Published var copyActionEnabled: Bool {
        didSet {
            UserDefaults.standard.set(copyActionEnabled, forKey: Self.copyActionEnabledKey)
            writeSharedSettings()
        }
    }

    @Published var pasteActionEnabled: Bool {
        didSet {
            UserDefaults.standard.set(pasteActionEnabled, forKey: Self.pasteActionEnabledKey)
            writeSharedSettings()
        }
    }

    @Published var cutActionEnabled: Bool {
        didSet {
            UserDefaults.standard.set(cutActionEnabled, forKey: Self.cutActionEnabledKey)
            writeSharedSettings()
        }
    }

    @Published var permanentDeleteEnabled: Bool {
        didSet {
            UserDefaults.standard.set(permanentDeleteEnabled, forKey: Self.permanentDeleteEnabledKey)
            writeSharedSettings()
        }
    }

    @Published var externalVolumeContextMenuEnabled: Bool {
        didSet {
            UserDefaults.standard.set(externalVolumeContextMenuEnabled, forKey: Self.externalVolumeContextMenuEnabledKey)
            writeSharedSettings()
        }
    }

    @Published var contextMenuIconsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(contextMenuIconsEnabled, forKey: Self.contextMenuIconsEnabledKey)
            writeSharedSettings()
        }
    }

    @Published var openWithAppsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(openWithAppsEnabled, forKey: Self.openWithAppsEnabledKey)
            writeSharedSettings()
        }
    }

    @Published var simplifiedMenuNames: Bool {
        didSet {
            UserDefaults.standard.set(simplifiedMenuNames, forKey: Self.simplifiedMenuNamesKey)
            writeSharedSettings()
        }
    }

    @Published private(set) var openWithApps: [OpenWithApplication] {
        didSet {
            UserDefaults.standard.set(openWithApps.map(\.plistRepresentation), forKey: Self.openWithAppsKey)
            writeSharedSettings()
        }
    }

    @Published var requestedSettingsPage: SettingsPage?

    @Published private var menuOrder: [String] {
        didSet {
            UserDefaults.standard.set(menuOrder, forKey: Self.menuOrderKey)
            writeSharedSettings()
        }
    }

    let appVersion: String
    var onDisplayModeDidChange: ((QuickDocDisplayMode) -> Void)?
    var onAppearanceModeDidChange: ((QuickDocAppearanceMode) -> Void)?
    private var notificationObservers: [NSObjectProtocol] = []
    private var cachedTerminalApplicationIcon: NSImage?
    private var cachedTerminalApplicationIconPath: String?
    private var cachedOpenWithAppIcons: [String: NSImage] = [:]
    private var isSynchronizingLaunchAtLogin = false
    private static let displayModeKey = "displayMode"
    private static let appearanceModeKey = "appearanceMode"
    private static let silentLaunchAtLoginKey = "silentLaunchAtLogin"
    private static let terminalDirectEnabledKey = "terminalDirectEnabled"
    private static let selectedTerminalAppPathKey = "selectedTerminalAppPath"
    private static let pathCopyEnabledKey = "pathCopyEnabled"
    private static let quickActionsEnabledKey = "quickActionsEnabled"
    private static let quickActionsExpandedKey = "quickActionsExpanded"
    private static let copyActionEnabledKey = "copyActionEnabled"
    private static let pasteActionEnabledKey = "pasteActionEnabled"
    private static let cutActionEnabledKey = "cutActionEnabled"
    private static let permanentDeleteEnabledKey = "permanentDeleteEnabled"
    private static let externalVolumeContextMenuEnabledKey = "externalVolumeContextMenuEnabled"
    private static let contextMenuIconsEnabledKey = "contextMenuIconsEnabled"
    private static let simplifiedMenuNamesKey = "simplifiedMenuNames"
    private static let openWithAppsEnabledKey = "openWithAppsEnabled"
    private static let openWithAppsKey = "openWithApps"
    private static let settingsDidChangeNotification = "com.skyimplied.QuickDoc.settingsDidChange" as CFString
    private static let enabledFileTypesKey = "enabledFileTypes"
    private static let customExtensionsKey = "customExtensions"
    private static let customTemplatesKey = "customTemplates"
    private static let menuOrderKey = "menuOrder"
    private static let bundleIdentifier = "com.skyimplied.QuickDoc"
#if SIDEBAR_PREVIEW
    var previewCustomExtensionDraft = ""
#endif

    private static let loginItemIdentifier = "com.skyimplied.QuickDoc.LoginItem"
    private static let systemTerminalBundleIdentifier = "com.apple.Terminal"
    private static let latestReleaseAPIURL = URL(string: "https://api.github.com/repos/SkyImplied/QuickDoc/releases/latest")!
    private static let latestReleaseURL = URL(string: "https://github.com/SkyImplied/QuickDoc/releases/latest")!
    private static let systemTerminalApplication = TerminalApplicationOption(
        title: L("系统终端"),
        bundleIdentifier: systemTerminalBundleIdentifier,
        path: nil
    )

    init(
        previewQuickActionsEnabled: Bool = true,
        previewPermanentDeleteEnabled: Bool = false,
        previewQuickActionsExpanded: Bool = false,
        previewTerminalPath: String = "",
        previewEnabledFileTypeIDs: [String]? = nil,
        previewCustomExtensions: [String] = [],
        previewCustomTemplates: [CustomTemplate] = [],
        previewCustomExtensionDraft: String = "",
        previewOpenWithAppsEnabled: Bool = false,
        previewOpenWithApps: [OpenWithApplication] = []
    ) {
        let defaultTypes = quickDocFileTypes.filter(\.enabledByDefault).map(\.id)
#if SIDEBAR_PREVIEW
        launchAtLogin = false
        silentLaunchAtLogin = false
        displayMode = .menuBarOnly
        appearanceMode = .system
        terminalDirectEnabled = true
        selectedTerminalAppPath = previewTerminalPath
        pathCopyEnabled = true
        quickActionsEnabled = previewQuickActionsEnabled
        quickActionsExpanded = previewQuickActionsExpanded
        copyActionEnabled = true
        pasteActionEnabled = true
        cutActionEnabled = true
        permanentDeleteEnabled = previewPermanentDeleteEnabled
        externalVolumeContextMenuEnabled = false
        contextMenuIconsEnabled = true
        simplifiedMenuNames = false
        openWithAppsEnabled = previewOpenWithAppsEnabled
        openWithApps = previewOpenWithApps
        enabledFileTypes = Set(previewEnabledFileTypeIDs ?? defaultTypes)
        customExtensions = previewCustomExtensions
        customTemplates = previewCustomTemplates
        menuOrder = Self.normalizedMenuOrder(Self.defaultMenuOrder, customExtensions: previewCustomExtensions)
        self.previewCustomExtensionDraft = previewCustomExtensionDraft
        appVersion = "1.8.0"
#else
        _ = (previewQuickActionsEnabled, previewPermanentDeleteEnabled, previewQuickActionsExpanded, previewTerminalPath, previewEnabledFileTypeIDs, previewCustomExtensions, previewCustomTemplates, previewCustomExtensionDraft, previewOpenWithAppsEnabled, previewOpenWithApps)
        UserDefaults.standard.register(defaults: [
            Self.displayModeKey: QuickDocDisplayMode.menuBarOnly.rawValue,
            Self.appearanceModeKey: QuickDocAppearanceMode.system.rawValue,
            Self.silentLaunchAtLoginKey: false,
            Self.terminalDirectEnabledKey: true,
            Self.selectedTerminalAppPathKey: "",
            Self.pathCopyEnabledKey: true,
            Self.quickActionsEnabledKey: true,
            Self.quickActionsExpandedKey: false,
            Self.copyActionEnabledKey: true,
            Self.pasteActionEnabledKey: true,
            Self.cutActionEnabledKey: true,
            Self.permanentDeleteEnabledKey: false,
            Self.externalVolumeContextMenuEnabledKey: false,
            Self.contextMenuIconsEnabledKey: true,
            Self.simplifiedMenuNamesKey: false,
            Self.openWithAppsEnabledKey: false,
            Self.openWithAppsKey: [],
            Self.enabledFileTypesKey: defaultTypes,
            Self.customExtensionsKey: [],
            Self.customTemplatesKey: [],
            Self.menuOrderKey: Self.defaultMenuOrder
        ])
        let sharedSettings = Self.readSharedSettings()

        launchAtLogin = Self.isLaunchAtLoginEnabled
        silentLaunchAtLogin = UserDefaults.standard.bool(forKey: Self.silentLaunchAtLoginKey)
        displayMode = QuickDocDisplayMode(
            rawValue: UserDefaults.standard.string(forKey: Self.displayModeKey) ?? QuickDocDisplayMode.menuBarOnly.rawValue
        ) ?? .menuBarOnly
        appearanceMode = QuickDocAppearanceMode(
            rawValue: UserDefaults.standard.string(forKey: Self.appearanceModeKey) ?? QuickDocAppearanceMode.system.rawValue
        ) ?? .system
        terminalDirectEnabled = sharedSettings.terminalDirectEnabled ?? UserDefaults.standard.object(forKey: Self.terminalDirectEnabledKey) as? Bool ?? true
        selectedTerminalAppPath = UserDefaults.standard.string(forKey: Self.selectedTerminalAppPathKey) ?? ""
        pathCopyEnabled = sharedSettings.pathCopyEnabled ?? UserDefaults.standard.object(forKey: Self.pathCopyEnabledKey) as? Bool ?? true
        quickActionsEnabled = sharedSettings.quickActionsEnabled ?? UserDefaults.standard.object(forKey: Self.quickActionsEnabledKey) as? Bool ?? true
        quickActionsExpanded = sharedSettings.quickActionsExpanded ?? UserDefaults.standard.object(forKey: Self.quickActionsExpandedKey) as? Bool ?? false
        copyActionEnabled = sharedSettings.copyActionEnabled ?? UserDefaults.standard.object(forKey: Self.copyActionEnabledKey) as? Bool ?? true
        pasteActionEnabled = sharedSettings.pasteActionEnabled ?? UserDefaults.standard.object(forKey: Self.pasteActionEnabledKey) as? Bool ?? true
        cutActionEnabled = sharedSettings.cutActionEnabled ?? UserDefaults.standard.object(forKey: Self.cutActionEnabledKey) as? Bool ?? true
        permanentDeleteEnabled = sharedSettings.permanentDeleteEnabled ?? UserDefaults.standard.object(forKey: Self.permanentDeleteEnabledKey) as? Bool ?? false
        externalVolumeContextMenuEnabled = sharedSettings.externalVolumeContextMenuEnabled ?? UserDefaults.standard.object(forKey: Self.externalVolumeContextMenuEnabledKey) as? Bool ?? false
        contextMenuIconsEnabled = sharedSettings.contextMenuIconsEnabled ?? UserDefaults.standard.object(forKey: Self.contextMenuIconsEnabledKey) as? Bool ?? true
        simplifiedMenuNames = sharedSettings.simplifiedMenuNames ?? UserDefaults.standard.object(forKey: Self.simplifiedMenuNamesKey) as? Bool ?? false
        openWithAppsEnabled = sharedSettings.openWithAppsEnabled ?? UserDefaults.standard.object(forKey: Self.openWithAppsEnabledKey) as? Bool ?? false
        let storedOpenWithApps = sharedSettings.openWithApps
            ?? Self.decodeOpenWithApps(UserDefaults.standard.array(forKey: Self.openWithAppsKey))
        openWithApps = Self.preparedOpenWithApps(Self.normalizedOpenWithApps(storedOpenWithApps))
        let storedCustomExtensions = sharedSettings.customExtensions ?? UserDefaults.standard.stringArray(forKey: Self.customExtensionsKey) ?? []
        let storedCustomTemplates = sharedSettings.customTemplates
            ?? Self.decodeCustomTemplates(UserDefaults.standard.array(forKey: Self.customTemplatesKey))
        enabledFileTypes = Set(sharedSettings.enabledFileTypes ?? UserDefaults.standard.stringArray(forKey: Self.enabledFileTypesKey) ?? defaultTypes)
        customExtensions = storedCustomExtensions
        customTemplates = Self.normalizedCustomTemplates(storedCustomTemplates, customExtensions: storedCustomExtensions)
        menuOrder = Self.normalizedMenuOrder(sharedSettings.menuOrder ?? UserDefaults.standard.stringArray(forKey: Self.menuOrderKey) ?? Self.defaultMenuOrder, customExtensions: storedCustomExtensions)
        appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        reconcileMenuOrder()
        writeSharedSettings()
        refreshExtensionStatus()
        observeAppActivation()
        migrateLegacyLaunchAtLoginIfNeeded()
#endif
    }

    deinit {
        for observer in notificationObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    var softwareUpdateButtonTitle: String {
        softwareUpdateState.buttonTitle
    }

    var softwareUpdateStatusText: String {
        softwareUpdateState.statusText
    }

    var isSoftwareUpdateInProgress: Bool {
        softwareUpdateState.isWorking
    }

    var isInstalledViaHomebrew: Bool {
        HomebrewCaskInstallation.isManagedByHomebrew()
    }

    var homebrewUpgradeCommand: String {
        HomebrewCaskInstallation.upgradeCommand
    }

    func copyHomebrewUpgradeCommand() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(homebrewUpgradeCommand, forType: .string)
        showAlert(
            title: L("已复制 Homebrew 更新命令"),
            message: LF("已复制到剪贴板：%@\n请在终端中运行该命令升级 QuickDoc。", homebrewUpgradeCommand)
        )
    }

    var selectedTerminalApplicationURL: URL? {
        selectedTerminalApplication?.resolvedURL
            ?? Self.systemTerminalApplication.resolvedURL
    }

    var selectedTerminalApplicationName: String {
        if selectedTerminalAppPath.isEmpty {
            return L("系统终端")
        }
        return selectedTerminalApplication?.title ?? L("系统终端")
    }

    var selectedTerminalApplicationPathText: String {
        selectedTerminalApplicationURL?.path ?? L("未找到可用终端")
    }

    var selectedTerminalApplicationIcon: NSImage {
        let iconPath = selectedTerminalApplicationURL?.path
        if cachedTerminalApplicationIconPath == iconPath,
           let cachedTerminalApplicationIcon {
            return cachedTerminalApplicationIcon
        }

        let icon = selectedTerminalApplication?.icon
            ?? Self.systemTerminalApplication.icon
        cachedTerminalApplicationIconPath = iconPath
        cachedTerminalApplicationIcon = icon
        return icon
    }

    var hasCustomTerminalApplication: Bool {
        !selectedTerminalAppPath.isEmpty
    }

    var orderedBuiltInFileTypes: [FileType] {
        let builtInByID = Dictionary(uniqueKeysWithValues: quickDocFileTypes.map { ($0.id, $0) })
        var seen = Set<String>()
        var ordered: [FileType] = []

        for id in menuOrder {
            if let type = builtInByID[id], seen.insert(id).inserted {
                ordered.append(type)
            }
        }
        for type in quickDocFileTypes where seen.insert(type.id).inserted {
            ordered.append(type)
        }
        return ordered
    }

    var menuPreviewItems: [MenuPreviewItem] {
        menuOrder.compactMap { id in
            guard enabledFileTypes.contains(id) || id.hasPrefix(Self.customMenuIDPrefix) else {
                return nil
            }
            return menuItem(for: id)
        }
    }

    var templateFileTypes: [TemplateFileType] {
        let builtInTypes = quickDocFileTypes.compactMap { type -> TemplateFileType? in
            guard enabledFileTypes.contains(type.id),
                  let pathExtension = type.pathExtension else {
                return nil
            }
            return TemplateFileType(id: type.id, title: type.title, pathExtension: pathExtension)
        }

        let customTypes = customExtensions.map { fileExtension in
            TemplateFileType(
                id: Self.customMenuID(for: fileExtension),
                title: "\(fileExtension.uppercased()) (.\(fileExtension))",
                pathExtension: fileExtension
            )
        }

        return builtInTypes + customTypes
    }

    var templateFileTypesWithTemplates: [TemplateFileType] {
        templateFileTypes.filter { type in
            customTemplates.contains { $0.fileTypeID == type.id }
        }
    }

    func customTemplates(for fileTypeID: String) -> [CustomTemplate] {
        customTemplates.filter { $0.fileTypeID == fileTypeID }
    }

    func customTemplateFileExists(_ template: CustomTemplate) -> Bool {
        FileManager.default.fileExists(atPath: Self.templateURL(for: template).path)
    }

    func templateFileTypeID(matchingPathExtension pathExtension: String) -> String? {
        let normalized = normalizeExtension(pathExtension)
        guard !normalized.isEmpty else { return nil }
        return templateFileTypes.first { $0.pathExtension == normalized }?.id
    }

    func menuTitle(forTemplateFileTypeID fileTypeID: String) -> String? {
        if let builtIn = quickDocFileTypes.first(where: { $0.id == fileTypeID }) {
            return simplifiedMenuNames ? builtIn.shortMenuTitle : builtIn.menuTitle
        }

        guard fileTypeID.hasPrefix(Self.customMenuIDPrefix) else { return nil }
        let fileExtension = String(fileTypeID.dropFirst(Self.customMenuIDPrefix.count))
        guard customExtensions.contains(fileExtension) else { return nil }
        return simplifiedMenuNames ? fileExtension.uppercased() : LF("新建 %@ 文件", fileExtension.uppercased())
    }

    func chooseTerminalApplication() {
        let panel = NSOpenPanel()
        panel.title = L("选择终端 App")
        panel.message = L("请选择一个可打开文件夹的终端应用。")
        panel.prompt = L("选择")
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.application]

        guard panel.runModal() == .OK,
              let url = panel.url else {
            return
        }

        guard url.pathExtension.lowercased() == "app",
              FileManager.default.fileExists(atPath: url.path) else {
            showAlert(title: L("无法选择终端"), message: L("请选择有效的 macOS 应用。"))
            return
        }

        selectedTerminalAppPath = url.path
    }

    func resetTerminalApplication() {
        selectedTerminalAppPath = ""
    }

    func addOpenWithApplications() {
        let panel = NSOpenPanel()
        panel.title = L("选择要添加的应用")
        panel.message = L("请选择一个或多个要添加到“使用其他应用打开”菜单的应用程序。")
        panel.prompt = L("添加")
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.application]

        guard panel.runModal() == .OK, !panel.urls.isEmpty else {
            return
        }

        var updatedApps = openWithApps
        var addedCount = 0
        var duplicateCount = 0
        var invalidCount = 0

        for url in panel.urls {
            let standardizedURL = url.standardizedFileURL
            guard standardizedURL.pathExtension.lowercased() == "app",
                  FileManager.default.fileExists(atPath: standardizedURL.path) else {
                invalidCount += 1
                continue
            }

            let bundle = Bundle(url: standardizedURL)
            let bundleIdentifier = bundle?.bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines)
            let normalizedBundleID = (bundleIdentifier?.isEmpty == false) ? bundleIdentifier : nil
            let isDuplicate = updatedApps.contains { $0.applicationPath == standardizedURL.path }
            if isDuplicate {
                duplicateCount += 1
                continue
            }

            let id = UUID().uuidString
            let displayName = Self.applicationDisplayName(for: standardizedURL, bundle: bundle)
            let iconFileName = Self.persistOpenWithAppIcon(for: standardizedURL, id: id)
            updatedApps.append(OpenWithApplication(
                id: id,
                displayName: displayName,
                bundleIdentifier: normalizedBundleID,
                applicationPath: standardizedURL.path,
                iconFileName: iconFileName
            ))
            addedCount += 1
        }

        if addedCount > 0 {
            openWithApps = updatedApps
        } else if duplicateCount > 0 && invalidCount == 0 {
            showAlert(title: L("应用已存在"), message: L("所选应用已在列表中。"))
        } else if invalidCount > 0 {
            showAlert(title: L("无法添加应用"), message: L("请选择有效的 macOS 应用。"))
        }
    }

    func removeOpenWithApplication(_ appID: String) {
        if let app = openWithApps.first(where: { $0.id == appID }),
           let iconFileName = app.iconFileName {
            try? FileManager.default.removeItem(at: Self.openWithAppIconURL(fileName: iconFileName))
        }
        cachedOpenWithAppIcons.removeValue(forKey: appID)
        openWithApps.removeAll { $0.id == appID }
    }

    func revealOpenWithApplicationInFinder(_ app: OpenWithApplication) {
        guard let url = resolvedOpenWithApplicationURL(for: app) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openWithApplicationExists(_ app: OpenWithApplication) -> Bool {
#if SIDEBAR_PREVIEW
        true
#else
        resolvedOpenWithApplicationURL(for: app) != nil
#endif
    }

    func resolvedOpenWithApplicationURL(for app: OpenWithApplication) -> URL? {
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

    func openWithApplicationIcon(for app: OpenWithApplication) -> NSImage {
        if let cached = cachedOpenWithAppIcons[app.id] {
            return cached
        }

        let icon: NSImage
        if let appURL = resolvedOpenWithApplicationURL(for: app) {
            icon = NSWorkspace.shared.icon(forFile: appURL.path)
        } else if let iconFileName = app.iconFileName,
                  let stored = NSImage(contentsOf: Self.openWithAppIconURL(fileName: iconFileName)) {
            icon = stored
        } else {
            icon = NSWorkspace.shared.icon(for: .application)
        }

        cachedOpenWithAppIcons[app.id] = icon
        return icon
    }

    private var selectedTerminalApplication: TerminalApplicationOption? {
        if selectedTerminalAppPath.isEmpty {
            return Self.systemTerminalApplication
        }

        guard FileManager.default.fileExists(atPath: selectedTerminalAppPath) else {
            return nil
        }

        return Self.terminalApplicationOption(for: URL(fileURLWithPath: selectedTerminalAppPath, isDirectory: true))
    }

    private static func terminalApplicationOption(for url: URL) -> TerminalApplicationOption {
        let bundle = Bundle(url: url)
        let displayName = bundle?.localizedInfoDictionary?["CFBundleDisplayName"] as? String
            ?? bundle?.infoDictionary?["CFBundleDisplayName"] as? String
            ?? bundle?.localizedInfoDictionary?["CFBundleName"] as? String
            ?? bundle?.infoDictionary?["CFBundleName"] as? String
            ?? url.deletingPathExtension().lastPathComponent

        return TerminalApplicationOption(
            title: displayName,
            bundleIdentifier: bundle?.bundleIdentifier,
            path: url.path
        )
    }

    func setFileType(_ id: String, enabled: Bool) {
        if enabled {
            enabledFileTypes.insert(id)
        } else {
            enabledFileTypes.remove(id)
        }
        reconcileMenuOrder()
    }

    func addCustomExtension(_ value: String) -> Bool {
        let normalized = normalizeExtension(value)
        guard !normalized.isEmpty else {
            showAlert(title: L("无法添加后缀"), message: L("请输入文件后缀，例如 yaml 或 .log。"))
            return false
        }

        guard quickDocFileTypes.allSatisfy({ $0.pathExtension != normalized }) else {
            showAlert(title: L("后缀已存在"), message: LF(".%@ 已在内置文件类型中。", normalized))
            return false
        }

        guard !customExtensions.contains(normalized) else {
            showAlert(title: L("后缀已存在"), message: LF(".%@ 已经添加。", normalized))
            return false
        }

        customExtensions.append(normalized)
        return true
    }

    func removeCustomExtension(_ value: String) {
        let removedTemplateFileTypeID = Self.customMenuID(for: value)
        customTemplates
            .filter { $0.fileTypeID == removedTemplateFileTypeID }
            .forEach { try? FileManager.default.removeItem(at: Self.templateURL(for: $0)) }
        customExtensions.removeAll { $0 == value }
        customTemplates.removeAll { $0.fileTypeID == removedTemplateFileTypeID }
    }

    func addCustomTemplate(
        from sourceURL: URL,
        displayName: String,
        fileTypeID: String,
        isVisibleInContextMenu: Bool
    ) -> Bool {
        let normalizedName = normalizeTemplateDisplayName(displayName)
        guard !normalizedName.isEmpty else {
            showAlert(title: L("无法添加模板"), message: L("请输入模板在右键菜单里显示的名称。"))
            return false
        }

        guard let fileType = templateFileTypes.first(where: { $0.id == fileTypeID }) else {
            showAlert(title: L("无法添加模板"), message: L("请选择要关联的文件类型。"))
            return false
        }

        let sourceExtension = normalizeExtension(sourceURL.pathExtension)
        guard sourceExtension == fileType.pathExtension else {
            showAlert(
                title: L("模板类型不匹配"),
                message: LF("当前文件是 .%@，请选择 .%@ 文件，或改关联到匹配的文件类型。", sourceExtension.isEmpty ? L("无后缀") : sourceExtension, fileType.pathExtension)
            )
            return false
        }

        do {
            let templateID = UUID().uuidString
            let storedFileName = "\(templateID).\(fileType.pathExtension)"
            let destinationURL = Self.customTemplatesDirectory.appendingPathComponent(storedFileName)
            try FileManager.default.createDirectory(at: Self.customTemplatesDirectory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                try FileManager.default.removeItem(at: destinationURL)
            }
            try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
            customTemplates.append(CustomTemplate(
                id: templateID,
                displayName: normalizedName,
                fileTypeID: fileTypeID,
                storedFileName: storedFileName,
                originalFileName: sourceURL.lastPathComponent,
                isVisibleInContextMenu: isVisibleInContextMenu
            ))
            return true
        } catch {
            showAlert(title: L("添加模板失败"), message: error.localizedDescription)
            return false
        }
    }

    func setCustomTemplate(_ templateID: String, visibleInContextMenu: Bool) {
        guard let index = customTemplates.firstIndex(where: { $0.id == templateID }) else { return }
        customTemplates[index].isVisibleInContextMenu = visibleInContextMenu
    }

    func renameCustomTemplate(_ templateID: String) {
        guard let index = customTemplates.firstIndex(where: { $0.id == templateID }) else { return }

        let alert = NSAlert()
        alert.messageText = L("重命名模板")
        alert.informativeText = L("请输入此模板在 Finder 右键菜单中的显示名称。")
        alert.alertStyle = .informational
        alert.addButton(withTitle: L("保存"))
        alert.addButton(withTitle: L("取消"))

        let textField = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        textField.stringValue = customTemplates[index].displayName
        alert.accessoryView = textField

        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let normalizedName = normalizeTemplateDisplayName(textField.stringValue)
        guard !normalizedName.isEmpty else {
            showAlert(title: L("无法重命名模板"), message: L("显示名称不能为空。"))
            return
        }

        customTemplates[index].displayName = normalizedName
    }

    func removeCustomTemplate(_ templateID: String) {
        guard let template = customTemplates.first(where: { $0.id == templateID }) else { return }

        let alert = NSAlert()
        alert.messageText = L("删除模板")
        alert.informativeText = LF("删除“%@”后，它将不再显示在右键菜单中，已保存的模板副本也会被移除。", template.displayName)
        alert.alertStyle = .warning
        alert.addButton(withTitle: L("删除"))
        alert.addButton(withTitle: L("取消"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        try? FileManager.default.removeItem(at: Self.templateURL(for: template))
        customTemplates.removeAll { $0.id == templateID }
    }

    func canMoveCustomTemplate(_ templateID: String, direction: TemplateMoveDirection) -> Bool {
        guard let template = customTemplates.first(where: { $0.id == templateID }) else { return false }
        let group = customTemplates(for: template.fileTypeID)
        guard let groupIndex = group.firstIndex(where: { $0.id == templateID }) else { return false }

        switch direction {
        case .up:
            return groupIndex > 0
        case .down:
            return groupIndex < group.count - 1
        }
    }

    func moveCustomTemplate(_ templateID: String, direction: TemplateMoveDirection) {
        guard let template = customTemplates.first(where: { $0.id == templateID }) else { return }
        let group = customTemplates(for: template.fileTypeID)
        guard let groupIndex = group.firstIndex(where: { $0.id == templateID }) else { return }

        let targetGroupIndex: Int
        switch direction {
        case .up:
            targetGroupIndex = groupIndex - 1
        case .down:
            targetGroupIndex = groupIndex + 1
        }

        guard group.indices.contains(targetGroupIndex),
              let sourceIndex = customTemplates.firstIndex(where: { $0.id == templateID }),
              let targetIndex = customTemplates.firstIndex(where: { $0.id == group[targetGroupIndex].id }) else {
            return
        }

        customTemplates.swapAt(sourceIndex, targetIndex)
    }

    func applyPreviewSelectionOrder(_ prioritizedIDs: [String], baseVisibleOrder: [String]) {
        let currentlyVisibleIDs = Set(menuPreviewItems.map(\.id))
        let normalizedPriorities = prioritizedIDs.filter { currentlyVisibleIDs.contains($0) }
        let remainingVisibleIDs = baseVisibleOrder.filter {
            currentlyVisibleIDs.contains($0) && !normalizedPriorities.contains($0)
        }
        let visibleOrder = normalizedPriorities + remainingVisibleIDs
        let visibleIDSet = Set(visibleOrder)
        let hiddenOrderedIDs = menuOrder.filter { !visibleIDSet.contains($0) }
        menuOrder = Self.normalizedMenuOrder(visibleOrder + hiddenOrderedIDs, customExtensions: customExtensions)
    }

    func openExtensionSettings() {
        refreshExtensionStatus()

        if let url = URL(string: "x-apple.systempreferences:com.apple.ExtensionsPreferences") {
            NSWorkspace.shared.open(url)
        }
    }

    func refreshExtensionStatus() {
        let refreshedStatus = ExtensionStatus(isConfirmed: FIFinderSyncController.isExtensionEnabled)
        guard refreshedStatus != extensionStatus else { return }
        extensionStatus = refreshedStatus
    }

    func requestDisplayModeChange(_ newMode: QuickDocDisplayMode) {
        guard newMode != displayMode else { return }

        if newMode == .hiddenBoth {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = L("确认隐藏菜单栏与 Dock")
            alert.informativeText = L("切换后 QuickDoc 将不在菜单栏和 Dock 中显示，只会在后台运行。你仍可通过再次启动应用重新打开设置界面。")
            alert.alertStyle = .warning
            alert.addButton(withTitle: L("继续切换"))
            alert.addButton(withTitle: L("取消"))

            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }

        displayMode = newMode
    }

    func setAppearanceMode(_ newMode: QuickDocAppearanceMode) {
        guard newMode != appearanceMode else { return }
        appearanceMode = newMode
    }

    func restartFinder() {
        guard !isRestartingFinder else { return }
        isRestartingFinder = true

        Task {
            let alert = await restartFinderWorkflow()
            isRestartingFinder = false
            showAlert(alert)
        }
    }

    func checkForSoftwareUpdate() {
        guard !softwareUpdateState.isWorking else {
            updateWindowController?.orderFront()
            return
        }
        softwareUpdateState = .checking

        Task {
            do {
                try await checkForSoftwareUpdateWorkflow()
            } catch {
                softwareUpdateState = .idle
                closeUpdateWindow()
                showAlert(title: L("检查更新失败"), message: error.localizedDescription)
            }
        }
    }

    func installDownloadedSoftwareUpdate() {
        guard case let .ready(version) = softwareUpdateState,
              let preparedSoftwareUpdate else {
            return
        }
        softwareUpdateState = .preparing(version: version)
        updateWindowController?.update(.installing)
        do {
            try scheduleSoftwareUpdateInstallation(preparedSoftwareUpdate)
        } catch {
            softwareUpdateState = .failed(version: version)
            updateWindowController?.update(.failed(error.localizedDescription))
        }
    }

    func retrySoftwareUpdateDownload() {
        guard pendingUpdateAsset != nil, pendingUpdateVersion != nil else { return }
        Task {
            await downloadPendingSoftwareUpdate()
        }
    }

    func cancelSoftwareUpdateDownload() {
        activeUpdateTransfer?.cancel()
        activeUpdateTransfer = nil
        discardPreparedSoftwareUpdate()
        softwareUpdateState = .idle
        closeUpdateWindow()
    }

    func showFeatureComingSoon(featureName: String) {
        showAlert(
            title: L("功能等待未来更新"),
            message: LF("%@ 功能正在规划中，当前版本暂未开放，敬请期待后续版本更新。", featureName)
        )
    }

    private func checkForSoftwareUpdateWorkflow() async throws {
        let release = try await fetchLatestRelease()
        guard let latestVersion = Self.normalizedVersion(release.tagName) else {
            throw SoftwareUpdateError.invalidReleaseVersion(release.tagName)
        }

        guard Self.isVersion(latestVersion, newerThan: appVersion) else {
            softwareUpdateState = .idle
            showAlert(
                title: L("已是最新版本"),
                message: LF("当前安装的 QuickDoc v%@ 已经是最新版本。", appVersion)
            )
            return
        }

        guard confirmSoftwareUpdate(version: latestVersion, releaseNotes: release.body) else {
            softwareUpdateState = .idle
            return
        }

        guard let asset = release.assets.first(where: { asset in
            asset.name.lowercased().hasPrefix("quickdoc-")
                && asset.name.lowercased().hasSuffix(".zip")
        }) else {
            throw SoftwareUpdateError.missingZipAsset
        }
        guard !asset.digest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SoftwareUpdateError.missingDigest
        }

        pendingUpdateAsset = asset
        pendingUpdateVersion = latestVersion
        await downloadPendingSoftwareUpdate()
    }

    private func downloadPendingSoftwareUpdate() async {
        guard let asset = pendingUpdateAsset, let version = pendingUpdateVersion else { return }
        discardPreparedSoftwareUpdate()
        updateCloseHandled = false
        let transfer = SoftwareUpdateTransfer()
        activeUpdateTransfer = transfer
        softwareUpdateState = .downloading(version: version)
        presentUpdateWindow(.downloading(received: 0, expected: 0))

        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickDocUpdate-\(UUID().uuidString)", isDirectory: true)
        do {
            let prepared = try await SoftwareUpdatePipeline.prepare(
                asset: asset,
                version: version,
                bundleIdentifier: Self.bundleIdentifier,
                appexBundleIdentifier: "com.skyimplied.QuickDoc.FinderSync",
                loginItemBundleIdentifier: "com.skyimplied.QuickDoc.LoginItem",
                rootURL: rootURL,
                fetcher: transfer,
                progress: { received, expected in
                    Task { @MainActor in
                        guard case .downloading = self.softwareUpdateState else { return }
                        self.updateWindowController?.update(.downloading(received: received, expected: expected))
                    }
                },
                onVerify: {
                    Task { @MainActor in
                        guard self.softwareUpdateState.isWorking else { return }
                        self.softwareUpdateState = .verifying(version: version)
                        self.updateWindowController?.update(.verifying)
                    }
                }
            )
            guard !updateCloseHandled else {
                try? FileManager.default.removeItem(at: prepared.rootURL)
                return
            }
            preparedSoftwareUpdate = prepared
            activeUpdateTransfer = nil
            softwareUpdateState = .ready(version: version)
            presentUpdateWindow(.ready)
        } catch let error as SoftwareUpdateError where error.isCancellation || updateCloseHandled {
            softwareUpdateState = .idle
            closeUpdateWindow()
        } catch {
            activeUpdateTransfer = nil
            softwareUpdateState = .failed(version: version)
            presentUpdateWindow(.failed(error.localizedDescription))
        }
    }

    private func confirmSoftwareUpdate(version: String, releaseNotes: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = LF("发现新版本 v%@", version)
        alert.alertStyle = .informational
        alert.accessoryView = releaseNotesAccessoryView(version: version, releaseNotes: releaseNotes)

        if isInstalledViaHomebrew {
            alert.informativeText = LF(
                "检测到当前 QuickDoc 通过 Homebrew 安装。建议在终端运行 %@ 升级以保持版本记录同步，也可以继续在应用内更新。",
                homebrewUpgradeCommand
            )
            alert.addButton(withTitle: L("复制 Homebrew 命令"))
            alert.addButton(withTitle: L("仍在应用内更新"))
            alert.addButton(withTitle: L("暂不更新"))

            let response = alert.runModal()
            if response == .alertFirstButtonReturn {
                copyHomebrewUpgradeCommand()
                return false
            }
            return response == .alertSecondButtonReturn
        }

        alert.informativeText = L("是否下载新版本？下载并校验完成后，需要你在更新窗口点击“安装并重启应用”，QuickDoc 才会替换并重新打开。")
        alert.addButton(withTitle: L("确认更新"))
        alert.addButton(withTitle: L("暂不更新"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func releaseNotesAccessoryView(version: String, releaseNotes: String) -> NSView {
        let notes = Self.normalizedReleaseNotes(releaseNotes)
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 460, height: 180))
        textView.string = LF("v%@ 更新内容\n\n%@", version, notes)
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        textView.textColor = .labelColor
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 460, height: CGFloat.greatestFiniteMagnitude)
        textView.autoresizingMask = [.width]

        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 460, height: 180))
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .bezelBorder
        scrollView.documentView = textView
        return scrollView
    }

    private static func normalizedReleaseNotes(_ value: String) -> String {
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else {
            return L("此版本暂未填写发布说明。")
        }

        return String(normalized.prefix(4_000))
    }

    private func fetchLatestRelease() async throws -> GitHubRelease {
        do {
            return try await fetchLatestReleaseFromAPI()
        } catch {
            return try await fetchLatestReleaseFromRedirect(apiFailure: error)
        }
    }

    private func fetchLatestReleaseFromAPI() async throws -> GitHubRelease {
        var request = URLRequest(url: Self.latestReleaseAPIURL)
        request.setValue("QuickDoc/\(appVersion)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw SoftwareUpdateError.invalidReleaseResponse
        }
        if SoftwareUpdateReleaseParser.isGitHubRateLimitResponse(httpResponse, data: data) {
            throw SoftwareUpdateError.apiRateLimited
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw SoftwareUpdateError.invalidReleaseResponse
        }

        let apiRelease: GitHubReleaseResponse
        do {
            apiRelease = try JSONDecoder().decode(GitHubReleaseResponse.self, from: data)
        } catch {
            throw SoftwareUpdateError.invalidReleaseResponse
        }

        return GitHubRelease(
            tagName: apiRelease.tagName,
            body: apiRelease.body ?? "",
            assets: apiRelease.assets.map {
                GitHubReleaseAsset(name: $0.name, downloadURL: $0.downloadURL, digest: $0.digest ?? "")
            }
        )
    }

    private func fetchLatestReleaseFromRedirect(apiFailure: Error) async throws -> GitHubRelease {
        var request = URLRequest(url: Self.latestReleaseURL)
        request.setValue("QuickDoc/\(appVersion)", forHTTPHeaderField: "User-Agent")

        let (_, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode),
              let resolvedURL = httpResponse.url,
              resolvedURL.host == "github.com",
              resolvedURL.path.contains("/SkyImplied/QuickDoc/releases/tag/") else {
            if let updateError = apiFailure as? SoftwareUpdateError, case .apiRateLimited = updateError {
                throw SoftwareUpdateError.apiRateLimited
            }
            throw SoftwareUpdateError.invalidReleaseResponse
        }

        let tagName = resolvedURL.lastPathComponent
        guard let version = Self.normalizedVersion(tagName),
              let downloadURL = URL(
                string: "https://github.com/SkyImplied/QuickDoc/releases/download/\(tagName)/QuickDoc-\(version).zip"
              ) else {
            throw SoftwareUpdateError.invalidReleaseVersion(tagName)
        }

        guard Self.isVersion(version, newerThan: appVersion) else {
            return GitHubRelease(tagName: tagName, body: "", assets: [])
        }

        let assetName = "QuickDoc-\(version).zip"
        let digest = try await fetchReleaseDigest(tagName: tagName, assetName: assetName, apiFailure: apiFailure)
        return GitHubRelease(
            tagName: tagName,
            body: "",
            assets: [GitHubReleaseAsset(name: assetName, downloadURL: downloadURL, digest: digest)]
        )
    }

    private func fetchReleaseDigest(tagName: String, assetName: String, apiFailure: Error) async throws -> String {
        if let expandedDigest = try? await fetchReleaseDigestFromExpandedAssets(tagName: tagName, assetName: assetName) {
            return expandedDigest
        }

        if let updateError = apiFailure as? SoftwareUpdateError, case .apiRateLimited = updateError {
            throw SoftwareUpdateError.apiRateLimited
        }

        return try await fetchReleaseDigestFromAPI(tagName: tagName, assetName: assetName)
    }

    private func fetchReleaseDigestFromExpandedAssets(tagName: String, assetName: String) async throws -> String? {
        guard let url = URL(string: "https://github.com/SkyImplied/QuickDoc/releases/expanded_assets/\(tagName)") else {
            return nil
        }
        var request = URLRequest(url: url)
        request.setValue("QuickDoc/\(appVersion)", forHTTPHeaderField: "User-Agent")
        request.setValue("text/html", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode),
              let html = String(data: data, encoding: .utf8) else {
            return nil
        }

        return SoftwareUpdateReleaseParser.extractAssetDigest(fromExpandedAssetsHTML: html, assetName: assetName)
    }

    private func fetchReleaseDigestFromAPI(tagName: String, assetName: String) async throws -> String {
        guard let url = URL(string: "https://api.github.com/repos/SkyImplied/QuickDoc/releases/tags/\(tagName)") else {
            throw SoftwareUpdateError.invalidReleaseResponse
        }
        var request = URLRequest(url: url)
        request.setValue("QuickDoc/\(appVersion)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw SoftwareUpdateError.invalidReleaseResponse
        }
        if SoftwareUpdateReleaseParser.isGitHubRateLimitResponse(httpResponse, data: data) {
            throw SoftwareUpdateError.apiRateLimited
        }
        guard (200..<300).contains(httpResponse.statusCode),
              let payload = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let assets = payload["assets"] as? [[String: Any]] else {
            throw SoftwareUpdateError.invalidReleaseResponse
        }
        let rawDigest = assets.first {
            ($0["name"] as? String)?.caseInsensitiveCompare(assetName) == .orderedSame
        }?["digest"] as? String
        guard let digest = SoftwareUpdateReleaseParser.normalizedDigest(rawDigest) else {
            throw SoftwareUpdateError.missingDigest
        }
        return digest
    }

    private func scheduleSoftwareUpdateInstallation(_ update: PreparedSoftwareUpdate) throws {
        let installedAppURL = Bundle.main.bundleURL.resolvingSymlinksInPath()
        guard !installedAppURL.path.hasPrefix("/Volumes/"),
              !installedAppURL.path.contains("/AppTranslocation/") else {
            throw SoftwareUpdateError.unsupportedInstallLocation
        }

        let scriptURL = update.rootURL.appendingPathComponent("install-update.sh")
        try SoftwareUpdateInstaller.script().write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let arguments = [
            scriptURL.path,
            installedAppURL.path,
            update.appURL.path,
            String(ProcessInfo.processInfo.processIdentifier),
            update.rootURL.path,
            SoftwareUpdateCompletionStore.markerURL.path,
            update.version,
            L("QuickDoc 更新失败"),
            L("自动替换没有完成，旧版本已保留。请在 Finder 中手动替换应用。")
        ]
        let parentURL = installedAppURL.deletingLastPathComponent()
        let installer = Process()

        if FileManager.default.isWritableFile(atPath: parentURL.path) {
            installer.executableURL = URL(fileURLWithPath: "/bin/sh")
            installer.arguments = arguments
        } else {
            let command = (["/bin/sh"] + arguments)
                .map(Self.shellQuoted(_:))
                .joined(separator: " ")
            installer.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            installer.arguments = [
                "-e",
                "do shell script \(Self.appleScriptQuoted(command)) with administrator privileges"
            ]
        }

        do {
            try installer.run()
        } catch {
            throw SoftwareUpdateError.installerLaunchFailed(error.localizedDescription)
        }

        NSApp.terminate(nil)
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try registerLoginItemIfNeeded()
                try unregisterLegacyLaunchAtLoginIfPossible()
            } else {
                try unregisterLoginItemIfNeeded()
                try unregisterServiceIfNeeded(SMAppService.mainApp)
            }
        } catch {
            synchronizeLaunchAtLoginStatus()
            showAlert(title: L("开机自启动设置失败"), message: error.localizedDescription)
        }
    }

    private func migrateLegacyLaunchAtLoginIfNeeded() {
        guard SMAppService.mainApp.status == .enabled else { return }

        do {
            try registerLoginItemIfNeeded()
            try unregisterLegacyLaunchAtLoginIfPossible()
            synchronizeLaunchAtLoginStatus()
        } catch {
            showAlert(title: L("开机自启动升级失败"), message: error.localizedDescription)
        }
    }

    private func registerLoginItemIfNeeded() throws {
        let service = Self.loginItemService
        guard service.status == .notRegistered || service.status == .notFound else { return }
        try service.register()
    }

    private func unregisterLegacyLaunchAtLoginIfPossible() throws {
        guard Self.loginItemService.status == .enabled else { return }
        try unregisterServiceIfNeeded(SMAppService.mainApp)
    }

    private func unregisterLoginItemIfNeeded() throws {
        try unregisterServiceIfNeeded(Self.loginItemService)
    }

    private func unregisterServiceIfNeeded(_ service: SMAppService) throws {
        guard service.status != .notRegistered, service.status != .notFound else { return }
        try service.unregister()
    }

    private func synchronizeLaunchAtLoginStatus() {
        isSynchronizingLaunchAtLogin = true
        launchAtLogin = Self.isLaunchAtLoginEnabled
        isSynchronizingLaunchAtLogin = false
    }

#if SIDEBAR_PREVIEW
    func previewApplyLaunchAtLogin(_ enabled: Bool) {
        isSynchronizingLaunchAtLogin = true
        launchAtLogin = enabled
        isSynchronizingLaunchAtLogin = false
    }
#endif

    private static var loginItemService: SMAppService {
        SMAppService.loginItem(identifier: loginItemIdentifier)
    }

    private static var isLaunchAtLoginEnabled: Bool {
        loginItemService.status == .enabled || SMAppService.mainApp.status == .enabled
    }

    private func observeAppActivation() {
        let observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: NSApp,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshExtensionStatus()
            }
        }

        notificationObservers.append(observer)
    }

    private func restartFinderWorkflow() async -> AlertContent {
        let finderBundleIdentifier = "com.apple.finder"
        let wasRunningBeforeRestart = isApplicationRunning(bundleIdentifier: finderBundleIdentifier)

        let terminateResult = await runProcess(
            executablePath: "/usr/bin/killall",
            arguments: ["Finder"]
        )

        guard terminateResult.exitCode == 0 else {
            return AlertContent(
                title: L("重启 Finder 失败"),
                message: terminateResult.errorDescription ?? LF("Finder 进程结束命令返回了退出码 %ld。", terminateResult.exitCode),
                style: .warning
            )
        }

        if wasRunningBeforeRestart {
            try? await Task.sleep(for: .milliseconds(250))
        }

        let relaunchSucceeded = await waitForFinderToLaunch(bundleIdentifier: finderBundleIdentifier)
        guard relaunchSucceeded else {
            return AlertContent(
                title: L("重启 Finder 失败"),
                message: L("Finder 已退出，但未能自动重新启动，请手动打开访达后重试。"),
                style: .warning
            )
        }

        return AlertContent(
            title: L("重启 Finder 成功"),
            message: L("访达已经重新启动，扩展刷新应已生效。"),
            style: .informational
        )
    }

    private func waitForFinderToLaunch(bundleIdentifier: String) async -> Bool {
        for _ in 0..<40 {
            let isRunning = isApplicationRunning(bundleIdentifier: bundleIdentifier)
            if isRunning {
                return true
            }

            try? await Task.sleep(for: .milliseconds(100))
        }

        return false
    }

    private func isApplicationRunning(bundleIdentifier: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty
    }

    private func runProcess(executablePath: String, arguments: [String]) async -> ProcessResult {
        return await withCheckedContinuation { continuation in
            let process = Process()
            let outputPipe = Pipe()
            let errorPipe = Pipe()

            process.executableURL = URL(fileURLWithPath: executablePath)
            process.arguments = arguments
            process.standardOutput = outputPipe
            process.standardError = errorPipe
            process.terminationHandler = { process in
                let output = readPipe(outputPipe)
                let error = readPipe(errorPipe)
                continuation.resume(returning: ProcessResult(
                    exitCode: process.terminationStatus,
                    output: output,
                    error: error
                ))
            }

            do {
                try process.run()
            } catch {
                continuation.resume(returning: ProcessResult(
                    exitCode: -1,
                    output: "",
                    error: error.localizedDescription
                ))
            }
        }
    }

    private static func normalizedVersion(_ value: String) -> String? {
        var version = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if version.lowercased().hasPrefix("v") {
            version.removeFirst()
        }
        version = String(version.split(separator: "-", maxSplits: 1).first ?? "")

        let components = version.split(separator: ".", omittingEmptySubsequences: false)
        guard !components.isEmpty,
              components.allSatisfy({ Int($0) != nil }) else {
            return nil
        }

        return components.joined(separator: ".")
    }

    private static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        guard let candidate = normalizedVersion(candidate),
              let current = normalizedVersion(current) else {
            return candidate.compare(current, options: .numeric) == .orderedDescending
        }

        var candidateComponents = candidate.split(separator: ".").compactMap { Int($0) }
        var currentComponents = current.split(separator: ".").compactMap { Int($0) }
        let componentCount = max(candidateComponents.count, currentComponents.count)

        candidateComponents.append(contentsOf: repeatElement(0, count: componentCount - candidateComponents.count))
        currentComponents.append(contentsOf: repeatElement(0, count: componentCount - currentComponents.count))

        for index in 0..<componentCount where candidateComponents[index] != currentComponents[index] {
            return candidateComponents[index] > currentComponents[index]
        }

        return false
    }

    private static func shellQuoted(_ value: String) -> String {
        "'\(value.replacingOccurrences(of: "'", with: "'\"'\"'"))'"
    }

    private static func appleScriptQuoted(_ value: String) -> String {
        let escapedValue = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escapedValue)\""
    }

    private func presentUpdateWindow(_ phase: SoftwareUpdatePanelPhase) {
        let controller = updateWindowController ?? SoftwareUpdateWindowController()
        updateWindowController = controller
        controller.show(
            phase: phase,
            onCancel: { [weak self] in self?.cancelSoftwareUpdateDownload() },
            onInstall: { [weak self] in self?.installDownloadedSoftwareUpdate() },
            onRetry: { [weak self] in self?.retrySoftwareUpdateDownload() },
            onUserClose: { [weak self] in self?.userClosedUpdateWindow() }
        )
    }

    private func userClosedUpdateWindow() {
        guard !updateCloseHandled else { return }
        updateCloseHandled = true
        if case .preparing = softwareUpdateState {
            return
        }
        activeUpdateTransfer?.cancel()
        activeUpdateTransfer = nil
        discardPreparedSoftwareUpdate()
        softwareUpdateState = .idle
        updateWindowController = nil
    }

    private func closeUpdateWindow() {
        updateCloseHandled = true
        updateWindowController?.dismiss()
        updateWindowController = nil
    }

    private func discardPreparedSoftwareUpdate() {
        if let preparedSoftwareUpdate {
            try? FileManager.default.removeItem(at: preparedSoftwareUpdate.rootURL)
        }
        preparedSoftwareUpdate = nil
    }

    private func normalizeExtension(_ value: String) -> String {
        var normalized = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while normalized.hasPrefix(".") {
            normalized.removeFirst()
        }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789_-+")
        normalized = String(normalized.unicodeScalars.filter { allowed.contains($0) })
        return String(normalized.prefix(24))
    }

    private func normalizeTemplateDisplayName(_ value: String) -> String {
        var normalized = value.trimmingCharacters(in: .whitespacesAndNewlines)
        normalized = normalized
            .replacingOccurrences(of: "/", with: " ")
            .replacingOccurrences(of: ":", with: " ")
        while normalized.contains("  ") {
            normalized = normalized.replacingOccurrences(of: "  ", with: " ")
        }
        return String(normalized.prefix(80))
    }

    private func writeSharedSettings() {
        let payload: [String: Any] = [
            Self.enabledFileTypesKey: Array(enabledFileTypes),
            Self.customExtensionsKey: customExtensions,
            Self.customTemplatesKey: customTemplates.map(\.plistRepresentation),
            Self.menuOrderKey: menuOrder,
            Self.terminalDirectEnabledKey: terminalDirectEnabled,
            Self.selectedTerminalAppPathKey: selectedTerminalAppPath,
            Self.pathCopyEnabledKey: pathCopyEnabled,
            Self.quickActionsEnabledKey: quickActionsEnabled,
            Self.quickActionsExpandedKey: quickActionsExpanded,
            Self.copyActionEnabledKey: copyActionEnabled,
            Self.pasteActionEnabledKey: pasteActionEnabled,
            Self.cutActionEnabledKey: cutActionEnabled,
            Self.permanentDeleteEnabledKey: permanentDeleteEnabled,
            Self.externalVolumeContextMenuEnabledKey: externalVolumeContextMenuEnabled,
            Self.contextMenuIconsEnabledKey: contextMenuIconsEnabled,
            Self.simplifiedMenuNamesKey: simplifiedMenuNames,
            Self.openWithAppsEnabledKey: openWithAppsEnabled,
            Self.openWithAppsKey: openWithApps.map(\.plistRepresentation)
        ]

        do {
            let directory = Self.sharedSettingsURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try PropertyListSerialization.data(fromPropertyList: payload, format: .xml, options: 0)
            try data.write(to: Self.sharedSettingsURL, options: .atomic)
            Self.postSettingsDidChange()
        } catch {
            NSLog("QuickDoc shared settings write failed: \(error.localizedDescription)")
        }
    }

    private static func readSharedSettings() -> (
        enabledFileTypes: [String]?,
        customExtensions: [String]?,
        customTemplates: [CustomTemplate]?,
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
        openWithApps: [OpenWithApplication]?
    ) {
        guard let data = try? Data(contentsOf: sharedSettingsURL),
              let payload = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return (nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil)
        }

        return (
            payload[enabledFileTypesKey] as? [String],
            payload[customExtensionsKey] as? [String],
            decodeCustomTemplates(payload[customTemplatesKey]),
            payload[menuOrderKey] as? [String],
            payload[terminalDirectEnabledKey] as? Bool,
            payload[selectedTerminalAppPathKey] as? String,
            payload[pathCopyEnabledKey] as? Bool,
            payload[quickActionsEnabledKey] as? Bool,
            payload[quickActionsExpandedKey] as? Bool,
            payload[copyActionEnabledKey] as? Bool,
            payload[pasteActionEnabledKey] as? Bool,
            payload[cutActionEnabledKey] as? Bool,
            payload[permanentDeleteEnabledKey] as? Bool,
            payload[externalVolumeContextMenuEnabledKey] as? Bool,
            payload[contextMenuIconsEnabledKey] as? Bool,
            payload[simplifiedMenuNamesKey] as? Bool,
            payload[openWithAppsEnabledKey] as? Bool,
            payload[openWithAppsKey].map(decodeOpenWithApps)
        )
    }

    private static func postSettingsDidChange() {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(settingsDidChangeNotification),
            nil,
            nil,
            true
        )
    }

    private static var sharedSettingsURL: URL {
        URL(fileURLWithPath: "/Users/\(NSUserName())")
            .appendingPathComponent("Library/Application Support/QuickDoc/settings.plist")
    }

    private static var customTemplatesDirectory: URL {
        sharedSettingsURL
            .deletingLastPathComponent()
            .appendingPathComponent("Templates", isDirectory: true)
    }

    private static var openWithAppIconsDirectory: URL {
        sharedSettingsURL
            .deletingLastPathComponent()
            .appendingPathComponent("OpenWithAppIcons", isDirectory: true)
    }

    private static func openWithAppIconURL(fileName: String) -> URL {
        openWithAppIconsDirectory.appendingPathComponent(fileName)
    }

    private static func applicationDisplayName(for url: URL, bundle: Bundle?) -> String {
        let localizedFileName = FileManager.default.displayName(atPath: url.path)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !localizedFileName.isEmpty {
            if localizedFileName.lowercased().hasSuffix(".app") {
                return String(localizedFileName.dropLast(4))
            }
            return localizedFileName
        }

        return bundle?.localizedInfoDictionary?["CFBundleDisplayName"] as? String
            ?? bundle?.infoDictionary?["CFBundleDisplayName"] as? String
            ?? bundle?.localizedInfoDictionary?["CFBundleName"] as? String
            ?? bundle?.infoDictionary?["CFBundleName"] as? String
            ?? url.deletingPathExtension().lastPathComponent
    }

    private static func persistOpenWithAppIcon(for appURL: URL, id: String) -> String? {
        let sourceIcon = NSWorkspace.shared.icon(forFile: appURL.path)
        let pixelSize = 64
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelSize,
            pixelsHigh: pixelSize,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        bitmap.size = NSSize(width: pixelSize, height: pixelSize)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGraphicsContext.current?.imageInterpolation = .high
        sourceIcon.draw(
            in: NSRect(x: 0, y: 0, width: pixelSize, height: pixelSize),
            from: .zero,
            operation: .sourceOver,
            fraction: 1
        )
        NSGraphicsContext.restoreGraphicsState()

        guard let pngData = bitmap.representation(using: .png, properties: [:]) else {
            return nil
        }

        let fileName = "\(id).png"
        do {
            try FileManager.default.createDirectory(at: openWithAppIconsDirectory, withIntermediateDirectories: true)
            try pngData.write(to: openWithAppIconURL(fileName: fileName), options: .atomic)
            return fileName
        } catch {
            NSLog("QuickDoc open-with icon write failed: \(error.localizedDescription)")
            return nil
        }
    }

    private static func decodeOpenWithApps(_ value: Any?) -> [OpenWithApplication] {
        guard let rawApps = value as? [[String: Any]] else { return [] }
        return rawApps.compactMap(OpenWithApplication.init(plist:))
    }

    private static func normalizedOpenWithApps(_ apps: [OpenWithApplication]) -> [OpenWithApplication] {
        var seenIDs: Set<String> = []
        var seenPaths: Set<String> = []

        return apps.filter { app in
            seenIDs.insert(app.id).inserted && seenPaths.insert(app.applicationPath).inserted
        }
    }

    private static func preparedOpenWithApps(_ apps: [OpenWithApplication]) -> [OpenWithApplication] {
        apps.map { app in
            var updated = app
            if let iconFileName = updated.iconFileName,
               FileManager.default.fileExists(atPath: openWithAppIconURL(fileName: iconFileName).path) {
                return updated
            }
            let appURL: URL?
            if FileManager.default.fileExists(atPath: updated.applicationPath) {
                appURL = URL(fileURLWithPath: updated.applicationPath, isDirectory: true)
            } else if let bundleIdentifier = updated.bundleIdentifier {
                appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
            } else {
                appURL = nil
            }
            if let appURL {
                updated.iconFileName = persistOpenWithAppIcon(for: appURL, id: updated.id)
            }
            return updated
        }
    }

    private static func templateURL(for template: CustomTemplate) -> URL {
        customTemplatesDirectory.appendingPathComponent(template.storedFileName)
    }

    private static let customMenuIDPrefix = "custom."

    private static var defaultMenuOrder: [String] {
        quickDocFileTypes.map(\.id)
    }

    private static func customMenuID(for fileExtension: String) -> String {
        "\(customMenuIDPrefix)\(fileExtension)"
    }

    private static func normalizedMenuOrder(_ order: [String], customExtensions: [String]) -> [String] {
        let allIDs = defaultMenuOrder + customExtensions.map(customMenuID(for:))
        var seen: Set<String> = []
        var normalized: [String] = []

        for id in order where allIDs.contains(id) && !seen.contains(id) {
            normalized.append(id)
            seen.insert(id)
        }

        for id in allIDs where !seen.contains(id) {
            normalized.append(id)
        }

        return normalized
    }

    private static func decodeCustomTemplates(_ value: Any?) -> [CustomTemplate] {
        guard let rawTemplates = value as? [[String: Any]] else { return [] }
        return rawTemplates.compactMap(CustomTemplate.init(plist:))
    }

    private static func normalizedCustomTemplates(_ templates: [CustomTemplate], customExtensions: [String]) -> [CustomTemplate] {
        let supportedIDs = Set(quickDocFileTypes.compactMap { type in
            type.pathExtension == nil ? nil : type.id
        } + customExtensions.map(customMenuID(for:)))

        var seenIDs: Set<String> = []
        return templates.filter { template in
            guard supportedIDs.contains(template.fileTypeID),
                  !template.id.isEmpty,
                  !template.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !template.storedFileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !seenIDs.contains(template.id) else {
                return false
            }
            seenIDs.insert(template.id)
            return true
        }
    }

    private func reconcileMenuOrder() {
        let normalized = Self.normalizedMenuOrder(menuOrder, customExtensions: customExtensions)
        if normalized != menuOrder {
            menuOrder = normalized
        }
    }

    private func menuItem(for id: String) -> MenuPreviewItem? {
        if let builtIn = quickDocFileTypes.first(where: { $0.id == id }) {
            return MenuPreviewItem(
                id: id,
                title: simplifiedMenuNames ? builtIn.shortMenuTitle : builtIn.menuTitle,
                templateCount: customTemplates.filter {
                    $0.fileTypeID == id && $0.isVisibleInContextMenu && customTemplateFileExists($0)
                }.count
            )
        }

        guard id.hasPrefix(Self.customMenuIDPrefix) else { return nil }
        let fileExtension = String(id.dropFirst(Self.customMenuIDPrefix.count))
        guard customExtensions.contains(fileExtension) else { return nil }
        return MenuPreviewItem(
            id: id,
            title: simplifiedMenuNames ? fileExtension.uppercased() : LF("新建 %@ 文件", fileExtension.uppercased()),
            templateCount: customTemplates.filter {
                $0.fileTypeID == id && $0.isVisibleInContextMenu && customTemplateFileExists($0)
            }.count
        )
    }

    private func showAlert(_ content: AlertContent) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = content.title
        alert.informativeText = content.message
        alert.alertStyle = content.style
        alert.runModal()
    }

    private func showAlert(title: String, message: String) {
        showAlert(AlertContent(title: title, message: message, style: .informational))
    }
}
