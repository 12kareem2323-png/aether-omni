#if os(iOS)
import Foundation
import Testing
import PencilKit
@testable import Aether

struct BeamBalanceTests {
    @Test @MainActor func lessonAndPencilDiagramAgree() throws {
        #expect(BeamBalance(-3).step == 2)
        #expect(BeamBalance(32).step == 18)
        for step in 2...18 {
            let reading = BeamBalance(step)
            #expect(reading.left + reading.right == 120)
            #expect(reading.right * 20 == 120 * step)
            #expect(reading.moment == 2 * reading.right)
            let sketch = BeamPractice.drawing(reading)
            #expect(sketch.strokes.count == 13)
            let start = try #require(sketch.strokes[1].path.first)
            #expect(abs(start.location.x - CGFloat(76 + 20 * step)) < 0.01)
            let ref = SketchRef(id: UUID())
            let text = reading.markdown(drawing: ref.markdown)
            #expect(SketchTokens.references(in: text).count == 1)
            #expect(text.contains("2 m = \(reading.right) N upwards"))
            #expect(text.contains("\(reading.left) N upwards"))
            var tasks = 0
            NoteSyntax.tasks(in: text) { _ in tasks += 1 }
            #expect(tasks == 2)
        }
        #expect(StudyStudio.resource("blue-hour", "webp") != nil)
        #expect(StudyStudio.resource("ribbon", "webp") != nil)
        #expect(StudyStudio.resource("moments", "mp4") != nil)
        #expect(Bundle.main.object(forInfoDictionaryKey: "CADisableMinimumFrameDurationOnPhone") as? Bool == true)
        #expect(StudyStudio.blue.image != nil)
        #expect(StudyStudio.sticker.image != nil)
    }
}
#endif
