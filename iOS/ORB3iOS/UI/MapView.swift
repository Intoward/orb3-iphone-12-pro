import MetalKit
import SwiftUI

/// SwiftUI wrapper around the Metal map renderer with orbit gestures:
/// drag = orbit, pinch = zoom, two-finger drag = pan, double tap = recenter & follow.
struct MapView: UIViewRepresentable {
    let model: MapModel
    var interactive = true

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.isOpaque = true
        view.framebufferOnly = true
        view.enableSetNeedsDisplay = false
        view.isPaused = false
        if let renderer = MapRenderer(view: view, model: model) {
            context.coordinator.renderer = renderer
            view.delegate = renderer
        }
        if interactive {
            let c = context.coordinator
            let orbit = UIPanGestureRecognizer(target: c, action: #selector(Coordinator.orbit(_:)))
            orbit.maximumNumberOfTouches = 1
            let pan = UIPanGestureRecognizer(target: c, action: #selector(Coordinator.pan(_:)))
            pan.minimumNumberOfTouches = 2
            let pinch = UIPinchGestureRecognizer(target: c, action: #selector(Coordinator.pinch(_:)))
            let doubleTap = UITapGestureRecognizer(target: c, action: #selector(Coordinator.recenter))
            doubleTap.numberOfTapsRequired = 2
            for g in [orbit, pan, pinch, doubleTap] as [UIGestureRecognizer] {
                g.delegate = c
                view.addGestureRecognizer(g)
            }
        }
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {}

    static func dismantleUIView(_ view: MTKView, coordinator: Coordinator) {
        view.isPaused = true
        view.delegate = nil
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var renderer: MapRenderer?

        @objc func orbit(_ g: UIPanGestureRecognizer) {
            let d = g.translation(in: g.view)
            renderer?.orbit(dx: Float(d.x), dy: Float(d.y))
            g.setTranslation(.zero, in: g.view)
        }

        @objc func pan(_ g: UIPanGestureRecognizer) {
            let d = g.translation(in: g.view)
            renderer?.pan(dx: Float(d.x), dy: Float(d.y))
            g.setTranslation(.zero, in: g.view)
        }

        @objc func pinch(_ g: UIPinchGestureRecognizer) {
            renderer?.zoom(by: Float(g.scale))
            g.scale = 1
        }

        @objc func recenter() {
            renderer?.resetView()
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            // Pinch and two-finger pan together; one-finger orbit stays exclusive.
            (g is UIPinchGestureRecognizer && other is UIPanGestureRecognizer) ||
                (g is UIPanGestureRecognizer && other is UIPinchGestureRecognizer)
        }
    }
}
