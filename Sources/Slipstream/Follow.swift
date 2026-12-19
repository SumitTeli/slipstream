import CoreVideo
import SlipstreamCore
import Vision

/// Keeps a label or picture attached to whatever it was put on, by following those pixels from frame to frame.
/// It knows nothing about what the thing is, and nothing leaves the Mac.
final class Follower {
    let name: String
    private let offset: CGVector
    private var request: VNTrackObjectRequest
    private let handler = VNSequenceRequestHandler()
    private(set) var lost = 0

    /// `thing` and `label` are in picture pixels.
    init(name: String, thing: CGRect, label: CGPoint, picture: CGSize) {
        self.name = name
        offset = CGVector(dx: label.x - thing.midX, dy: label.y - thing.midY)
        // Vision counts from the bottom left, from 0 to 1.
        let box = CGRect(x: thing.minX / picture.width, y: 1 - thing.maxY / picture.height, width: thing.width / picture.width, height: thing.height / picture.height)
        request = VNTrackObjectRequest(detectedObjectObservation: VNDetectedObjectObservation(boundingBox: box.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))))
        request.trackingLevel = .accurate
    }
    /// Where the label belongs now, or nil when the thing cannot be found in this frame.
    func next(_ frame: CVPixelBuffer) -> CGPoint? {
        guard (try? handler.perform([request], on: frame)) != nil, let o = request.results?.first as? VNDetectedObjectObservation, o.confidence > 0.3 else { lost += 1; return nil }
        lost = 0
        request.inputObservation = o
        let w = CGFloat(CVPixelBufferGetWidth(frame)), h = CGFloat(CVPixelBufferGetHeight(frame))
        return CGPoint(x: o.boundingBox.midX * w + offset.dx, y: (1 - o.boundingBox.midY) * h + offset.dy)
    }
}
