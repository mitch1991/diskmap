// Scanner check, run in CI: builds a small tree (including a folder we can't read),
// scans it and compares the totals with `du -xk`.
// Build: swiftc Sources/Scanner.swift Tests/main.swift -o scanner-test
import Foundation

func fail(_ msg: String) -> Never { print("✗ \(msg)"); exit(1) }

let fm = FileManager.default
let root = fm.temporaryDirectory.appendingPathComponent("diskmap-test-\(getpid())").path
try? fm.removeItem(atPath: root)
func write(_ rel: String, _ mb: Int) {
    let path = root + "/" + rel
    try! fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    fm.createFile(atPath: path, contents: Data(repeating: 7, count: mb * 1_048_576))
}
write("a/big.bin", 30)
write("a/b/c/deep.bin", 12)
write("locked/hidden.bin", 5)
write("z/after-locked.bin", 20)
write("small/tiny.bin", 1)
chmod(root + "/locked", 0)  // unreadable folder in the middle of the walk
defer { chmod(root + "/locked", 0o755); try? fm.removeItem(atPath: root) }

func du(_ path: String) -> Int64 {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/du"); p.arguments = ["-xk", "-d", "0", path]
    let pipe = Pipe(); p.standardOutput = pipe; p.standardError = Pipe()
    try! p.run(); p.waitUntilExit()
    let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "0"
    return (Int64(out.split(separator: "\t").first ?? "0") ?? 0) * 1024
}

guard let r = Scanner().scan(root: root, minBytes: 10 * 1_048_576, progress: { _ in }) else { fail("scan returned nil") }
let sizes = Dictionary(r.entries, uniquingKeysWith: { a, _ in a })

guard let total = sizes[root] else { fail("root folder missing from results") }
let expected = du(root)
print("root: scanner \(total) bytes, du \(expected) bytes, unreadable \(r.unreadable)")
if total == 0 { fail("root total is 0 (folder stack out of step)") }
if abs(total - expected) > 64 * 1024 { fail("root total differs from du") }
for rel in ["a", "a/b", "z"] {
    let path = root + "/" + rel
    guard let s = sizes[path] else { fail("\(rel) missing") }
    if abs(s - du(path)) > 64 * 1024 { fail("\(rel): scanner \(s) vs du \(du(path))") }
}
if sizes[root + "/small"] != nil { fail("folder under the size limit was listed") }
if r.unreadable < 1 && getuid() != 0 { fail("locked folder not reported as unreadable") }
print("✓ scanner totals match du (\(r.entries.count) folders)")
