import Foundation
import PencilKit
import UIKit

/// A real, local exercise. The preview, editor, undo stack and share sheet
/// all consume the same PencilKit data used for drawings made by the student.
enum BeamPractice {
    static let title = "Balancing a beam"

    static func text(for diagram: SketchRef) -> String {
        """
        # \(title)

        ## Key ideas

        A 120 N load acts halfway along a simply supported 2 m beam. Ignore the beam’s own weight.

        \(diagram.markdown)

        The orange arrow is the load. The two green arrows are the reactions at the supports.

        ## Questions

        How much load does each support carry? What changes if I move the load to the left?

        ## Next actions

        - [ ] Label both reactions on the sketch
        - [ ] Check the moments about the left support

        ## Check my reasoning

        The reactions are equal by symmetry. Each is 120 N ÷ 2 = 60 N upwards. About the left support, 60 N × 2 m balances 120 N × 1 m. Moving the load towards the left increases the left reaction.
        """
    }

    @MainActor static func drawing(_ beamPosition: BeamBalance = BeamBalance()) -> PKDrawing {
        let beam = UIColor(red: 0.13, green: 0.20, blue: 0.41, alpha: 1)
        let load = UIColor(red: 0.91, green: 0.32, blue: 0.08, alpha: 1)
        let support = UIColor(red: 0.0, green: 0.47, blue: 0.38, alpha: 1)
        var strokes = [PKStroke]()
        typealias XY = (CGFloat, CGFloat)
        func path(_ corners: [XY], _ colour: UIColor, width: CGFloat = 4) {
            var points = [PKStrokePoint]()
            func point(_ x: CGFloat, _ y: CGFloat) {
                points.append(PKStrokePoint(location: CGPoint(x: x, y: y),
                                            timeOffset: Double(points.count) / 120,
                                            size: CGSize(width: width, height: width),
                                            opacity: 1, force: 0.55, azimuth: 0, altitude: .pi / 2))
            }
            // Short intervals keep corners sharp when PencilKit fits a curve.
            for (a, b) in zip(corners, corners.dropFirst()) {
                let count = max(1, Int(ceil(hypot(b.0 - a.0, b.1 - a.1) / 3)))
                for index in 0..<count {
                    let t = CGFloat(index) / CGFloat(count)
                    point(a.0 + t * (b.0 - a.0), a.1 + t * (b.1 - a.1))
                }
            }
            guard let final = corners.last else { return }
            point(final.0, final.1)
            let line = PKStrokePath(controlPoints: points, creationDate: Date())
            strokes.append(PKStroke(ink: PKInk(.pen, color: colour), path: line))
        }
        func arrow(x: CGFloat, from: CGFloat, to: CGFloat, colour: UIColor) {
            let back = to + (from < to ? -17 : 17)
            path([(x, from), (x, to)], colour, width: 5)
            path([(x - 11, back), (x, to), (x + 11, back)], colour, width: 5)
        }

        path([(76, 143), (476, 143)], beam, width: 10)
        arrow(x: 76 + CGFloat(beamPosition.step) * 20, from: 43, to: 129, colour: load)
        for x: CGFloat in [76, 476] {
            path([(x - 20, 180), (x, 152), (x + 20, 180), (x - 20, 180)], beam, width: 3)
            if x == 476 {
                for dx: CGFloat in [-11, 11] {
                    let circle: [XY] = (0...24).map { n in
                        let angle = CGFloat(n) * .pi / 12
                        return (x + dx + 5 * cos(angle), 188 + 5 * sin(angle))
                    }
                    path(circle, beam, width: 2.75)
                }
            }
            let ground: CGFloat = x == 76 ? 186 : 197
            path([(x - 25, ground), (x + 25, ground)], beam, width: 3)
            let force = x == 76 ? beamPosition.left : beamPosition.right
            arrow(x: x, from: 238 + CGFloat(force) / 2, to: 211, colour: support)
        }
        return PKDrawing(strokes: strokes)
    }
}
