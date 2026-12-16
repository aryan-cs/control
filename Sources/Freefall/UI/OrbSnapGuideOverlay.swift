import AppKit

/// A single active snap guide line in Cocoa screen coordinates.
struct OrbSnapGuide: Equatable {
    enum Axis { case vertical, horizontal }
    let axis: Axis
    /// Screen-space X (for `.vertical`) or Y (for `.horizontal`) where the guide line is drawn.
    let position: CGFloat
}

/// Computes Google Slides-style magnetic snap targets for the textless orb against a screen's visible frame.
enum OrbSnapCalculator {
    static let edgeMargin: CGFloat = 20
    static let snapThreshold: CGFloat = 18

    struct Result {
        let center: CGPoint
        let guides: [OrbSnapGuide]
    }

    static func snap(center: CGPoint, orbRadius: CGFloat, in visibleFrame: NSRect) -> Result {
        var snappedX = center.x
        var snappedY = center.y
        var guides: [OrbSnapGuide] = []

        // Vertical lines (snap center.x): screen horizontal center, left edge, right edge.
        let verticalCandidates: [(centerX: CGFloat, guideX: CGFloat)] = [
            (visibleFrame.midX, visibleFrame.midX),
            (visibleFrame.minX + edgeMargin + orbRadius, visibleFrame.minX + edgeMargin),
            (visibleFrame.maxX - edgeMargin - orbRadius, visibleFrame.maxX - edgeMargin),
        ]
        if let best = verticalCandidates.min(by: { abs($0.centerX - center.x) < abs($1.centerX - center.x) }),
           abs(best.centerX - center.x) <= snapThreshold {
            snappedX = best.centerX
            guides.append(OrbSnapGuide(axis: .vertical, position: best.guideX))
        }

        // Horizontal lines (snap center.y): screen vertical center, top edge, bottom edge.
        let horizontalCandidates: [(centerY: CGFloat, guideY: CGFloat)] = [
            (visibleFrame.midY, visibleFrame.midY),
            (visibleFrame.maxY - edgeMargin - orbRadius, visibleFrame.maxY - edgeMargin),
            (visibleFrame.minY + edgeMargin + orbRadius, visibleFrame.minY + edgeMargin),
        ]
        if let best = horizontalCandidates.min(by: { abs($0.centerY - center.y) < abs($1.centerY - center.y) }),
           abs(best.centerY - center.y) <= snapThreshold {
            snappedY = best.centerY
            guides.append(OrbSnapGuide(axis: .horizontal, position: best.guideY))
        }

        return Result(center: CGPoint(x: snappedX, y: snappedY), guides: guides)
    }
}

/// Lightweight click-through overlay that draws crisp alignment guide lines while Shift-dragging the orb.
@MainActor
final class OrbSnapGuideOverlay {
    private var window: NSWindow?
    private let guideView = OrbSnapGuideView()

    func show(guides: [OrbSnapGuide], on screen: NSScreen) {
        guard !guides.isEmpty else {
            hide()
            return
        }
        let win: NSWindow
        if let existing = window {
            win = existing
        } else {
            let created = NSWindow(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            created.isOpaque = false
            created.backgroundColor = .clear
            created.hasShadow = false
            created.ignoresMouseEvents = true
            created.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue - 1)
            created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            created.isReleasedWhenClosed = false
            created.contentView = guideView
            window = created
            win = created
        }

        if win.frame != screen.frame {
            win.setFrame(screen.frame, display: false)
        }
        guideView.screenOrigin = screen.frame.origin
        guideView.guides = guides
        if !win.isVisible {
            win.orderFrontRegardless()
        }
    }

    func hide() {
        guideView.guides = []
        window?.orderOut(nil)
    }
}

private final class OrbSnapGuideView: NSView {
    var screenOrigin: NSPoint = .zero
    var guides: [OrbSnapGuide] = [] {
        didSet {
            if guides != oldValue {
                needsDisplay = true
            }
        }
    }

    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard !guides.isEmpty else { return }
        let accent = NSColor.controlAccentColor

        for guide in guides {
            let lineRect: NSRect
            let glowRect: NSRect
            switch guide.axis {
            case .vertical:
                let x = (guide.position - screenOrigin.x).rounded()
                lineRect = NSRect(x: x - 0.5, y: 0, width: 1, height: bounds.height)
                glowRect = NSRect(x: x - 2, y: 0, width: 4, height: bounds.height)
            case .horizontal:
                let y = (guide.position - screenOrigin.y).rounded()
                lineRect = NSRect(x: 0, y: y - 0.5, width: bounds.width, height: 1)
                glowRect = NSRect(x: 0, y: y - 2, width: bounds.width, height: 4)
            }

            accent.withAlphaComponent(0.22).setFill()
            glowRect.fill()

            accent.withAlphaComponent(0.88).setFill()
            lineRect.fill()
        }
    }
}
