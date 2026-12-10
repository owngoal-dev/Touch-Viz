import UIKit

@objc(TVZQuickPathViewController)
open class QuickPathEffectRootViewController : UIViewController {
    public override func loadView() {
        view = QuickPathEffectView()
    }

    open override var shouldAutorotate: Bool {
        return false
    }

    @objc(_canShowWhileLocked)
    open func _canShowWhileLocked() -> Bool {
        true
    }
}

fileprivate enum QuickPathStyle {
    static var fillColor = UIColor.black.withAlphaComponent(0.4)
    /// Half the thickness of the trail under the finger.
    static var width: CGFloat = 10.0
    /// The "Animation Duration" setting: how long the touch circle takes to spread out and fade once
    /// the finger lifts, and the trail with it. It also sets the pace of the trail, see below.
    static var duration: TimeInterval = 0.3
}

/// Draws the trail of each finger as a comet: full width with a round head under the finger,
/// tapering evenly to a point at the tail.
///
/// This is the effect as it has always been, drawn every frame. The trail covers a span of the
/// finger's path, up to its newest sample. The tail end moves forward along the path all the time,
/// the faster the longer that span is: the tail leaves the place where the finger touched down at
/// once, the span settles while the finger keeps moving, and once the finger rests the tail
/// catches up with it, slowing down as the trail gets shorter, until the whole trail, head
/// included, has retracted.
///
/// When the finger lifts, the touch circle spreads out and fades over the duration setting. The
/// trail fades over the same time, and whatever is left of it retracts into the head by then, with
/// the easing of the circle.
///
/// At the default duration the pace of the tail end is what it has always been. A longer duration
/// slows it down, so that a settled trail takes as much longer to retract as was added to the
/// duration; a shorter one makes the trail shorter.
fileprivate final class QuickPathEffectView : UIView {

    private struct Sample {
        var point: CGPoint
        /// When the finger was here, on the clock of the path, which advances by `sampleInterval`
        /// with every touch event. The trail is measured in touch events, as it has always been:
        /// that keeps its length and its pace what they were at any rate of touch events.
        var time: CFTimeInterval
    }

    private final class Trail {
        /// The path of the finger, oldest first, with at most two samples older than `tailTime`.
        var samples: [Sample]
        /// When the newest sample was taken.
        var sampledAt: CFTimeInterval
        /// The moment of the path at which the trail starts.
        var tailTime: CFTimeInterval
        /// When `tailTime` was last moved forward.
        var updatedAt: CFTimeInterval
        /// Set once the finger has lifted: when it did, how long the trail was then, and how long
        /// it has to retract.
        var lift: (time: CFTimeInterval, span: CFTimeInterval, duration: CFTimeInterval)?
        let shape = CAShapeLayer()

        init(_ sample: Sample, span: CFTimeInterval) {
            samples = [sample]
            sampledAt = sample.time
            tailTime = sample.time - span
            updatedAt = sample.time
        }

        var span: CFTimeInterval {
            get { samples[samples.count - 1].time - tailTime }
            set { tailTime = samples[samples.count - 1].time - newValue }
        }
    }

    // The effect used to keep the touch samples of a trail, 60 a second, and 20 times a second
    // drop a tenth of them, rounded down, and one sample at least. The figures below are that rule
    // for a trail measured in seconds and a tail end that moves all the time.

    /// What one touch event counts for in the span of a trail. The width of the trail is spread
    /// over its span plus one event, which makes the head shrink as the last of the trail retracts.
    private static let sampleInterval: CFTimeInterval = 1.0 / 60.0
    /// A touch starts as a dot, as if the finger had already rested there for this long.
    private static let initialSpan: CFTimeInterval = 3.0 / 60.0
    /// The tail end moves along the path at `span / retractionTime - retractionLag` seconds of
    /// path per second, and never slower than `slowestRetraction`.
    private static let retractionTime: CFTimeInterval = 0.5
    private static let retractionLag = 0.15
    private static let slowestRetraction = 1.0 / 3.0
    /// How long a trail that has settled under a moving finger takes to retract at that pace.
    private static let settledRetraction =
        retractionTime * (log(1 / slowestRetraction) + 1 + retractionLag / slowestRetraction)
    /// The duration setting at which the pace is the one above.
    private static let referenceDuration: TimeInterval = 0.3

    /// Distance between two points of the outline along a fast stroke.
    private static let outlineStep: CGFloat = 3.0
    private static let maximumOutlinePoints = 600

    private var trails: [Int: Trail] = [:]
    /// Trails whose finger has lifted.
    private var fading: [Trail] = []
    private var displayLink: CADisplayLink?

    init() {
        super.init(frame: .zero)
        backgroundColor = .clear
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            (Array(trails.values) + fading).forEach { $0.shape.removeFromSuperlayer() }
            trails = [:]
            fading = []
            displayLink?.invalidate()
            displayLink = nil
        }
    }

    /// How the duration setting changes the trail: the tail end is `slowdown` times slower than it
    /// has always been, and every span of the trail is `scale` times what it was.
    private static func pace() -> (slowdown: Double, scale: Double) {
        let duration = max(QuickPathStyle.duration, 0.1)
        if duration != pacedDuration {
            pacedDuration = duration
            // A longer duration adds its excess to the time a settled trail takes to retract. A
            // shorter one cannot speed the tail end up, which has to stay slower than the finger:
            // the trail is shorter in proportion instead.
            let wanted = settledRetraction + max(duration - referenceDuration, 0)
            // Slowed down, a settled trail retracts in
            // `slowdown * retractionTime * (log(slowdown / slowestRetraction) + rest)` seconds.
            let rest = 1 + retractionLag / slowestRetraction
            var slowdown = 1.0
            for _ in 0..<12 {
                let time = slowdown * retractionTime * (log(slowdown / slowestRetraction) + rest)
                let slope = retractionTime * (log(slowdown / slowestRetraction) + rest + 1)
                slowdown = max(slowdown - (time - wanted) / slope, 1)
            }
            currentPace = (slowdown, min(duration / referenceDuration, 1))
        }
        return currentPace
    }

    private static var pacedDuration: TimeInterval = 0
    private static var currentPace = (slowdown: 1.0, scale: 1.0)

    /// The easing of the touch circle's animations, `cubic-bezier(0.42, 0, 0.58, 1)`.
    private static func easeInEaseOut(_ progress: Double) -> Double {
        var t = progress
        for _ in 0..<6 {
            let u = 1 - t
            let x = 3 * u * u * t * 0.42 + 3 * u * t * t * 0.58 + t * t * t
            let slope = 3 * u * u * 0.42 + 6 * u * t * 0.16 + 3 * t * t * 0.42
            if slope < 1e-6 { break }
            t = min(max(t - (x - progress) / slope, 0), 1)
        }
        return 3 * (1 - t) * t * t + t * t * t
    }

    // MARK: - Touches

    func touchBegan(_ id: Int, at point: CGPoint, time: CFTimeInterval) {
        trails[id]?.shape.removeFromSuperlayer()

        let trail = Trail(Sample(point: point, time: time), span: Self.initialSpan * Self.pace().scale)
        trail.shape.fillColor = QuickPathStyle.fillColor.withAlphaComponent(1).cgColor
        trail.shape.opacity = Float(QuickPathStyle.fillColor.cgColor.alpha)
        trail.shape.actions = ["path": NSNull(), "opacity": NSNull()]
        layer.addSublayer(trail.shape)
        trails[id] = trail
        update(trail, at: CACurrentMediaTime())
        startDisplayLink()
    }

    /// One touch event: the finger went through `points`, oldest first, and is at the last now.
    func touchMoved(_ id: Int, through points: [CGPoint], time: CFTimeInterval) {
        guard let trail = trails[id] else { return }
        if time > trail.sampledAt, !points.isEmpty {
            let step = Self.sampleInterval / Double(points.count)
            for point in points {
                trail.samples.append(Sample(point: point, time: trail.samples[trail.samples.count - 1].time + step))
            }
            trail.sampledAt = time
        }
        update(trail, at: CACurrentMediaTime())
        startDisplayLink()
    }

    func touchEnded(_ id: Int, at point: CGPoint, time: CFTimeInterval) {
        guard let trail = trails[id] else { return }
        touchMoved(id, through: [point], time: time)
        trails[id] = nil

        let duration = QuickPathStyle.duration
        guard duration > 0 else {
            trail.shape.removeFromSuperlayer()
            return
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = trail.shape.opacity
        fade.toValue = 0
        fade.duration = duration
        fade.timingFunction = CAMediaTimingFunction(name: .easeIn)
        trail.shape.opacity = 0
        trail.shape.add(fade, forKey: "fade")
        trail.lift = (CACurrentMediaTime(), trail.span, duration)
        fading.append(trail)
    }

    // MARK: - Frames

    private func startDisplayLink() {
        if displayLink == nil {
            let link = CADisplayLink(target: self, selector: #selector(displayLinkDidFire(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            displayLink = link
        }
        displayLink?.isPaused = false
    }

    @objc private func displayLinkDidFire(_ link: CADisplayLink) {
        let now = link.targetTimestamp
        var moving = false
        for trail in trails.values {
            update(trail, at: now)
            moving = moving || trail.span > 0
        }
        fading.removeAll { trail in
            update(trail, at: now)
            guard let lift = trail.lift, now < lift.time + lift.duration, trail.span > 0 else {
                trail.shape.removeFromSuperlayer()
                return true
            }
            return false
        }
        // A finger that rests keeps its trail object, but there is nothing left to move.
        if !moving && fading.isEmpty {
            link.isPaused = true
        }
    }

    /// Moves the tail end of the trail forward to where it is at `now` and redraws the trail.
    private func update(_ trail: Trail, at now: CFTimeInterval) {
        let pace = Self.pace()
        // The span at which the speed would be zero, and the one below which it is the slowest.
        let rest = Self.retractionLag * Self.retractionTime * pace.scale
        let slow = (Self.retractionLag + Self.slowestRetraction) * Self.retractionTime * pace.scale
        let time = Self.retractionTime * pace.scale * pace.slowdown

        var elapsed = max(now - trail.updatedAt, 0)
        var span = max(trail.span, 0)
        trail.updatedAt = max(now, trail.updatedAt)
        if span > slow {
            let untilSlow = time * log((span - rest) / (slow - rest))
            if elapsed < untilSlow {
                span = rest + (span - rest) * exp(-elapsed / time)
                elapsed = 0
            } else {
                span = slow
                elapsed -= untilSlow
            }
        }
        span = max(span - elapsed * Self.slowestRetraction / pace.slowdown, 0)
        if let lift = trail.lift {
            let progress = min(max((now - lift.time) / lift.duration, 0), 1)
            span = min(span, lift.span * (1 - Self.easeInEaseOut(progress)))
        }
        trail.span = span

        while trail.samples.count > 3, trail.samples[2].time <= trail.tailTime {
            trail.samples.removeFirst()
        }
        trail.shape.path = trail.span > 0 ? outline(of: trail) : nil
    }

    // MARK: - Shape

    /// The trail as a filled outline: its width grows evenly with time from nothing at `tailTime`
    /// to `QuickPathStyle.width` on either side at the newest sample, where a circle closes it.
    private func outline(of trail: Trail) -> CGPath {
        let samples = trail.samples
        let tailTime = trail.tailTime
        let widthPerSecond = QuickPathStyle.width / CGFloat(trail.span + Self.sampleInterval * Self.pace().scale)

        // The centre line: a smooth curve through the samples, cut off at the tail end.
        var centres: [CGPoint] = []
        var widths: [CGFloat] = []
        func append(_ point: CGPoint, _ time: CFTimeInterval) {
            let width = max(CGFloat(time - tailTime), 0) * widthPerSecond
            if let last = centres.last, abs(last.x - point.x) < 0.01, abs(last.y - point.y) < 0.01 {
                // The finger rested here: the later, wider moment covers the earlier ones.
                widths[widths.count - 1] = max(widths[widths.count - 1], width)
            } else {
                centres.append(point)
                widths.append(width)
            }
        }

        if samples[0].time >= tailTime {
            append(samples[0].point, samples[0].time)
        }
        let maximumSteps = max(1, min(16, Self.maximumOutlinePoints / samples.count))
        for index in 1 ..< samples.count {
            let start = samples[index - 1], end = samples[index]
            guard end.time > tailTime else { continue }
            let curve = Curve(from: start.point, to: end.point,
                              before: index >= 2 ? samples[index - 2].point : nil,
                              after: index + 1 < samples.count ? samples[index + 1].point : nil)
            let steps = min(max(Int((curve.length / Self.outlineStep).rounded(.up)), 1), maximumSteps)
            let first = max(CGFloat((tailTime - start.time) / (end.time - start.time)), 0)
            if first > 0 {
                append(curve.point(at: first), tailTime)
            }
            for step in 1 ... steps {
                let t = CGFloat(step) / CGFloat(steps)
                if t > first {
                    append(curve.point(at: t), start.time + (end.time - start.time) * Double(t))
                }
            }
        }

        let path = CGMutablePath()
        let head = samples[samples.count - 1].point
        let headWidth = CGFloat(trail.span) * widthPerSecond

        // Every piece is wound the same way, so that overlapping pieces fill as one area.
        func addTriangle(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) {
            let area = (b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)
            guard area != 0 else { return }
            path.move(to: a)
            path.addLine(to: area > 0 ? b : c)
            path.addLine(to: area > 0 ? c : b)
            path.closeSubpath()
        }

        var left = CGPoint.zero, right = CGPoint.zero
        for index in centres.indices {
            let previous = centres[max(index - 1, 0)], next = centres[min(index + 1, centres.count - 1)]
            let length = hypot(next.x - previous.x, next.y - previous.y)
            let side = length > 0
                ? CGVector(dx: -(next.y - previous.y) / length * widths[index],
                           dy: (next.x - previous.x) / length * widths[index])
                : .zero
            let newLeft = CGPoint(x: centres[index].x + side.dx, y: centres[index].y + side.dy)
            let newRight = CGPoint(x: centres[index].x - side.dx, y: centres[index].y - side.dy)
            if index > 0 {
                addTriangle(left, newLeft, newRight)
                addTriangle(left, newRight, right)
            }
            left = newLeft
            right = newRight
        }
        if headWidth > 0 {
            path.addArc(center: head, radius: headWidth, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
            path.closeSubpath()
        }
        return path
    }

    /// The path between two samples: a curve that leaves `start` and reaches `end` in the direction
    /// of their neighbours, so that consecutive pieces join without a corner.
    private struct Curve {
        let start: CGPoint, startControl: CGPoint, endControl: CGPoint, end: CGPoint
        let length: CGFloat

        init(from start: CGPoint, to end: CGPoint, before: CGPoint?, after: CGPoint?) {
            let length = hypot(end.x - start.x, end.y - start.y)

            // A tangent longer than the piece itself would make the curve overshoot or loop.
            func tangent(from: CGPoint, to: CGPoint, halved: Bool) -> CGVector {
                var vector = CGVector(dx: to.x - from.x, dy: to.y - from.y)
                if halved {
                    vector.dx /= 2
                    vector.dy /= 2
                }
                let magnitude = hypot(vector.dx, vector.dy)
                if magnitude > length, magnitude > 0 {
                    vector.dx *= length / magnitude
                    vector.dy *= length / magnitude
                }
                return vector
            }
            let startTangent = tangent(from: before ?? start, to: end, halved: before != nil)
            let endTangent = tangent(from: start, to: after ?? end, halved: after != nil)
            self.start = start
            self.end = end
            self.length = length
            startControl = CGPoint(x: start.x + startTangent.dx / 3, y: start.y + startTangent.dy / 3)
            endControl = CGPoint(x: end.x - endTangent.dx / 3, y: end.y - endTangent.dy / 3)
        }

        func point(at t: CGFloat) -> CGPoint {
            let u = 1 - t
            let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
            return CGPoint(x: a * start.x + b * startControl.x + c * endControl.x + d * end.x,
                           y: a * start.y + b * startControl.y + c * endControl.y + d * end.y)
        }
    }
}

extension UIWindow {

    @objc
    public func sendQuickPathEvent(_ event: UIEvent) {
        guard let view = rootViewController?.view as? QuickPathEffectView else { return }
        event.allTouches?
        .filter { $0.type == .direct }
        .forEach {
            let id = $0.hash
            let location = quickPathLocation(of: $0)
            switch $0.phase {
            case .began: view.touchBegan(id, at: location, time: $0.timestamp)
            case .moved:
                // The screen may have sampled the finger more often than events are delivered.
                let touch = $0
                let earlier = (event.coalescedTouches(for: touch) ?? [])
                    .filter { $0.timestamp < touch.timestamp }
                    .map { quickPathLocation(of: $0) }
                view.touchMoved(id, through: earlier + [location], time: touch.timestamp)
            case .stationary: view.touchMoved(id, through: [location], time: $0.timestamp)
            case .cancelled, .ended: view.touchEnded(id, at: location, time: $0.timestamp)
            case .regionEntered, .regionMoved, .regionExited: break
            @unknown default: break
            }
        }
    }

    @objc
    public func setQuickPathFillColor(_ color: UIColor) {
        QuickPathStyle.fillColor = color
    }

    @objc
    public func setQuickPathFillWidth(_ width: CGFloat) {
        QuickPathStyle.width = width
    }

    @objc
    public func setQuickPathAnimationDuration(_ duration: TimeInterval) {
        QuickPathStyle.duration = duration
    }

    private func quickPathLocation(of uiTouch: UITouch) -> CGPoint {
        let o = _windowInterfaceOrientation()
        let fixedSpace = screen.fixedCoordinateSpace.bounds
        let fixedWidth = fixedSpace.width
        let fixedHeight = fixedSpace.height
        var a = uiTouch.location(in: nil)
        let b = a
        switch (o) {
            case .portrait:
                break
            case .portraitUpsideDown:
                a.x = fixedWidth - b.x
                a.y = fixedHeight - b.y
                break
            case .landscapeLeft:
                a.x = fixedHeight - b.y
                a.y = b.x
                break
            case .landscapeRight:
                a.x = b.y
                a.y = fixedWidth - b.x
                break
            default:
                break
        }
        return a
    }
}
