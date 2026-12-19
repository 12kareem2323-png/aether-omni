import Foundation

/// Build with the same Swift source used for Velin linked boards.
@main struct LiveInk {
    static func main() {
        let repeats = Int(CommandLine.arguments.dropFirst().first ?? "") ?? 100
        var points: [(CGPoint, Double, Double)] = []
        while let row = readLine() {
            let v = row.split(separator: " ").compactMap { Double($0) }
            precondition(v.count == 4)
            points.append((CGPoint(x: v[0], y: v[1]), v[2], v[3]))
        }
        precondition(points.count > 1)
        var outputs = [CGPoint](repeating: .zero, count: points.count)
        let start = DispatchTime.now().uptimeNanoseconds
        var checksum = 0.0
        for i in 0..<repeats {
            var filter = AdaptiveInkFilter()
            for (j, event) in points.enumerated() {
                outputs[j] = filter.sample(event.0, at: event.1, smoothing: 0.35, zoom: 1)
            }
            checksum += outputs[i % outputs.count].x
        }
        let time = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
        precondition(checksum.isFinite)
        print(time, outputs.count, checksum)
        for (i, point) in outputs.enumerated() {
            print(point.x, point.y, points[i].2)
        }
    }
}
