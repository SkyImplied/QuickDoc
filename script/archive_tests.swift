import Foundation

@main
struct ArchiveTests {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let sample = root.appendingPathComponent("中文 测试*.txt")
        let second = root.appendingPathComponent("-second.txt")
        let data = Data("hello".utf8)
        try data.write(to: sample)
        try data.write(to: second)
        func run(_ files: [URL], _ action: ArchiveRequest.Action, _ format: String = "zip", _ password: String? = nil) throws -> [URL] {
            try ArchiveJob(files: files, action: action, format: format).run(password: password)
        }
        for format in ["zip","7z"] {
            for password in [nil, "测试 123!"] {
                let archive = try run([sample,second], .zip, format, password)[0]
                if password != nil {
                    for bad in [nil, "wrong"] {
                        do { _ = try run([archive], .here, format, bad); fatalError("password required") }
                        catch ArchiveJob.Failure.password {}
                    }
                }
                let folder = try run([archive], .folder, format, password)[0]
                let result = try Data(contentsOf: folder.appendingPathComponent(sample.lastPathComponent))
                precondition(data == result)
                let here = try run([archive], .here, format, password)
                precondition(here.count == 2 && !here.contains(sample) && !here.contains(second))
                print("OK",format,password != nil)
            }
        }
        do {
            let dir = root.appendingPathComponent("中文 文件夹", isDirectory: true)
            try fm.createDirectory(at: dir, withIntermediateDirectories: false)
            try data.write(to: dir.appendingPathComponent("内容.txt"))
            for password in [nil, "中文 123!"] {
                let archive = try run([dir, second], .rar, "rar", password)[0]
                if password != nil {
                    for bad in [nil, "wrong"] {
                        do { _ = try run([archive], .here, "rar", bad); fatalError("password required") }
                        catch ArchiveJob.Failure.password {}
                    }
                }
                let folder = try run([archive], .folder, "rar", password)[0]
                let nested = try Data(contentsOf: folder.appendingPathComponent("中文 文件夹/内容.txt"))
                let sibling = try Data(contentsOf: folder.appendingPathComponent(second.lastPathComponent))
                precondition(nested == data && sibling == data)
                print("OK rar",password != nil)
            }
        }
        let payload = Data(repeating: 65, count: 256 * 1024)
        let compressible = root.appendingPathComponent("可压缩.txt")
        try payload.write(to: compressible)
        for action in [ArchiveRequest.Action.zip, .seven, .rar] {
            let archive = try run([compressible], action, action.format)[0]
            let size = try archive.resourceValues(forKeys: [.fileSizeKey]).fileSize!
            precondition(size < payload.count / 2, "expected compression, not storage")
            let contents = try Data(contentsOf: run([archive], .here)[0])
            precondition(contents == payload)
            print("OK compression", action.format, size)
        }
        let corrupt = root.appendingPathComponent("损坏.zip")
        try data.write(to: corrupt)
        do {
            _ = try run([corrupt], .folder)
            fatalError("invalid archive accepted")
        } catch ArchiveJob.Failure.message {}
        let leftovers = try fm.contentsOfDirectory(atPath: root.path)
        precondition(!leftovers.contains { $0.hasPrefix(".QuickDoc-") })
        for file in [sample,second] {
            let zip = try run([file], .separateZip)[0]
            let out = try run([zip], .here)[0]
            let contents = try Data(contentsOf: out)
            precondition(contents == data)
        }
        for path in CommandLine.arguments.dropFirst() {
            let source = URL(fileURLWithPath: path)
            let dest = root.appendingPathComponent(source.lastPathComponent)
            try fm.copyItem(at: source, to: dest)
            let dir = try run([dest], .folder)[0]
            let contents = try String(contentsOf: dir.appendingPathComponent("sample"), encoding: .utf8)
            precondition(contents == "hi\n")
            print("OK",path)
        }
    }
}
