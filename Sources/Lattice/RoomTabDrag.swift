import SwiftUI

struct RoomTabDrag {
    let from: Int
    let to: Int
    let stride: CGFloat
    let translation: CGFloat

    init?(_ value: DragGesture.Value, stride: CGFloat, count: Int) {
        guard count > 1, abs(value.location.y - 16) < 48 else { return nil }
        self.stride = stride
        from = min(count - 1, max(0, Int(value.startLocation.x / stride)))
        to = min(count - 1, max(0, Int(value.location.x / stride)))
        translation = min(CGFloat(count - 1 - from) * stride, max(-CGFloat(from) * stride, value.translation.width))
    }

    func displacement(of index: Int) -> CGFloat {
        if index == from { return translation }
        if from < index && index <= to { return -stride }
        if to <= index && index < from { return stride }
        return 0
    }
}
