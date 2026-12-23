import Foundation

enum FinderMenuOrigin: Equatable {
    case container
    case items
    case toolbar
    case other
}

enum FinderMenuBuildPlan: Equatable {
    /// Contextual menus are only requested for monitored directories, where
    /// FIFinderSyncController can already name the folder.
    case rememberFinderSyncTarget
    /// The toolbar menu is built while Finder is blocked in `menu(for:)`.
    /// The front window is resolved after that call returns.
    case deferDirectoryUntilAction
}

enum FinderFrontWindowQuery: Equatable {
    case directory(String)
    case noWindow
    case timeout
    case permissionDenied
    case notADirectory
    case failed
}

enum FinderSelectionQuery: Equatable {
    case paths([String])
    case timeout
    case permissionDenied
    case failed
}

enum FinderDirectoryScriptState: Equatable {
    case noWindow
    case unavailable
    case path(String)
}

enum FinderDirectoryCancelReason: Equatable {
    case noWindow
    case timeout
    case permissionDenied
    case notADirectory
    case unresolved
}

enum FinderDirectoryActionPlan: Equatable {
    case usePath(String)
    case cancel(FinderDirectoryCancelReason)
}

enum FinderSelectionActionPlan: Equatable {
    case usePaths([String])
    case cancel(FinderDirectoryCancelReason)
}

enum FinderPathCopyPlan: Equatable {
    case copyPath(String)
    case cancel(FinderDirectoryCancelReason)
}

enum FinderOpenWithPlan: Equatable {
    case openPaths([String])
    case cancel(FinderDirectoryCancelReason)
}

struct ExternalVolumeAttributes: Equatable {
    var path: String
    var isLocal: Bool
    var isInternal: Bool
    var isBrowsable: Bool
    var deviceInternal: Bool
    var deviceProtocol: String
}

enum FinderMenuTargetPolicy {
    /// Short enough that a re-entrant Finder event cannot pin the extension
    /// for the Apple Event Manager's default one-minute timeout.
    static let finderAppleEventTimeoutSeconds = 2

    static func menuBuildPlan(for origin: FinderMenuOrigin) -> FinderMenuBuildPlan {
        switch origin {
        case .toolbar:
            return .deferDirectoryUntilAction
        case .container, .items, .other:
            return .rememberFinderSyncTarget
        }
    }

    static func selectionActionsEnabled(origin: FinderMenuOrigin, finderSyncSelectionCount: Int) -> Bool {
        switch origin {
        case .toolbar:
            // Outside monitored directories Finder Sync reports no selection.
            // The item stays enabled so the action can ask Finder after the
            // menu has been delivered. An empty or failed reply does not act.
            return true
        case .items:
            return finderSyncSelectionCount > 0
        case .container, .other:
            return false
        }
    }

    static func directoryForAction(
        origin: FinderMenuOrigin,
        rememberedPath: String?,
        frontWindow: FinderFrontWindowQuery
    ) -> FinderDirectoryActionPlan {
        switch origin {
        case .toolbar:
            // A Finder Sync URL remembered from a monitored root, usually the
            // home folder, is not a safe stand-in for an unmonitored volume.
            return directoryPlan(from: frontWindow)
        case .container, .items, .other:
            if let rememberedPath, !rememberedPath.isEmpty {
                return .usePath(rememberedPath)
            }
            return .cancel(.unresolved)
        }
    }

    static func selectionForAction(
        origin: FinderMenuOrigin,
        rememberedPaths: [String],
        liveSelection: FinderSelectionQuery,
        directory: FinderFrontWindowQuery,
        currentDirectoryPath: String?
    ) -> FinderSelectionActionPlan {
        switch origin {
        case .toolbar:
            // With no Finder window, `selection` can refer to the Desktop.
            // That is not the window the toolbar command was aimed at.
            if case .noWindow = directory {
                return .cancel(.noWindow)
            }
            switch liveSelection {
            case .paths(let paths):
                let filtered = paths.filter { path in
                    guard let currentDirectoryPath else { return true }
                    return path != currentDirectoryPath
                }
                return .usePaths(filtered)
            case .timeout:
                return .cancel(.timeout)
            case .permissionDenied:
                return .cancel(.permissionDenied)
            case .failed:
                return .cancel(.unresolved)
            }
        case .container, .items, .other:
            return .usePaths(rememberedPaths)
        }
    }

    static func pathCopyPlan(
        selection: FinderSelectionActionPlan,
        directory: FinderDirectoryActionPlan
    ) -> FinderPathCopyPlan {
        switch selection {
        case .cancel(let reason):
            return .cancel(reason)
        case .usePaths(let paths):
            var seen = Set<String>()
            let nonEmptyPaths = paths.filter { !$0.isEmpty && seen.insert($0).inserted }
            if !nonEmptyPaths.isEmpty {
                return .copyPath(nonEmptyPaths.joined(separator: "\n"))
            }
            switch directory {
            case .usePath(let path) where !path.isEmpty:
                return .copyPath(path)
            case .usePath:
                return .cancel(.unresolved)
            case .cancel(let reason):
                return .cancel(reason)
            }
        }
    }

    static func terminalDirectoryPath(
        forItemAtPath path: String,
        isDirectory: Bool,
        isPackage: Bool
    ) -> String? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let url = URL(fileURLWithPath: trimmed).standardizedFileURL
        if isDirectory && !isPackage {
            return url.path
        }
        return url.deletingLastPathComponent().standardizedFileURL.path
    }

    static func terminalDirectoryPlan(
        origin: FinderMenuOrigin,
        selection: FinderSelectionActionPlan,
        directory: FinderDirectoryActionPlan,
        resolveItemDirectory: (String) -> String?
    ) -> FinderDirectoryActionPlan {
        switch origin {
        case .container, .other:
            return validDirectoryPlan(directory)
        case .items, .toolbar:
            switch selection {
            case .cancel(let reason):
                return .cancel(reason)
            case .usePaths(let paths):
                for path in paths where !path.isEmpty {
                    if let resolved = resolveItemDirectory(path), !resolved.isEmpty {
                        return .usePath(resolved)
                    }
                }
                return validDirectoryPlan(directory)
            }
        }
    }

    private static func validDirectoryPlan(_ directory: FinderDirectoryActionPlan) -> FinderDirectoryActionPlan {
        switch directory {
        case .usePath(let path) where !path.isEmpty:
            return .usePath(path)
        case .usePath:
            return .cancel(.unresolved)
        case .cancel(let reason):
            return .cancel(reason)
        }
    }

    static func userMessage(for reason: FinderDirectoryCancelReason, action: String) -> String {
        switch reason {
        case .noWindow:
            return LF("没有打开的访达窗口，无法%@。", action)
        case .timeout:
            return LF("访达没有及时响应，已取消%@。", action)
        case .permissionDenied:
            return LF("没有访达自动化权限，无法%@。", action)
        case .notADirectory:
            return LF("访达当前目标不是文件夹，已取消%@。", action)
        case .unresolved:
            return LF("无法确定目标文件夹，已取消%@。", action)
        }
    }

    static let openWithAppsEnabledKey = "openWithAppsEnabled"
    static let openWithAppsKey = "openWithApps"

    static func openWithAppsEnabled(sharedValue: Bool?) -> Bool {
        sharedValue == true
    }

    static func openWithPlan(
        origin: FinderMenuOrigin,
        selection: FinderSelectionActionPlan,
        directory: FinderDirectoryActionPlan
    ) -> FinderOpenWithPlan {
        switch origin {
        case .container, .other:
            switch directory {
            case .usePath(let path) where !path.isEmpty:
                return .openPaths([path])
            case .usePath:
                return .cancel(.unresolved)
            case .cancel(let reason):
                return .cancel(reason)
            }
        case .items, .toolbar:
            switch selection {
            case .cancel(let reason):
                return .cancel(reason)
            case .usePaths(let paths):
                let nonEmptyPaths = paths.filter { !$0.isEmpty }
                if !nonEmptyPaths.isEmpty {
                    return .openPaths(nonEmptyPaths)
                }
                switch directory {
                case .usePath(let path) where !path.isEmpty:
                    return .openPaths([path])
                case .usePath:
                    return .cancel(.unresolved)
                case .cancel(let reason):
                    return .cancel(reason)
                }
            }
        }
    }

    /// Baseline roots stay the home folder and `/Volumes`. `/Volumes` does not
    /// cross a mount boundary, so it does not give an external disk a contextual
    /// menu. Adding that disk's own mount URL does, and Finder may then draw the
    /// containing app's icon for that sidebar item. The experimental switch is
    /// the only path that adds those mount URLs.
    static let externalVolumeContextMenuEnabledKey = "externalVolumeContextMenuEnabled"

    static func externalVolumeContextMenuEnabled(sharedValue: Bool?) -> Bool {
        sharedValue == true
    }

    static func monitoredRootPaths(homePath: String) -> [String] {
        [homePath, "/Volumes"]
    }

    /// Physical external buses. Internal storage on this Mac reports
    /// "Apple Fabric"; disk images and simulators report their own protocols.
    static let supportedExternalDeviceProtocols: Set<String> = [
        "usb",
        "thunderbolt",
        "pci-express",
        "secure digital",
        "firewire",
        "sata",
        "sas",
        "scsi",
        "atapi"
    ]

    static func isSupportedExternalVolume(_ volume: ExternalVolumeAttributes) -> Bool {
        let path = standardizedPath(volume.path)
        guard isExternalMountPath(path) else { return false }
        guard volume.isLocal, !volume.isInternal, volume.isBrowsable, !volume.deviceInternal else {
            return false
        }
        return supportedExternalDeviceProtocols.contains(volume.deviceProtocol.lowercased())
    }

    static func monitoredDirectoryPaths(
        homePath: String,
        externalContextMenuEnabled: Bool,
        volumes: [ExternalVolumeAttributes]
    ) -> [String] {
        let baseline = monitoredRootPaths(homePath: homePath)
        guard externalContextMenuEnabled else { return baseline }

        let home = standardizedPath(homePath)
        var paths = baseline
        var seen = Set(baseline.map(standardizedPath))
        let extras = volumes
            .filter(isSupportedExternalVolume)
            .map { standardizedPath($0.path) }
            .filter { $0 != home && $0 != "/Volumes" && $0 != "/" }
            .sorted()
        for extra in extras where seen.insert(extra).inserted {
            paths.append(extra)
        }
        return paths
    }

    private static func standardizedPath(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.path
    }

    private static func isExternalMountPath(_ path: String) -> Bool {
        guard path.hasPrefix("/Volumes/") else { return false }
        let name = path.dropFirst("/Volumes/".count)
        return !name.isEmpty && !name.contains("/")
    }

    static func isSidebarProtectedVolumeMount(_ path: String) -> Bool {
        let standardized = URL(fileURLWithPath: path).standardizedFileURL.path
        if standardized == "/Volumes" {
            return false
        }
        return standardized.hasPrefix("/Volumes/")
    }

    static func monitoredRootsExcludeProtectedMounts(homePath: String, volumeMounts: [String]) -> Bool {
        let roots = Set(monitoredRootPaths(homePath: homePath).map {
            URL(fileURLWithPath: $0).standardizedFileURL.path
        })
        guard roots == Set([URL(fileURLWithPath: homePath).standardizedFileURL.path, "/Volumes"]) else {
            return false
        }
        return volumeMounts.allSatisfy { mount in
            let standardized = URL(fileURLWithPath: mount).standardizedFileURL.path
            return isSidebarProtectedVolumeMount(mount) && !roots.contains(standardized)
        }
    }

    static func frontWindowScript(bundleIdentifier: String) -> String {
        let timeout = finderAppleEventTimeoutSeconds
        return """
        with timeout of \(timeout) seconds
            tell application id "\(bundleIdentifier)"
                set directoryState to "no-window"
                set directoryPath to ""
                if (count of Finder windows) > 0 then
                    set directoryState to "unavailable"
                    try
                        set directoryPath to POSIX path of (target of front Finder window as alias)
                        set directoryState to "ok"
                    on error number errNum
                        if errNum is -1712 then error number errNum
                    end try
                end if
                set selectedPaths to {}
                try
                    set selectedItems to selection
                    repeat with selectedItem in selectedItems
                        try
                            set end of selectedPaths to POSIX path of (selectedItem as alias)
                        on error number errNum
                            if errNum is -1712 then error number errNum
                        end try
                    end repeat
                on error number errNum
                    if errNum is -1712 then error number errNum
                end try
                return {directoryState, directoryPath, selectedPaths}
            end tell
        end timeout
        """
    }

    static func transportFailure(number: Int?) -> (FinderFrontWindowQuery, FinderSelectionQuery) {
        switch number {
        case -1712:
            return (.timeout, .timeout)
        case -1743, -1744:
            return (.permissionDenied, .permissionDenied)
        default:
            return (.failed, .failed)
        }
    }

    static func directoryQuery(state: FinderDirectoryScriptState, pathIsDirectory: Bool) -> FinderFrontWindowQuery {
        switch state {
        case .noWindow:
            return .noWindow
        case .unavailable:
            return .notADirectory
        case .path(let path):
            guard !path.isEmpty, pathIsDirectory else {
                return .notADirectory
            }
            return .directory(path)
        }
    }

    private static func directoryPlan(from query: FinderFrontWindowQuery) -> FinderDirectoryActionPlan {
        switch query {
        case .directory(let path):
            return .usePath(path)
        case .noWindow:
            return .cancel(.noWindow)
        case .timeout:
            return .cancel(.timeout)
        case .permissionDenied:
            return .cancel(.permissionDenied)
        case .notADirectory:
            return .cancel(.notADirectory)
        case .failed:
            return .cancel(.unresolved)
        }
    }
}
