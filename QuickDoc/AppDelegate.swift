import Cocoa
import Carbon
import FinderSync
import os
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

@MainActor
private final class PersistentMenuToggleView: NSView {
    private let title: String
    private let symbolName: String?
    private var isOn: Bool
    private var isEnabled: Bool
    private var isHovered = false
    private let onToggle: (Bool) -> Void

    private static let rowHeight: CGFloat = 22
    private static let horizontalHighlightInset: CGFloat = 5
    private static let highlightCornerRadius: CGFloat = 4.5
    private static let checkmarkX: CGFloat = 12
    private static let checkmarkWidth: CGFloat = 12
    private static let iconGap: CGFloat = 6
    private static let iconWidth: CGFloat = 15
    private static let textGapAfterIcon: CGFloat = 6
    private static let textGapWithoutIcon: CGFloat = 7
    private static let trailingPadding: CGFloat = 18
    private static let minimumWidth: CGFloat = 190

    static func requiredWidth(for title: String, hasIcon: Bool) -> CGFloat {
        let font = NSFont.menuFont(ofSize: 0)
        let textWidth = ceil((title as NSString).size(withAttributes: [.font: font]).width)
        let leadingOffset: CGFloat = hasIcon
            ? checkmarkX + checkmarkWidth + iconGap + iconWidth + textGapAfterIcon
            : checkmarkX + checkmarkWidth + textGapWithoutIcon
        return max(minimumWidth, leadingOffset + textWidth + trailingPadding)
    }

    init(
        title: String,
        symbolName: String? = nil,
        isOn: Bool,
        isEnabled: Bool = true,
        width: CGFloat,
        onToggle: @escaping (Bool) -> Void
    ) {
        self.title = title
        self.symbolName = symbolName
        self.isOn = isOn
        self.isEnabled = isEnabled
        self.onToggle = onToggle
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: Self.rowHeight))
        autoresizingMask = [.width]
        updateAccessibility()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setEnabled(_ enabled: Bool) {
        guard isEnabled != enabled else { return }
        isEnabled = enabled
        if !enabled {
            isHovered = false
        }
        updateAccessibility()
        needsDisplay = true
    }

    override var acceptsFirstResponder: Bool {
        false
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas {
            removeTrackingArea(area)
        }
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil, isHovered {
            isHovered = false
            needsDisplay = true
        }
    }

    override func mouseEntered(with event: NSEvent) {
        guard isEnabled else { return }
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        guard isHovered else { return }
        isHovered = false
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        guard let window else {
            toggleValue()
            return
        }

        var inside = bounds.contains(convert(event.locationInWindow, from: nil))
        if isHovered != inside {
            isHovered = inside
            needsDisplay = true
        }

        window.trackEvents(
            matching: [.leftMouseDragged, .leftMouseUp],
            timeout: NSEvent.foreverDuration,
            mode: .eventTracking
        ) { [weak self] trackedEvent, stop in
            guard let self, let trackedEvent else {
                stop.pointee = true
                return
            }

            let location = self.convert(trackedEvent.locationInWindow, from: nil)
            inside = self.bounds.contains(location)
            if self.isHovered != inside {
                self.isHovered = inside
                self.needsDisplay = true
            }

            if trackedEvent.type == .leftMouseUp {
                stop.pointee = true
                if inside {
                    self.toggleValue()
                }
            }
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard isEnabled else { return }
        let location = convert(event.locationInWindow, from: nil)
        if bounds.contains(location) {
            toggleValue()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let highlighted = isEnabled && (isHovered || (enclosingMenuItem?.isHighlighted ?? false))
        if highlighted {
            let highlightRect = bounds.insetBy(dx: Self.horizontalHighlightInset, dy: 0)
            let path = NSBezierPath(
                roundedRect: highlightRect,
                xRadius: Self.highlightCornerRadius,
                yRadius: Self.highlightCornerRadius
            )
            NSColor.selectedContentBackgroundColor.setFill()
            path.fill()
        }

        let foregroundColor: NSColor
        if !isEnabled {
            foregroundColor = .tertiaryLabelColor
        } else if highlighted {
            foregroundColor = .selectedMenuItemTextColor
        } else {
            foregroundColor = .labelColor
        }

        if isOn {
            let checkConfig = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .semibold)
                .applying(NSImage.SymbolConfiguration(paletteColors: [foregroundColor]))
            if let checkImage = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
                .withSymbolConfiguration(checkConfig) {
                let imageSize = checkImage.size
                let checkRect = NSRect(
                    x: Self.checkmarkX + (Self.checkmarkWidth - imageSize.width) / 2,
                    y: (bounds.height - imageSize.height) / 2,
                    width: imageSize.width,
                    height: imageSize.height
                )
                checkImage.draw(in: checkRect)
            }
        }

        var textX = Self.checkmarkX + Self.checkmarkWidth + Self.textGapWithoutIcon
        if let symbolName {
            let iconConfig = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .regular)
                .applying(NSImage.SymbolConfiguration(paletteColors: [foregroundColor]))
            if let iconImage = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
                .withSymbolConfiguration(iconConfig) {
                let imageSize = iconImage.size
                let iconOriginX = Self.checkmarkX + Self.checkmarkWidth + Self.iconGap
                let iconRect = NSRect(
                    x: iconOriginX + (Self.iconWidth - imageSize.width) / 2,
                    y: (bounds.height - imageSize.height) / 2,
                    width: imageSize.width,
                    height: imageSize.height
                )
                iconImage.draw(in: iconRect)
            }
            textX = Self.checkmarkX + Self.checkmarkWidth + Self.iconGap + Self.iconWidth + Self.textGapAfterIcon
        }

        let font = NSFont.menuFont(ofSize: 0)
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: foregroundColor,
            .paragraphStyle: paragraphStyle
        ]
        let textSize = (title as NSString).size(withAttributes: attributes)
        let textRect = NSRect(
            x: textX,
            y: floor((bounds.height - textSize.height) / 2) + 0.5,
            width: max(0, bounds.width - textX - Self.trailingPadding),
            height: ceil(textSize.height)
        )
        (title as NSString).draw(in: textRect, withAttributes: attributes)
    }

    private func toggleValue() {
        isOn.toggle()
        updateAccessibility()
        needsDisplay = true
        onToggle(isOn)
    }

    private func updateAccessibility() {
        setAccessibilityElement(true)
        setAccessibilityRole(.checkBox)
        setAccessibilityLabel(title)
        setAccessibilityEnabled(isEnabled)
        setAccessibilityValue(isOn ? 1 : 0)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let logger = Logger(subsystem: "com.skyimplied.QuickDoc", category: "AppDelegate")
    private let settingsModel = QuickDocSettingsModel()
    private var window: NSWindow?
    private var statusItem: NSStatusItem?
    private var statusMenu: NSMenu?
    private static let terminalPathQueryKey = "path"
    private static let loginLaunchHost = "launch-at-login"
    private static let permanentDeleteHost = "permanent-delete"
    private static let permanentDeleteRequestQueryKey = "request"
    private static let finderErrorHost = "finder-error"
    private static let finderErrorMessageQueryKey = "message"
    private static let finderNoticeHost = "finder-notice"
    private static let finderNoticeActionQueryKey = "action"
    private static let openEfficiencyActionValue = "open-efficiency"
    private static let openWithHost = "open-with"
    private static let openWithRequestQueryKey = "request"
    private static let suppressInitialWindowEnvironmentKey = "QUICKDOC_SUPPRESS_INITIAL_WINDOW"
    private var initialWindowWorkItem: DispatchWorkItem?
    private var shouldSuppressInitialWindow = ProcessInfo.processInfo.environment[suppressInitialWindowEnvironmentKey] == "1"
    private var isHandlingPermanentDeleteRequest = false
    private var isSuppressingDockForPermanentDeleteLaunch = false
    private lazy var cachedStatusBarImage: NSImage? = {
        guard let url = Bundle.main.url(forResource: "菜单栏", withExtension: "png"),
              let image = NSImage(contentsOf: url) else {
            return nil
        }
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        return image
    }()

    override init() {
        super.init()
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleGetURLEvent(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let isLaunchingForPermanentDelete = isHandlingPermanentDeleteRequest || Self.hasPendingPermanentDeleteRequests
        if isLaunchingForPermanentDelete || Self.hasPendingOpenWithRequests {
            shouldSuppressInitialWindow = true
            if isLaunchingForPermanentDelete {
                isHandlingPermanentDeleteRequest = true
            }
            isSuppressingDockForPermanentDeleteLaunch = true
        }

        settingsModel.onDisplayModeDidChange = { [weak self] mode in
            guard let self else { return }
            self.applyDisplayMode(mode, suppressDock: self.isSuppressingDockForPermanentDeleteLaunch)
        }
        settingsModel.onAppearanceModeDidChange = { [weak self] mode in
            self?.applyAppearanceMode(mode)
        }
        applyAppearanceMode(settingsModel.appearanceMode)
        applyDisplayMode(settingsModel.displayMode, suppressDock: isSuppressingDockForPermanentDeleteLaunch)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(refreshLocalizedStatusItem),
            name: .quickDocLanguageDidChange,
            object: nil
        )
        if let completedUpdateVersion = SoftwareUpdateCompletionStore.consumeVersion() {
            showMainWindow()
            DispatchQueue.main.async { [weak self] in
                self?.presentCompletedUpdateAlert(version: completedUpdateVersion)
            }
        } else if shouldSuppressInitialWindow {
            logger.info("Suppressed initial window for silent login launch")
        } else {
            scheduleInitialWindowPresentation()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !isHandlingPermanentDeleteRequest,
              !Self.hasPendingPermanentDeleteRequests else {
            logger.info("Suppressed settings window while handling permanent deletion")
            return false
        }

        if !flag {
            showMainWindow()
        }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        urls.forEach(handleIncomingURL(_:))
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        true
    }

    func windowWillClose(_ notification: Notification) {
        guard let closingWindow = notification.object as? NSWindow,
              closingWindow === window else {
            return
        }

        // The settings UI contains many material-backed views. Release the
        // hosting tree while the app continues running in the background.
        closingWindow.contentView = nil
        closingWindow.delegate = nil
        window = nil
    }

    private func showMainWindow(selecting page: SettingsPage? = nil) {
        cancelInitialWindowPresentation()
        shouldSuppressInitialWindow = false
        if let page {
            settingsModel.requestedSettingsPage = page
        }

        if window == nil {
            window = makeMainWindow()
        }

        applyDisplayMode(settingsModel.displayMode)

        guard let window else { return }
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }

        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
    }

    private func makeMainWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: QuickDocWindowMetrics.defaultContentSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "QuickDoc"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = false
        window.contentMinSize = QuickDocWindowMetrics.minimumContentSize
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("QuickDocSettings")
        window.contentView = NSHostingView(rootView: QuickDocSettingsView(model: settingsModel))
        return window
    }

    private func applyDisplayMode(_ mode: QuickDocDisplayMode, suppressDock: Bool = false) {
        updateStatusItemVisibility(for: mode)

        let targetPolicy: NSApplication.ActivationPolicy = suppressDock ? .accessory : mode.activationPolicy
        if NSApp.activationPolicy() != targetPolicy {
            NSApp.setActivationPolicy(targetPolicy)
        }
    }

    private func applyAppearanceMode(_ mode: QuickDocAppearanceMode) {
        NSApp.appearance = mode.appearance
        window?.appearance = mode.appearance
    }

    private func updateStatusItemVisibility(for mode: QuickDocDisplayMode) {
        if mode.showsStatusItem {
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
                statusItem = item
                configureStatusItem(item)
            } else {
                refreshStatusItemAppearance()
            }
        } else if let statusItem {
            statusItem.menu = nil
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
            self.statusMenu = nil
        }
    }

    private func configureStatusItem(_ item: NSStatusItem) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        statusMenu = menu
        item.menu = menu

        guard let button = item.button else { return }
        button.toolTip = L("QuickDoc 正在运行")
        refreshStatusItemAppearance()
    }

    @objc
    private func refreshLocalizedStatusItem() {
        statusItem?.button?.toolTip = L("QuickDoc 正在运行")
    }

    private func refreshStatusItemAppearance() {
        guard let button = statusItem?.button else { return }
        button.title = ""
        button.imagePosition = .imageOnly
        button.image = statusBarImage()
    }

    private func statusBarImage() -> NSImage? {
        cachedStatusBarImage
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === statusMenu else { return }
        populateStatusMenu(menu)
    }

    private func populateStatusMenu(_ menu: NSMenu) {
        settingsModel.refreshExtensionStatus()
        menu.removeAllItems()

        // 1. Extension status indicator at top
        if settingsModel.extensionStatus.isConfirmed {
            let statusHeader = NSMenuItem(title: L("访达扩展已启用"), action: nil, keyEquivalent: "")
            statusHeader.isEnabled = false
            statusHeader.image = menuSymbolImage("checkmark.circle.fill", tint: .systemGreen)
            menu.addItem(statusHeader)
        } else {
            let statusHeader = NSMenuItem(
                title: L("访达扩展未启用，点击开启"),
                action: #selector(openExtensionSettingsFromMenu(_:)),
                keyEquivalent: ""
            )
            statusHeader.target = self
            statusHeader.image = menuSymbolImage("exclamationmark.circle.fill", tint: .systemOrange)
            menu.addItem(statusHeader)
        }

        menu.addItem(.separator())

        // 2. Primary entry
        let openSettingsItem = NSMenuItem(title: L("打开设置"), action: #selector(openSettingsFromMenu(_:)), keyEquivalent: ",")
        openSettingsItem.target = self
        openSettingsItem.image = menuSymbolImage("gearshape")
        menu.addItem(openSettingsItem)

        menu.addItem(.separator())

        // 3. Level-2 configuration submenus
        menu.addItem(makeDisplayModeMenuItem())
        menu.addItem(makeAppearanceModeMenuItem())
        menu.addItem(makeFileTypesMenuItem())
        menu.addItem(makeContextMenuFeaturesItem())

        menu.addItem(.separator())

        // 4. Level-1 one-shot startup toggles
        let launchAtLoginItem = NSMenuItem(title: L("开机自启动"), action: #selector(toggleLaunchAtLogin(_:)), keyEquivalent: "")
        launchAtLoginItem.target = self
        launchAtLoginItem.state = settingsModel.launchAtLogin ? .on : .off
        launchAtLoginItem.image = menuSymbolImage("power")
        menu.addItem(launchAtLoginItem)

        let silentLaunchAtLoginItem = NSMenuItem(title: L("静默启动"), action: #selector(toggleSilentLaunchAtLogin(_:)), keyEquivalent: "")
        silentLaunchAtLoginItem.target = self
        silentLaunchAtLoginItem.state = settingsModel.silentLaunchAtLogin ? .on : .off
        silentLaunchAtLoginItem.isEnabled = settingsModel.launchAtLogin
        silentLaunchAtLoginItem.image = menuSymbolImage("moon.fill")
        menu.addItem(silentLaunchAtLoginItem)

        menu.addItem(.separator())

        // 5. Maintenance & updates
        let finderItem = NSMenuItem(
            title: settingsModel.isRestartingFinder ? L("正在重启访达...") : L("重启访达"),
            action: #selector(restartFinderFromMenu(_:)),
            keyEquivalent: ""
        )
        finderItem.target = self
        finderItem.isEnabled = !settingsModel.isRestartingFinder
        finderItem.image = menuSymbolImage("arrow.clockwise")
        menu.addItem(finderItem)

        let extensionItem = NSMenuItem(title: L("打开扩展设置"), action: #selector(openExtensionSettingsFromMenu(_:)), keyEquivalent: "")
        extensionItem.target = self
        extensionItem.image = menuSymbolImage("puzzlepiece.extension")
        menu.addItem(extensionItem)

        menu.addItem(makeSoftwareUpdateMenuItem())

        menu.addItem(.separator())

        // 6. Quit
        let quitItem = NSMenuItem(title: L("退出 QuickDoc"), action: #selector(quitApplication(_:)), keyEquivalent: "q")
        quitItem.target = self
        quitItem.image = menuSymbolImage("power.circle")
        menu.addItem(quitItem)
    }

    private func makeDisplayModeMenuItem() -> NSMenuItem {
        let displayModeItem = NSMenuItem(title: L("显示方式"), action: nil, keyEquivalent: "")
        displayModeItem.image = menuSymbolImage("macwindow")
        let displayModeMenu = NSMenu()
        for mode in QuickDocDisplayMode.allCases {
            let item = NSMenuItem(title: mode.title, action: #selector(selectDisplayModeFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = settingsModel.displayMode == mode ? .on : .off
            displayModeMenu.addItem(item)
        }
        displayModeItem.submenu = displayModeMenu
        return displayModeItem
    }

    private func makeAppearanceModeMenuItem() -> NSMenuItem {
        let appearanceItem = NSMenuItem(title: L("外观"), action: nil, keyEquivalent: "")
        appearanceItem.image = menuSymbolImage(settingsModel.appearanceMode.systemImage)
        let appearanceMenu = NSMenu()
        for mode in QuickDocAppearanceMode.allCases {
            let item = NSMenuItem(title: mode.title, action: #selector(selectAppearanceModeFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = settingsModel.appearanceMode == mode ? .on : .off
            item.image = menuSymbolImage(mode.systemImage)
            appearanceMenu.addItem(item)
        }
        appearanceItem.submenu = appearanceMenu
        return appearanceItem
    }

    private func makeFileTypesMenuItem() -> NSMenuItem {
        let fileTypesItem = NSMenuItem(title: L("新建文件类型"), action: nil, keyEquivalent: "")
        fileTypesItem.image = menuSymbolImage("doc.badge.plus")

        let fileTypesMenu = NSMenu()
        let orderedTypes = settingsModel.orderedBuiltInFileTypes
        let customCount = settingsModel.customExtensions.count
        let manageTitle = customCount > 0
            ? LF("自定义类型与模板（%ld）...", customCount)
            : L("自定义类型与模板...")

        let submenuWidth = (orderedTypes.map(\.title) + [manageTitle])
            .map { PersistentMenuToggleView.requiredWidth(for: $0, hasIcon: false) }
            .max() ?? 200

        for type in orderedTypes {
            fileTypesMenu.addItem(persistentToggleMenuItem(
                title: type.title,
                isOn: settingsModel.enabledFileTypes.contains(type.id),
                width: submenuWidth
            ) { [weak self] enabled in
                self?.settingsModel.setFileType(type.id, enabled: enabled)
            })
        }

        fileTypesMenu.addItem(.separator())
        let manageItem = NSMenuItem(title: manageTitle, action: #selector(openFileTypesSettingsFromMenu(_:)), keyEquivalent: "")
        manageItem.target = self
        manageItem.image = menuSymbolImage("slider.horizontal.3")
        fileTypesMenu.addItem(manageItem)

        fileTypesItem.submenu = fileTypesMenu
        return fileTypesItem
    }

    private func makeContextMenuFeaturesItem() -> NSMenuItem {
        let contextMenuItem = NSMenuItem(title: L("右键菜单"), action: nil, keyEquivalent: "")
        contextMenuItem.image = menuSymbolImage("cursorarrow.click.2")

        let submenu = NSMenu()
        let titles = [
            L("终端直达"),
            L("使用其他应用打开"),
            L("路径复制"),
            L("快捷操作"),
            L("展开快捷操作"),
            L("右键菜单显示图标"),
            L("简化菜单名称")
        ]
        let submenuWidth = titles
            .map { PersistentMenuToggleView.requiredWidth(for: $0, hasIcon: true) }
            .max() ?? 210

        submenu.addItem(persistentToggleMenuItem(
            title: L("终端直达"),
            symbolName: "terminal",
            isOn: settingsModel.terminalDirectEnabled,
            width: submenuWidth
        ) { [weak self] enabled in
            self?.settingsModel.terminalDirectEnabled = enabled
        })

        submenu.addItem(persistentToggleMenuItem(
            title: L("使用其他应用打开"),
            symbolName: "arrow.up.forward.app",
            isOn: settingsModel.openWithAppsEnabled,
            width: submenuWidth
        ) { [weak self] enabled in
            self?.settingsModel.openWithAppsEnabled = enabled
        })

        submenu.addItem(persistentToggleMenuItem(
            title: L("路径复制"),
            symbolName: "doc.on.doc",
            isOn: settingsModel.pathCopyEnabled,
            width: submenuWidth
        ) { [weak self] enabled in
            self?.settingsModel.pathCopyEnabled = enabled
        })

        weak var expandQuickActionsView: PersistentMenuToggleView?
        submenu.addItem(persistentToggleMenuItem(
            title: L("快捷操作"),
            symbolName: "wrench.and.screwdriver",
            isOn: settingsModel.quickActionsEnabled,
            width: submenuWidth
        ) { [weak self] enabled in
            self?.settingsModel.quickActionsEnabled = enabled
            expandQuickActionsView?.setEnabled(enabled)
        })

        let expandItem = persistentToggleMenuItem(
            title: L("展开快捷操作"),
            symbolName: "list.bullet",
            isOn: settingsModel.quickActionsExpanded,
            isEnabled: settingsModel.quickActionsEnabled,
            width: submenuWidth
        ) { [weak self] enabled in
            self?.settingsModel.quickActionsExpanded = enabled
        }
        expandQuickActionsView = expandItem.view as? PersistentMenuToggleView
        submenu.addItem(expandItem)

        submenu.addItem(.separator())

        submenu.addItem(persistentToggleMenuItem(
            title: L("右键菜单显示图标"),
            symbolName: "square.grid.2x2",
            isOn: settingsModel.contextMenuIconsEnabled,
            width: submenuWidth
        ) { [weak self] enabled in
            self?.settingsModel.contextMenuIconsEnabled = enabled
        })

        submenu.addItem(persistentToggleMenuItem(
            title: L("简化菜单名称"),
            symbolName: "textformat.abc",
            isOn: settingsModel.simplifiedMenuNames,
            width: submenuWidth
        ) { [weak self] enabled in
            self?.settingsModel.simplifiedMenuNames = enabled
        })

        contextMenuItem.submenu = submenu
        return contextMenuItem
    }

    private func makeSoftwareUpdateMenuItem() -> NSMenuItem {
        let title: String
        let symbolName: String
        switch settingsModel.softwareUpdateState {
        case .idle, .failed:
            title = L("检查更新")
            symbolName = "arrow.down.circle"
        case .checking:
            title = L("正在检查")
            symbolName = "arrow.down.circle"
        case .downloading(let version), .verifying(let version):
            title = LF("正在下载更新 v%@...", version)
            symbolName = "arrow.down.circle"
        case .ready(let version):
            title = LF("安装更新 v%@...", version)
            symbolName = "arrow.down.circle.fill"
        case .preparing:
            title = L("正在安装")
            symbolName = "arrow.down.circle.fill"
        }

        let item = NSMenuItem(title: title, action: #selector(checkForUpdatesFromMenu(_:)), keyEquivalent: "")
        item.target = self
        item.image = menuSymbolImage(symbolName)
        return item
    }

    private func menuSymbolImage(_ name: String, tint: NSColor? = nil) -> NSImage? {
        if let tint {
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
                .applying(NSImage.SymbolConfiguration(paletteColors: [tint]))
            let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(config)
            image?.isTemplate = false
            return image
        }

        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        image?.isTemplate = true
        return image
    }

    private func persistentToggleMenuItem(
        title: String,
        symbolName: String? = nil,
        isOn: Bool,
        isEnabled: Bool = true,
        width: CGFloat,
        onToggle: @escaping (Bool) -> Void
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.view = PersistentMenuToggleView(
            title: title,
            symbolName: symbolName,
            isOn: isOn,
            isEnabled: isEnabled,
            width: width,
            onToggle: onToggle
        )
        return item
    }

    @objc
    private func openSettingsFromMenu(_ sender: Any?) {
        showMainWindow()
    }

    @objc
    private func openFileTypesSettingsFromMenu(_ sender: Any?) {
        showMainWindow(selecting: .fileTypes)
    }

    @objc
    private func selectDisplayModeFromMenu(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let mode = QuickDocDisplayMode(rawValue: rawValue) else {
            return
        }

        settingsModel.requestDisplayModeChange(mode)
    }

    @objc
    private func selectAppearanceModeFromMenu(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let mode = QuickDocAppearanceMode(rawValue: rawValue) else {
            return
        }

        settingsModel.setAppearanceMode(mode)
    }

    @objc
    private func toggleLaunchAtLogin(_ sender: Any?) {
        settingsModel.launchAtLogin.toggle()
    }

    @objc
    private func toggleSilentLaunchAtLogin(_ sender: Any?) {
        settingsModel.silentLaunchAtLogin.toggle()
    }

    @objc
    private func restartFinderFromMenu(_ sender: Any?) {
        settingsModel.restartFinder()
    }

    @objc
    private func openExtensionSettingsFromMenu(_ sender: Any?) {
        settingsModel.openExtensionSettings()
    }

    @objc
    private func checkForUpdatesFromMenu(_ sender: Any?) {
        settingsModel.checkForSoftwareUpdate()
    }

    @objc
    private func quitApplication(_ sender: Any?) {
        NSApp.terminate(nil)
    }

    private func handleIncomingURL(_ url: URL) {
        guard url.scheme == "quickdoc" else {
            logger.error("Ignored unsupported URL: \(url.absoluteString, privacy: .public)")
            return
        }

        if url.host == Self.loginLaunchHost {
            guard settingsModel.silentLaunchAtLogin else {
                logger.info("Received login launch request with normal startup enabled")
                return
            }

            shouldSuppressInitialWindow = true
            cancelInitialWindowPresentation()
            logger.info("Received silent login launch request")
            return
        }

        if url.host == Self.permanentDeleteHost {
            isHandlingPermanentDeleteRequest = true
            shouldSuppressInitialWindow = true
            cancelInitialWindowPresentation()
            handlePermanentDeleteRequest(from: url)
            return
        }

        if url.host == Self.finderErrorHost,
           let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let message = components.queryItems?.first(where: {
               $0.name == Self.finderErrorMessageQueryKey
           })?.value,
           !message.isEmpty {
            shouldSuppressInitialWindow = true
            cancelInitialWindowPresentation()
            presentFinderActionError(message)
            return
        }

        if url.host == Self.finderNoticeHost,
           let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let message = components.queryItems?.first(where: {
               $0.name == Self.finderErrorMessageQueryKey
           })?.value,
           !message.isEmpty {
            let action = components.queryItems?.first(where: {
                $0.name == Self.finderNoticeActionQueryKey
            })?.value
            shouldSuppressInitialWindow = true
            cancelInitialWindowPresentation()
            presentFinderActionNotice(message, opensEfficiencySettings: action == Self.openEfficiencyActionValue)
            return
        }

        if url.host == Self.openWithHost {
            shouldSuppressInitialWindow = true
            cancelInitialWindowPresentation()
            handleOpenWithRequest(from: url)
            return
        }

        guard url.host == "open-terminal",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let encodedPath = components.queryItems?.first(where: { $0.name == Self.terminalPathQueryKey })?.value,
              let path = encodedPath.removingPercentEncoding else {
            logger.error("Ignored unsupported URL: \(url.absoluteString, privacy: .public)")
            return
        }

        shouldSuppressInitialWindow = true
        cancelInitialWindowPresentation()
        logger.info("Received terminal open request for \(path, privacy: .public)")
        openTerminal(atPath: path)
    }

    private func handlePermanentDeleteRequest(from actionURL: URL) {
        guard let components = URLComponents(url: actionURL, resolvingAgainstBaseURL: false),
              let requestValue = components.queryItems?.first(where: {
                  $0.name == Self.permanentDeleteRequestQueryKey
              })?.value,
              let requestID = UUID(uuidString: requestValue) else {
            logger.error("Ignored malformed permanent deletion request URL")
            presentPermanentDeleteError(L("删除请求无效，请重试。"))
            finishPermanentDeleteRequest()
            return
        }

        let requestURL = Self.permanentDeleteRequestsDirectory
            .appendingPathComponent("\(requestID.uuidString).plist")
        let fileManager = FileManager.default

        do {
            let data = try Data(contentsOf: requestURL)
            try? fileManager.removeItem(at: requestURL)
            guard let payload = try PropertyListSerialization.propertyList(
                from: data,
                options: [],
                format: nil
            ) as? [String: Any],
                  let paths = payload["paths"] as? [String],
                  let selectionContext = payload["selectionContext"] as? String,
                  ["items", "toolbar"].contains(selectionContext) else {
                throw CocoaError(.fileReadCorruptFile)
            }

            var seenPaths = Set<String>()
            let itemURLs = paths.compactMap { path -> URL? in
                guard path.hasPrefix("/") else { return nil }
                let itemURL = URL(fileURLWithPath: path).standardizedFileURL
                guard itemURL.path != "/", seenPaths.insert(itemURL.path).inserted else { return nil }
                return itemURL
            }
            guard itemURLs.count == paths.count, !itemURLs.isEmpty else {
                throw CocoaError(.fileReadInvalidFileName)
            }

            DispatchQueue.main.async { [weak self] in
                self?.presentPermanentDeleteConfirmation(for: itemURLs)
            }
        } catch {
            try? fileManager.removeItem(at: requestURL)
            logger.error("Unable to read permanent deletion request: \(error.localizedDescription, privacy: .public)")
            presentPermanentDeleteError(LF("无法读取删除请求：%@", error.localizedDescription))
            finishPermanentDeleteRequest()
        }
    }

    private func presentPermanentDeleteConfirmation(for itemURLs: [URL]) {
        NSApp.activate(ignoringOtherApps: true)

        let alert = NSAlert()
        alert.messageText = itemURLs.count == 1
            ? L("确认彻底删除此项目？")
            : LF("确认彻底删除这 %ld 个项目？", itemURLs.count)

        let visiblePaths = itemURLs.prefix(5).map { "• \($0.path)" }
        let remainingCount = itemURLs.count - visiblePaths.count
        let selectionSummary = visiblePaths.joined(separator: "\n")
            + (remainingCount > 0 ? LF("\n• 以及另外 %ld 个项目", remainingCount) : "")
        alert.informativeText = LF("这些项目会被立即永久删除，不会移入废纸篓，也无法通过“撤销”恢复。请确认你了解此操作的风险。\n\n%@", selectionSummary)
        alert.alertStyle = .critical

        let deleteButton = alert.addButton(withTitle: L("彻底删除"))
        deleteButton.hasDestructiveAction = true
        deleteButton.keyEquivalent = ""

        let cancelButton = alert.addButton(withTitle: L("取消"))
        cancelButton.keyEquivalent = "\r"

        guard alert.runModal() == .alertFirstButtonReturn else {
            logger.info("Permanent deletion cancelled")
            finishPermanentDeleteRequest()
            return
        }

        var failures: [String] = []
        var deletedCount = 0
        for itemURL in itemURLs {
            do {
                try FileManager.default.removeItem(at: itemURL)
                deletedCount += 1
            } catch {
                failures.append("\(itemURL.lastPathComponent)：\(error.localizedDescription)")
            }
        }

        logger.info("Permanently deleted \(deletedCount) of \(itemURLs.count) requested item(s)")
        if !failures.isEmpty {
            presentPermanentDeleteError(LF("部分项目未能彻底删除：\n%@", failures.joined(separator: "\n")))
        }
        finishPermanentDeleteRequest()
    }

    private func finishPermanentDeleteRequest() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self else { return }
            self.isHandlingPermanentDeleteRequest = false
            if self.isSuppressingDockForPermanentDeleteLaunch {
                self.isSuppressingDockForPermanentDeleteLaunch = false
                self.applyDisplayMode(self.settingsModel.displayMode)
            }
        }
    }

    private func presentPermanentDeleteError(_ message: String) {
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "QuickDoc"
            alert.informativeText = message
            alert.alertStyle = .warning
            alert.addButton(withTitle: L("好的"))
            alert.runModal()
        }
    }

    private func presentFinderActionError(_ message: String) {
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "QuickDoc"
            alert.informativeText = message
            alert.alertStyle = .warning
            alert.addButton(withTitle: L("好的"))
            alert.runModal()
        }
    }

    private func presentFinderActionNotice(_ message: String, opensEfficiencySettings: Bool) {
        DispatchQueue.main.async { [weak self] in
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "QuickDoc"
            alert.informativeText = message
            alert.alertStyle = .informational
            alert.addButton(withTitle: L("好的"))
            if opensEfficiencySettings {
                alert.addButton(withTitle: L("打开设置"))
            }
            let response = alert.runModal()
            if opensEfficiencySettings && response == .alertSecondButtonReturn {
                self?.showMainWindow(selecting: .efficiencyTools)
            }
        }
    }

    private func handleOpenWithRequest(from actionURL: URL) {
        guard let components = URLComponents(url: actionURL, resolvingAgainstBaseURL: false),
              let requestValue = components.queryItems?.first(where: {
                  $0.name == Self.openWithRequestQueryKey
              })?.value,
              let requestID = UUID(uuidString: requestValue) else {
            logger.error("Ignored malformed open-with request URL")
            presentFinderActionError(L("打开请求无效，请重试。"))
            finishPermanentDeleteRequest()
            return
        }

        let requestURL = Self.openWithRequestsDirectory
            .appendingPathComponent("\(requestID.uuidString).plist")
        let fileManager = FileManager.default

        do {
            let data = try Data(contentsOf: requestURL)
            try? fileManager.removeItem(at: requestURL)
            guard let payload = try PropertyListSerialization.propertyList(
                from: data,
                options: [],
                format: nil
            ) as? [String: Any],
                  let appID = payload["appID"] as? String,
                  let paths = payload["paths"] as? [String],
                  !paths.isEmpty else {
                throw CocoaError(.fileReadCorruptFile)
            }

            let targetURLs = paths.compactMap { path -> URL? in
                guard path.hasPrefix("/") else { return nil }
                var isDirectory: ObjCBool = false
                guard fileManager.fileExists(atPath: path, isDirectory: &isDirectory) else { return nil }
                return URL(fileURLWithPath: path, isDirectory: isDirectory.boolValue).standardizedFileURL
            }
            guard !targetURLs.isEmpty else {
                throw CocoaError(.fileNoSuchFile)
            }

            guard let app = settingsModel.openWithApps.first(where: { $0.id == appID }) else {
                presentFinderActionNotice(L("请先在QuickDoc内添加应用程序"), opensEfficiencySettings: true)
                finishPermanentDeleteRequest()
                return
            }

            guard let applicationURL = settingsModel.resolvedOpenWithApplicationURL(for: app) else {
                presentFinderActionError(LF("未找到应用“%@”，请检查该应用是否已被移动或删除。", app.displayName))
                finishPermanentDeleteRequest()
                return
            }

            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            configuration.promptsUserIfNeeded = true
            NSWorkspace.shared.open(targetURLs, withApplicationAt: applicationURL, configuration: configuration) { [weak self] runningApplication, error in
                let errorMessage = error?.localizedDescription
                DispatchQueue.main.async {
                    if let errorMessage {
                        self?.logger.error("Open-with failed for \(app.displayName, privacy: .public): \(errorMessage, privacy: .public)")
                        self?.presentFinderActionError(LF("使用“%@”打开失败：%@", app.displayName, errorMessage))
                    } else {
                        runningApplication?.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
                    }
                    self?.finishPermanentDeleteRequest()
                }
            }
        } catch {
            try? fileManager.removeItem(at: requestURL)
            logger.error("Unable to read open-with request: \(error.localizedDescription, privacy: .public)")
            presentFinderActionError(L("打开请求无效，请重试。"))
            finishPermanentDeleteRequest()
        }
    }

    private static var openWithRequestsDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/QuickDoc/OpenWithRequests", isDirectory: true)
    }

    private static var hasPendingOpenWithRequests: Bool {
        hasRecentRequestFiles(in: openWithRequestsDirectory)
    }

    private static var permanentDeleteRequestsDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/QuickDoc/PermanentDeleteRequests", isDirectory: true)
    }

    private static var hasPendingPermanentDeleteRequests: Bool {
        hasRecentRequestFiles(in: permanentDeleteRequestsDirectory)
    }

    private static func hasRecentRequestFiles(in directory: URL) -> Bool {
        guard let requestFiles = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return false
        }
        let recentRequestCutoff = Date().addingTimeInterval(-120)
        return requestFiles.contains { requestURL in
            guard requestURL.pathExtension == "plist",
                  let values = try? requestURL.resourceValues(forKeys: [.contentModificationDateKey]),
                  let modificationDate = values.contentModificationDate else {
                return false
            }
            return modificationDate >= recentRequestCutoff
        }
    }

    private func openTerminal(atPath path: String) {
        let directoryURL = URL(fileURLWithPath: path, isDirectory: true)
        guard FileManager.default.fileExists(atPath: directoryURL.path) else {
            logger.error("Terminal open path does not exist: \(path, privacy: .public)")
            return
        }

        guard let terminalURL = settingsModel.selectedTerminalApplicationURL else {
            logger.error("No terminal application is available")
            return
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.promptsUserIfNeeded = true

        NSWorkspace.shared.open([directoryURL], withApplicationAt: terminalURL, configuration: configuration) { runningApplication, error in
            if error != nil {
                self.logger.error("Terminal open failed for \(directoryURL.path, privacy: .public) using \(terminalURL.path, privacy: .public)")
                return
            }

            runningApplication?.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        }
    }

    @objc
    private func handleGetURLEvent(_ event: NSAppleEventDescriptor, withReplyEvent replyEvent: NSAppleEventDescriptor) {
        guard let urlString = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
              let url = URL(string: urlString) else {
            logger.error("Received malformed Apple Event URL")
            return
        }

        handleIncomingURL(url)
    }

    private func scheduleInitialWindowPresentation() {
        cancelInitialWindowPresentation()

        let workItem = DispatchWorkItem { [weak self] in
            guard let self,
                  !self.shouldSuppressInitialWindow,
                  !self.isHandlingPermanentDeleteRequest,
                  !Self.hasPendingPermanentDeleteRequests else {
                return
            }
            self.showMainWindow()
        }
        initialWindowWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: workItem)
    }

    private func cancelInitialWindowPresentation() {
        initialWindowWorkItem?.cancel()
        initialWindowWorkItem = nil
    }

    private func presentCompletedUpdateAlert(version: String) {
        let alert = NSAlert()
        alert.messageText = L("更新完成")
        alert.informativeText = LF("QuickDoc 已成功升级到最新版 v%@。", version)
        alert.alertStyle = .informational
        alert.addButton(withTitle: L("好的"))
        alert.runModal()
    }
}
