import NPCore
import NPTheme
import Observation
import SwiftUI
import UIKit

/// The pages of the PDF as pictures: which one is showing, and the pictures.
@MainActor
@Observable
final class OriginalPages {
    let documentID: String
    private(set) var page = 1
    /// Counts up when the app (not a finger) wants another page.
    private(set) var wish = 0
    @ObservationIgnored private let pictures = NSCache<NSNumber, UIImage>()

    init(documentID: String) {
        self.documentID = documentID
        pictures.countLimit = 8
    }

    func show(page n: Int) {
        page = n
        wish += 1
    }

    func turn(_ by: Int) { show(page: max(1, page + by)) }

    /// A finger turned the page.
    func turned(to n: Int) { if page != n { page = n } }

    func picture(_ n: Int, _ api: any NeuroPalAPI) async throws -> UIImage {
        if let hit = pictures.object(forKey: NSNumber(value: n)) { return hit }
        let data = try await api.pageImage(documentID: documentID, page: n)
        // Decoded here, not when it is first drawn.
        guard let image = await Task.detached(priority: .userInitiated, operation: { UIImage(data: data)?.preparingForDisplay() }).value else { throw APIError.decoding("page") }
        pictures.setObject(image, forKey: NSNumber(value: n))
        return image
    }
}

/// Paged, with pinch and double-tap zoom.
struct OriginalPagesView: UIViewControllerRepresentable {
    let session: ReaderSession
    let pages: OriginalPages
    let bottom: CGFloat
    @Environment(\.npTheme) private var theme

    func makeCoordinator() -> Coordinator { Coordinator(session: session, pages: pages) }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let c = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal, options: [.interPageSpacing: 16])
        c.dataSource = context.coordinator
        c.delegate = context.coordinator
        context.coordinator.theme = theme
        context.coordinator.bottom = bottom
        context.coordinator.shown = pages.wish
        c.setViewControllers([context.coordinator.controller(pages.page)], direction: .forward, animated: false)
        return c
    }

    func updateUIViewController(_ c: UIPageViewController, context: Context) {
        let k = context.coordinator
        k.theme = theme
        k.bottom = bottom
        guard k.shown != pages.wish else { return }
        k.shown = pages.wish
        let old = (c.viewControllers?.first as? PagePictureController)?.number ?? 0
        let next = min(max(1, pages.page), k.count)
        guard next != old else { return }
        c.setViewControllers([k.controller(next)], direction: next > old ? .forward : .reverse, animated: theme.animates && abs(next - old) == 1)
        Task { @MainActor in
            pages.turned(to: next)
            session.originalShowed(page: next)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        let session: ReaderSession
        let pages: OriginalPages
        var theme = NPTheme.classic
        var bottom: CGFloat = 48
        var shown = -1

        init(session: ReaderSession, pages: OriginalPages) {
            self.session = session
            self.pages = pages
        }

        var count: Int { max(1, session.document?.pageCount ?? 1) }

        func controller(_ n: Int) -> PagePictureController {
            PagePictureController(number: n, count: count, bottom: bottom, theme: theme, load: { [pages, session] in try await pages.picture(n, session.api) },
                                  tapped: { [session] side in
                                      if session.skimming { session.skimming = false } else if side == 0 { session.skimming = true } else { session.press(.turn(side)) }
                                  })
        }

        func pageViewController(_ c: UIPageViewController, viewControllerBefore v: UIViewController) -> UIViewController? {
            (v as? PagePictureController).flatMap { $0.number > 1 ? controller($0.number - 1) : nil }
        }

        func pageViewController(_ c: UIPageViewController, viewControllerAfter v: UIViewController) -> UIViewController? {
            (v as? PagePictureController).flatMap { $0.number < count ? controller($0.number + 1) : nil }
        }

        func pageViewController(_ c: UIPageViewController, didFinishAnimating finished: Bool, previousViewControllers: [UIViewController], transitionCompleted: Bool) {
            guard transitionCompleted, let n = (c.viewControllers?.first as? PagePictureController)?.number else { return }
            pages.turned(to: n)
            session.originalShowed(page: n)
        }
    }
}

/// One page: grey while it loads, then the picture, to be zoomed.
final class PagePictureController: UIViewController, UIScrollViewDelegate {
    let number: Int
    private let count: Int
    private let bottom: CGFloat
    private let theme: NPTheme
    private let load: @MainActor () async throws -> UIImage
    /// -1 left, 1 right, 0 middle.
    private let tapped: @MainActor (Int) -> Void
    private let scroll = UIScrollView()
    private let picture = UIImageView()
    private let message = UIButton(type: .system)
    private var task: Task<Void, Never>?

    init(number: Int, count: Int, bottom: CGFloat, theme: NPTheme, load: @escaping @MainActor () async throws -> UIImage, tapped: @escaping @MainActor (Int) -> Void) {
        self.number = number
        self.count = count
        self.bottom = bottom
        self.theme = theme
        self.load = load
        self.tapped = tapped
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        scroll.delegate = self
        scroll.maximumZoomScale = 5
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        picture.contentMode = .scaleAspectFit
        picture.isAccessibilityElement = true
        picture.accessibilityLabel = "Page \(number) of \(count), as a picture"
        picture.accessibilityTraits = .image
        picture.backgroundColor = UIColor(theme.surfaceContainer)
        scroll.addSubview(picture)
        view.addSubview(scroll)
        message.isHidden = true
        message.titleLabel?.numberOfLines = 0
        message.titleLabel?.textAlignment = .center
        message.titleLabel?.font = .preferredFont(forTextStyle: .body)
        message.tintColor = UIColor(theme.accentText)
        message.addAction(UIAction { [weak self] _ in self?.start() }, for: .touchUpInside)
        view.addSubview(message)

        let double = UITapGestureRecognizer(target: self, action: #selector(doubleTapped))
        double.numberOfTapsRequired = 2
        let single = UITapGestureRecognizer(target: self, action: #selector(singleTapped))
        single.require(toFail: double)
        scroll.addGestureRecognizer(double)
        scroll.addGestureRecognizer(single)
        start()
    }

    private func start() {
        message.isHidden = true
        task?.cancel()
        task = Task { [weak self, load] in
            do {
                let image = try await load()
                guard let self, !Task.isCancelled else { return }
                self.picture.image = image
                self.picture.backgroundColor = .clear
                self.view.setNeedsLayout()
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.message.setTitle((error as? APIError) == .offline ? "This page isn’t on this device. Connect, then tap to try again." : "This page couldn’t be loaded. Tap to try again.", for: .normal)
                self.message.isHidden = false
            }
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        scroll.zoomScale = 1
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let safe = view.safeAreaInsets
        let room = CGRect(x: 0, y: safe.top, width: view.bounds.width, height: max(100, view.bounds.height - safe.top - safe.bottom - bottom))
        if scroll.frame != view.bounds {
            scroll.zoomScale = 1
            scroll.frame = view.bounds
        }
        message.frame = room.insetBy(dx: 32, dy: 60)
        guard scroll.zoomScale == 1 else { return }
        let size = picture.image?.size ?? CGSize(width: 210, height: 297)
        let k = min(room.width / size.width, room.height / size.height)
        let fit = CGSize(width: size.width * k, height: size.height * k)
        picture.frame = CGRect(x: (room.width - fit.width) / 2, y: room.minY + (room.height - fit.height) / 2, width: fit.width, height: fit.height)
        scroll.contentSize = view.bounds.size
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }

    func scrollViewDidZoom(_ s: UIScrollView) {
        // In the middle while it is smaller than the screen.
        let x = max(0, (s.bounds.width - picture.frame.width) / 2)
        let y = max(0, (s.bounds.height - picture.frame.height) / 2)
        if s.zoomScale > 1 { picture.frame.origin = CGPoint(x: x, y: y) }
    }

    @objc private func doubleTapped(_ g: UITapGestureRecognizer) {
        if scroll.zoomScale > 1.05 {
            scroll.setZoomScale(1, animated: theme.animates)
            return
        }
        let at = g.location(in: picture)
        let w = scroll.bounds.width / 2.4
        let h = scroll.bounds.height / 2.4
        scroll.zoom(to: CGRect(x: at.x - w / 2, y: at.y - h / 2, width: w, height: h), animated: theme.animates)
    }

    @objc private func singleTapped(_ g: UITapGestureRecognizer) {
        let x = g.location(in: view).x / max(1, view.bounds.width)
        tapped(scroll.zoomScale > 1.05 || UIAccessibility.isVoiceOverRunning ? 0 : x < 0.22 ? -1 : x > 0.78 ? 1 : 0)
    }
}
