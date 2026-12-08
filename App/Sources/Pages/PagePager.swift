import SwiftUI
import UIKit

/// Horizontal paging between pages that wraps at the ends (swiping past the last page shows the first). Built on
/// `UIPageViewController`, whose scroll view leaves sliders and lists inside a page their own gestures. Every touch
/// inside is reported (for the idle return) without being taken from the page.
struct PagePager<Page: View>: UIViewControllerRepresentable {
    /// Identifies the pages; a change rebuilds the shown page.
    let pageIDs: [String]
    let index: Int
    /// Turns to another page with the slide (off with e-ink).
    var animates = true
    let onSwipe: (Int) -> Void
    let onTouch: () -> Void
    @ViewBuilder let page: (Int) -> Page

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let controller = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal)
        controller.dataSource = context.coordinator
        controller.delegate = context.coordinator
        controller.view.backgroundColor = .clear
        let observer = TouchObserver { [weak coordinator = context.coordinator] in coordinator?.parent.onTouch() }
        controller.view.addGestureRecognizer(observer)
        if !pageIDs.isEmpty {
            controller.setViewControllers([context.coordinator.makePage(index)], direction: .forward, animated: false)
        }
        return controller
    }

    func updateUIViewController(_ controller: UIPageViewController, context: Context) {
        let coordinator = context.coordinator
        let previous = coordinator.parent
        coordinator.parent = self
        guard !pageIDs.isEmpty else { return }
        let shown = controller.viewControllers?.first as? PageController
        let sameLayout = previous.pageIDs == pageIDs
        if let shown, sameLayout, shown.index == index {
            shown.rootView = AnyView(page(index)) // the same page with fresh content
            return
        }
        // Another page (a dot, the overview, the idle return) or another layout.
        let count = pageIDs.count
        let forward: Bool
        if let shown, sameLayout {
            let ahead = (index - shown.index + count) % count
            forward = ahead <= count / 2
        } else {
            forward = true
        }
        let animated = animates && sameLayout && shown != nil && !UIAccessibility.isReduceMotionEnabled
        controller.setViewControllers([coordinator.makePage(index)], direction: forward ? .forward : .reverse,
                                      animated: animated)
    }

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        var parent: PagePager

        init(_ parent: PagePager) { self.parent = parent }

        func makePage(_ index: Int) -> PageController {
            let controller = PageController(rootView: AnyView(parent.page(index)))
            controller.index = index
            controller.view.backgroundColor = .clear
            return controller
        }

        // A new controller every time: with two pages the same page is both before and after the shown one.
        func pageViewController(_ pvc: UIPageViewController, viewControllerBefore vc: UIViewController) -> UIViewController? {
            neighbour(of: vc, step: -1)
        }

        func pageViewController(_ pvc: UIPageViewController, viewControllerAfter vc: UIViewController) -> UIViewController? {
            neighbour(of: vc, step: 1)
        }

        private func neighbour(of vc: UIViewController, step: Int) -> UIViewController? {
            let count = parent.pageIDs.count
            guard count > 1, let current = vc as? PageController else { return nil }
            return makePage((current.index + step + count) % count)
        }

        func pageViewController(_ pvc: UIPageViewController, didFinishAnimating finished: Bool,
                                previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
            guard completed, let shown = pvc.viewControllers?.first as? PageController else { return }
            parent.onSwipe(shown.index)
        }
    }
}

final class PageController: UIHostingController<AnyView> {
    var index = 0
}

/// Reports the start of every touch and never recognizes, so the touch still reaches the page.
private final class TouchObserver: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private let onTouch: () -> Void

    init(onTouch: @escaping () -> Void) {
        self.onTouch = onTouch
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        onTouch()
        state = .failed
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}
