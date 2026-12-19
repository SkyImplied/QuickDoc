import Cocoa
import QuickDocArchive

struct ArchiveJob {
    let files: [URL]
    let action: ArchiveRequest.Action
    let format: String
    private let fm = FileManager.default

    enum Failure: LocalizedError {
        case password, message(String)
        var errorDescription: String? {
            switch self {
            case .password: return "需要密码或密码有误"
            case .message(let text): return text
            }
        }
    }

    func run(password: String?) throws -> [URL] {
        guard let first = files.first else { throw Failure.message("请先选择文件。") }
        let parent = first.deletingLastPathComponent()
        guard files.allSatisfy({ $0.isFileURL && $0.deletingLastPathComponent().path == parent.path &&
            $0.path != "/" && fm.fileExists(atPath: $0.path) }) else {
            throw Failure.message("请从同一目录选择仍然存在的文件。")
        }
        let stage = parent.appendingPathComponent(".QuickDoc-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: stage) }

        if !action.extracting {
            let name = files.count == 1 ? first.lastPathComponent : "归档"
            let archive = stage.appendingPathComponent("output." + format)
            try invoke(format, destination: archive, password: password)
            return [try publish(archive, in: parent, name: name + "." + format)]
        }

        let output = stage.appendingPathComponent("contents", isDirectory: true)
        let lower = first.lastPathComponent.lowercased()
        let suffix = [".tar.gz",".tar.bz2",".tar.xz",".tgz",".tbz",".tbz2",".txz"].first { lower.hasSuffix($0) }
        try unpack(first, into: output, password: password)
        if action == .folder {
            let name = suffix.map { String(first.lastPathComponent.dropLast($0.count)) } ?? first.deletingPathExtension().lastPathComponent
            return [try publish(output, in: parent, name: name)]
        }
        return try fm.contentsOfDirectory(at: output, includingPropertiesForKeys: nil).map {
            try publish($0, in: parent, name: $0.lastPathComponent)
        }
    }

    // Move whole entries, never merge into a preexisting directory or follow its links.
    private func publish(_ source: URL, in parent: URL, name: String) throws -> URL {
        let safeName = ["", ".", ".."].contains(name) ? "归档" : name
        let ext = source.hasDirectoryPath ? "" : (safeName as NSString).pathExtension
        let stem = ext.isEmpty ? safeName : (safeName as NSString).deletingPathExtension
        for n in 1...10000 {
            let candidate = n == 1 ? safeName : stem + " (\(n))" + (ext.isEmpty ? "" : "." + ext)
            let target = parent.appendingPathComponent(candidate)
            if renamex_np(source.path, target.path, UInt32(RENAME_EXCL)) == 0 { return target }
            if errno != EEXIST { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        }
        throw Failure.message("同名项目过多。")
    }

    private func unpack(_ input: URL, into directory: URL, password: String?) throws {
        try fm.createDirectory(at: directory, withIntermediateDirectories: false)
        try invoke("extract", destination: directory, password: password)
        let quarantine = try input.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties
        var scanError: Error?
        guard let scan = fm.enumerator(at: directory, includingPropertiesForKeys: [.fileResourceTypeKey],
            errorHandler: { _, error in scanError = error; return false }) else { throw CocoaError(.fileReadUnknown) }
        for case var entry as URL in scan {
            let kind = try entry.resourceValues(forKeys: [.fileResourceTypeKey]).fileResourceType
            guard kind == .regular || kind == .directory else {
                throw Failure.message("压缩包包含链接或特殊文件，已停止解压。")
            }
            if let quarantine {
                var values = URLResourceValues()
                values.quarantineProperties = quarantine
                try entry.setResourceValues(values)
            }
        }
        if let error = scanError { throw error }
    }

    private func invoke(_ operation: String, destination: URL, password: String?) throws {
        let secret = password ?? ""
        guard !secret.utf8.contains(0) else { throw Failure.message("密码包含无效字符。") }
        let paths = Array(files.map(\.path).joined(separator: "\0").utf8)
        let capacity = 2048
        var message = [UInt8](repeating: 0, count: capacity)
        switch qd_archive(operation, paths, paths.count, destination.path, secret, &message, capacity) {
        case 0: return
        case 2: throw Failure.password
        default: throw Failure.message(String(decoding: message.prefix { $0 != 0 }, as: UTF8.self))
        }
    }
}

/// Use a dedicated field editor so AppKit can compose text in any input source.
/// Only uncommitted IME text is visible while masked. Keep committed text out
/// of the control's displayed value, including when it loses focus.
@MainActor
final class ArchivePasswordField: NSTextField {
    private final class Cell: NSTextFieldCell {
        let editor = Editor()
        override func fieldEditor(for controlView: NSView) -> NSTextView? {
            editor.owner = controlView as? ArchivePasswordField
            editor.isFieldEditor = true
            editor.isRichText = false
            editor.allowsUndo = false
            editor.isAutomaticTextCompletionEnabled = false
            editor.isContinuousSpellCheckingEnabled = false
            editor.isAutomaticDataDetectionEnabled = false
            editor.isAutomaticLinkDetectionEnabled = false
            editor.isAutomaticQuoteSubstitutionEnabled = false
            editor.isAutomaticDashSubstitutionEnabled = false
            editor.isAutomaticSpellingCorrectionEnabled = false
            editor.isAutomaticTextReplacementEnabled = false
            return editor
        }
    }

    private final class Editor: NSTextView {
        weak var owner: ArchivePasswordField?
        private var composing = false
        private var editStart: Int?

        override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
            let allowed = super.shouldChangeText(in: affectedCharRange, replacementString: replacementString)
            if allowed && !composing && !hasMarkedText() && replacementString != nil {
                editStart = affectedCharRange.location
            }
            return allowed
        }

        override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
            if !hasMarkedText() {
                editStart = replacementRange.location == NSNotFound ? self.selectedRange().location : replacementRange.location
            }
            composing = true
            super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
            composing = false
            if !hasMarkedText() { commit() }
        }

        override func unmarkText() {
            super.unmarkText()
            if !composing { commit() }
        }

        override func didChangeText() {
            if !composing && !hasMarkedText() { commit() }
            super.didChangeText()
        }

        private func commit() {
            guard let owner, let storage = textStorage else { return }
            defer { editStart = nil }
            let value = string as NSString
            if owner.revealed {
                owner.secret = string
                return
            }
            // A committed edit leaves the caret just after the replacement.
            // Unchanged content on either side consists of one bullet per character.
            let end = min(selectedRange().location, value.length)
            let tail = value.length - end
            let old = owner.secret
            guard let editStart, tail <= old.count else {
                // A non-edit notification (e.g. a second unmark) must never
                // leave unmasked text in the backing field.
                if string != owner.display {
                    storage.replaceCharacters(in: NSRange(location: 0, length: value.length), with: owner.display)
                }
                return
            }
            let start = min(editStart, end, old.count - tail)
            let inserted = value.substring(with: NSRange(location: start, length: end - start))
            let prefix = String(old.prefix(start)) + inserted
            owner.secret = prefix + old.suffix(tail)
            if string != owner.display {
                storage.replaceCharacters(in: NSRange(location: 0, length: value.length), with: owner.display)
                setSelectedRange(NSRange(location: min(prefix.count, owner.secret.count), length: 0))
            }
        }
    }

    override class var cellClass: AnyClass? {
        get { Cell.self }
        set {}
    }

    private(set) var secret = ""
    private var revealed = false
    private var display: String { revealed ? secret : String(repeating: "•", count: secret.count) }

    func showPassword(_ show: Bool) {
        revealed = show
        stringValue = display
    }
}

@MainActor
private final class ArchivePasswordDialog: NSObject, NSTextFieldDelegate {
    private let alert = NSAlert()
    private let format = NSPopUpButton()
    private let separate = NSButton(checkboxWithTitle: "每个项目单独压缩", target: nil, action: nil)
    private let reveal = NSButton(checkboxWithTitle: "显示密码", target: nil, action: nil)
    private let feedback = NSTextField(labelWithString: "")
    private let fields = [ArchivePasswordField(), ArchivePasswordField()]
    private let creating: Bool
    private var count: Int { creating ? 2 : 1 }

    init(name: String, creating: Bool, multiple: Bool, retry: Bool) {
        self.creating = creating
        super.init()
        alert.messageText = creating ? "加密压缩" : (retry ? "解压密码错误" : "输入解压密码")
        if !creating { alert.informativeText = name }
        format.addItems(withTitles: ["ZIP", "7Z（同时加密文件名）", "RAR（同时加密文件名）"])
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 9
        if creating { stack.addArrangedSubview(format) }
        for index in 0..<count {
            let field = fields[index]
            field.placeholderString = index == 0 ? "密码" : "再次输入密码"
            field.delegate = self
            field.usesSingleLineMode = true
            field.isAutomaticTextCompletionEnabled = false
            stack.addArrangedSubview(field)
            field.widthAnchor.constraint(equalToConstant: 310).isActive = true
        }
        feedback.textColor = .systemRed
        feedback.font = .systemFont(ofSize: 12, weight: .medium)
        feedback.stringValue = retry ? "密码错误，请重新输入。" : ""
        stack.addArrangedSubview(feedback)
        feedback.heightAnchor.constraint(equalToConstant: 18).isActive = true
        reveal.target = self
        reveal.action = #selector(toggleVisibility)
        stack.addArrangedSubview(reveal)
        if creating && multiple { stack.addArrangedSubview(separate) }
        stack.setFrameSize(stack.fittingSize)
        alert.accessoryView = stack
        let submit = alert.addButton(withTitle: creating ? "压缩" : "解压")
        submit.target = self
        submit.action = #selector(validate)
        alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
        alert.window.initialFirstResponder = fields[0]
    }

    @objc private func toggleVisibility() {
        let focus = fields.first { $0.currentEditor() != nil } ?? fields[0]
        alert.window.makeFirstResponder(nil)
        for field in fields { field.showPassword(reveal.state == .on) }
        alert.window.makeFirstResponder(focus)
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField,
              (field.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
        feedback.stringValue = creating && !fields[1].secret.isEmpty && !matches ? "两次输入的密码不一致。" : ""
    }

    private var matches: Bool {
        fields[0].secret.utf8.elementsEqual(fields[1].secret.utf8)
    }

    private func invalid(_ message: String, at index: Int) {
        feedback.stringValue = message
        fields[index].selectText(nil)
        NSAccessibility.post(element: feedback, notification: .valueChanged)
    }

    @objc private func validate() {
        let secret = fields[0].secret
        if secret.isEmpty { return invalid("请输入密码。", at: 0) }
        if creating {
            if fields[1].secret.isEmpty { return invalid("请再次输入密码。", at: 1) }
            if !matches { return invalid("两次输入的密码不一致，请重新确认。", at: 1) }
            if format.indexOfSelectedItem == 2 && secret.utf16.count > 127 {
                return invalid("RAR 密码请控制在 127 个字符以内。", at: 0)
            }
        }
        NSApp.stopModal(withCode: .alertFirstButtonReturn)
    }

    func run() -> (String, String, Bool)? {
        NSApp.activate(ignoringOtherApps: true)
        // Accessory apps can run without an Edit menu. Handle only this
        // dialog's paste and select-all actions, including masked editors.
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.window === self.alert.window,
                  event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
                  let editor = self.alert.window.firstResponder as? NSTextView,
                  self.fields.contains(where: { $0.currentEditor() === editor }) else { return event }
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "v": editor.pasteAsPlainText(nil)
            case "a": editor.selectAll(nil)
            default: return event
            }
            return nil
        }
        defer {
            if let monitor { NSEvent.removeMonitor(monitor) }
            alert.window.orderOut(nil)
        }
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return (fields[0].secret, ["zip", "7z", "rar"][format.indexOfSelectedItem], separate.state == .on)
    }
}

@MainActor
enum ArchiveController {
    static func receive(_ id: UUID) {
        let fm = FileManager.default
        let url = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/QuickDoc/ArchiveRequests/" + id.uuidString)
        guard let data = try? Data(contentsOf: url) else { return }
        do {
            try fm.removeItem(at: url)
            let request = try PropertyListDecoder().decode(ArchiveRequest.self, from: data)
            guard abs(request.created.timeIntervalSinceNow) < 120, !request.paths.isEmpty,
                  request.paths.allSatisfy({ $0.hasPrefix("/") }) else { throw CocoaError(.fileReadCorruptFile) }
            Task { await perform(request) }
        } catch { report(error.localizedDescription) }
    }

    static func report(_ message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "压缩与解压"
        alert.informativeText = message
        alert.runModal()
    }

    private static func perform(_ request: ArchiveRequest) async {
        let action = request.action
        let urls = request.paths.map { URL(fileURLWithPath: $0) }
        var separate = action.extracting || action.separate
        var format = action.format
        var password: String?
        if action == .encrypted {
            guard let options = ArchivePasswordDialog(name: "", creating: true, multiple: urls.count > 1, retry: false).run() else { return }
            (password, format, separate) = options
        }
        let batches = separate ? urls.map { [$0] } : [urls]
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 70), styleMask: [.titled], backing: .buffered, defer: false)
        panel.title = "QuickDoc · " + action.title
        let label = NSTextField(labelWithString: "")
        label.frame = NSRect(x: 20, y: 36, width: 320, height: 20)
        label.lineBreakMode = .byTruncatingMiddle
        let bar = NSProgressIndicator(frame: NSRect(x: 20, y: 14, width: 320, height: 14))
        bar.isIndeterminate = true
        panel.contentView?.addSubview(label)
        panel.contentView?.addSubview(bar)
        panel.center()
        bar.startAnimation(nil)
        var results = [URL](), errors = [String]()
        for (index, files) in batches.enumerated() {
            let name = files[0].lastPathComponent
            label.stringValue = "\(index+1) / \(batches.count)   \(name)"
            let job = ArchiveJob(files: files, action: action, format: format)
            while true {
                panel.orderFrontRegardless()
                do {
                    let outputs = try await Task.detached(priority: .userInitiated) { [password] in
                        try job.run(password: password)
                    }.value
                    results.append(contentsOf: outputs)
                } catch ArchiveJob.Failure.password {
                    panel.orderOut(nil)
                    let dialog = ArchivePasswordDialog(name: name, creating: false, multiple: false, retry: password != nil)
                    guard let answer = dialog.run() else { break }
                    password = answer.0
                    continue
                } catch { errors.append(name + "：" + error.localizedDescription) }
                break
            }
        }
        panel.orderOut(nil)
        if !results.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(results) }
        if !errors.isEmpty { report(errors.prefix(5).joined(separator: "\n")) }
    }
}
