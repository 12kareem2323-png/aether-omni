import Foundation
import Darwin

// Warm measurements of the three production functions, outside the UI, no I/O
// in "parse" or "ideas". Rusage CPU excludes time waiting for other processes.
@main struct CatalogTiming {
    static func cpu() -> Double {
        var usage = rusage()
        precondition(getrusage(RUSAGE_SELF, &usage) == 0)
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
    }

    static func main() throws {
        let page = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".md")
        defer { try? FileManager.default.removeItem(at: page) }
        let plain = (0..<4_000).map { "The pressure reading for test \($0) and the temperature are in the table." }.joined(separator: "\n")
        let mixed = (0..<400).map { i in
            "# Experiment \(i) 🔧\r\n\nRead the specimen with tag #workshop, then solve [[Beam support]].\n- [ ] Measure \(i) mm\n- [x] Calibrate the dial\n~~~swift\n- [ ] Ignore this row\n~~~\n19 December 2026 at 10:00\nA note with real prose and a backtick “\u{60}” example.\n"
        }.joined(separator: "\n")
        for (label,body) in [("plain",plain),("mixed",mixed)] {
            let source = "# Measurement\n" + body + "\n- [x] Measure\n- [x] Save\n"
            try Data(source.utf8).write(to: page, options: .atomic)
            let sample = NoteFiles.describe(page, modified: Date())
            precondition(sample.title == "Measurement" && sample.tasks.total == (label == "plain" ? 2 : 802))
            let parsed = MarkdownBlock.parse(source)
            let expected = MarkdownBlock.ideaBlocks(in: parsed)
            let rounds = 7
            for op in ["parse","ideas","describe"] {
                var durations = [Double](), realtime = [Double]()
                for i in 0...rounds {
                    let begin = ProcessInfo.processInfo.systemUptime
                    let cost = cpu()
                    if op == "parse" { precondition(MarkdownBlock.parse(source).count == parsed.count) }
                    if op == "ideas" { precondition(MarkdownBlock.ideaBlocks(in: parsed).map(\.id) == expected.map(\.id)) }
                    if op == "describe" {
                        let result = NoteFiles.describe(page, modified: Date())
                        precondition(result.tasks.total == sample.tasks.total && result.ideaPassages == sample.ideaPassages)
                    }
                    let used = cpu() - cost
                    if i != 0 {
                        durations.append(used * 1000)
                        realtime.append((ProcessInfo.processInfo.systemUptime - begin) * 1000)
                    }
                }
                let row: [String: Any] = ["case": label, "operation": op, "rows": parsed.count,
                    "sampleOffsets": expected.map(\.id), "tasks": sample.tasks.total,
                    "cpu_ms":durations,"wall_ms":realtime]
                print(String(decoding: try JSONSerialization.data(withJSONObject: row, options: .sortedKeys), as: UTF8.self))
            }
        }
    }
}
