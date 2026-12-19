import Cocoa

@main
struct InputTests {
  @MainActor static func main() {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 400, height: 100), styleMask: [.titled],
      backing: .buffered, defer: false)
    let field = ArchivePasswordField(frame: NSRect(x: 0, y: 20, width: 300, height: 24))
    window.contentView!.addSubview(field)
    window.makeKeyAndOrderFront(nil)
    field.selectText(nil)
    var e = field.currentEditor() as! NSTextView
    let auto = NSRange(location: NSNotFound, length: 0)
    func check(_ expected: String) {
      precondition(field.secret.utf8.elementsEqual(expected.utf8))
      precondition(e.string == String(repeating: "•", count: expected.count))
    }
    func insert(_ text: String) { e.insertText(text, replacementRange: auto) }
    insert("abc")
    check("abc")
    e.setMarkedText("z", selectedRange: NSRange(location: 1, length: 0), replacementRange: auto)
    e.setMarkedText("zhong", selectedRange: NSRange(location: 5, length: 0), replacementRange: auto)
    insert("中")
    check("abc中")
    insert("文123")
    check("abc中文123")
    e.deleteBackward(nil)
    check("abc中文12")
    e.setSelectedRange(NSRange(location: 1, length: 2))
    insert("汉字")
    check("a汉字中文12")
    window.makeFirstResponder(nil)
    field.showPassword(true)
    precondition(field.stringValue == "a汉字中文12")
    field.showPassword(false)
    field.selectText(nil)
    e = field.currentEditor() as! NSTextView
    insert("密码ABC")
    check("密码ABC")
    e.setSelectedRange(NSRange(location: 2, length: 0))
    insert("🙂")
    check("密码🙂ABC")
    e.setSelectedRange(NSRange(location: 1, length: 2))
    insert("•")
    check("密•ABC")
    e.selectAll(nil)
    e.setMarkedText("pin", selectedRange: NSRange(location: 3, length: 0), replacementRange: auto)
    e.setMarkedText(
      "pinyin", selectedRange: NSRange(location: 6, length: 0), replacementRange: auto)
    insert("拼音")
    check("拼音")
    e.setSelectedRange(NSRange(location: 1, length: 0))
    e.setMarkedText("yin", selectedRange: NSRange(location: 3, length: 0), replacementRange: auto)
    e.unmarkText()
    check("拼yin音")
    e.setSelectedRange(NSRange(location: 1, length: 0))
    e.setMarkedText("x", selectedRange: NSRange(location: 1, length: 0), replacementRange: auto)
    e.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: auto)
    check("拼yin音")
    e.selectAll(nil)
    insert("abc••中文")
    check("abc••中文")
    window.makeFirstResponder(nil)
    precondition(field.stringValue == "•••••••")
    print("AppKit composition and masking OK")
  }
}
