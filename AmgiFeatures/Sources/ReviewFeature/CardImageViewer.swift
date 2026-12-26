//
//  CardImageViewer.swift
//  ReviewFeature
//
//  Created by Amgi Contributors.
//

import AmgiCardWeb
import Foundation
import ImageIO
import SwiftUI
import UIKit
import WebKit

/// Trusted image target for the full-screen zoom viewer.
enum CardImageSource: Identifiable, Equatable, Sendable {
    case localFile(id: String, url: URL, alt: String)
    case dataURL(id: String, raw: String, alt: String)
    case remoteURL(id: String, url: URL, alt: String)

    var id: String {
        switch self {
        case .localFile(let id, _, _),
             .dataURL(let id, _, _),
             .remoteURL(let id, _, _):
            id
        }
    }

    var alt: String {
        switch self {
        case .localFile(_, _, let alt),
             .dataURL(_, _, let alt),
             .remoteURL(_, _, let alt):
            alt
        }
    }

    static func local(url: URL, alt: String = "") -> CardImageSource {
        .localFile(id: "file:\(url.path)", url: url, alt: alt)
    }

    /// Resolves an image `src` reported from card JS. Rejects `file:`,
    /// `javascript:`, `about:`, and path-traversal attempts outside `mediaRoot`.
    static func resolveFromJS(src: String, alt: String, mediaRoot: URL?) -> CardImageSource? {
        let trimmed = src.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()

        if lower.hasPrefix("data:") {
            return .dataURL(id: "data:\(trimmed.hashValue)", raw: trimmed, alt: alt)
        }
        if lower.hasPrefix("file:") || lower.hasPrefix("javascript:") || lower.hasPrefix("about:") || lower.hasPrefix("blob:") {
            return nil
        }

        let parsedURL = URL(string: trimmed)
            ?? trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.union(.urlPathAllowed).union(.urlFragmentAllowed)).flatMap(URL.init(string:))
        guard let url = parsedURL else { return nil }

        if let scheme = url.scheme?.lowercased() {
            if scheme == "http" || scheme == "https" {
                return .remoteURL(id: "remote:\(url.absoluteString)", url: url, alt: alt)
            }
            if scheme == CardAssetPath.scheme {
                guard let resolved = CardAssetPath.resolve(url: url, mediaRoot: mediaRoot, bundleRoot: nil) else {
                    return nil
                }
                return .localFile(id: "media:\(resolved.path)", url: resolved, alt: alt)
            }
            return nil
        }

        guard let relativeURL = URL(string: trimmed, relativeTo: CardAssetPath.mediaBaseURL)?.absoluteURL,
              let resolved = CardAssetPath.resolve(url: relativeURL, mediaRoot: mediaRoot, bundleRoot: nil) else {
            return nil
        }
        return .localFile(id: "media:\(resolved.path)", url: resolved, alt: alt)
    }
}

private enum LoadedCardImage {
    case raster(UIImage)
    case svg(Data)
    case failed(String)
}

/// AnkiDroid-style full-screen photo viewer with smooth pinch-to-zoom (1×–8×),
/// double-tap zoom centered on the tap point, pan while zoomed, single-tap
/// chrome toggle, and swipe-down to dismiss.
struct CardImageViewerModal: View {
    let source: CardImageSource
    @Environment(\.dismiss) private var dismiss

    @State private var loaded: LoadedCardImage?
    @State private var chromeVisible = true
    @State private var zoomScale: CGFloat = 1
    @State private var resetZoomID = 0
    @State private var dragOffsetY: CGFloat = 0

    private var isZoomed: Bool { zoomScale > 1.05 }

    private var backdropOpacity: Double {
        let progress = min(max(Double(dragOffsetY) / 320.0, 0), 1)
        return 1.0 - progress * 0.65
    }

    var body: some View {
        ZStack {
            Color.black
                .opacity(backdropOpacity)
                .ignoresSafeArea()

            content
                .offset(y: dragOffsetY)

            if chromeVisible {
                chromeOverlay
                    .transition(.opacity)
            }
        }
        .statusBarHidden(!chromeVisible)
        .background {
            Button("Close Image") { dismiss() }
                .keyboardShortcut(.escape, modifiers: [])
                .opacity(0)
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .task(id: source.id) {
            loaded = nil
            zoomScale = 1
            dragOffsetY = 0
            loaded = await Self.loadImage(from: source)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch loaded {
        case .none:
            ProgressView()
                .tint(.white)
                .controlSize(.large)
        case .raster(let image):
            ZoomablePhotoScrollView(
                image: image,
                resetZoomID: resetZoomID,
                onSingleTap: {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        chromeVisible.toggle()
                    }
                },
                onZoomScaleChange: { scale in
                    zoomScale = scale
                },
                onDismissDrag: { offset in
                    if offset == 0 {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                            dragOffsetY = 0
                        }
                    } else {
                        dragOffsetY = offset
                    }
                },
                onDismissCommit: {
                    dismiss()
                }
            )
            .ignoresSafeArea()
        case .svg(let data):
            ZoomableSVGWebView(
                svgData: data,
                resetZoomID: resetZoomID,
                onSingleTap: {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        chromeVisible.toggle()
                    }
                },
                onZoomScaleChange: { scale in
                    zoomScale = scale
                }
            )
            .ignoresSafeArea()
        case .failed(let message):
            VStack(spacing: 12) {
                Image(systemName: "photo.badge.exclamationmark")
                    .font(.system(size: 40, weight: .regular))
                    .foregroundStyle(.white.opacity(0.8))
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.8))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                Button("Close") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .padding(.top, 4)
            }
        }
    }

    private var chromeOverlay: some View {
        VStack {
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(.black.opacity(0.55), in: Circle())
                        .overlay {
                            Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1)
                        }
                }
                .accessibilityLabel("Close image")

                Spacer()

                if isZoomed {
                    Button {
                        resetZoomID += 1
                    } label: {
                        HStack(spacing: 6) {
                            Text(String(format: "%.1f×", zoomScale))
                                .monospacedDigit()
                            Image(systemName: "arrow.down.right.and.arrow.up.left")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.55), in: Capsule())
                        .overlay {
                            Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 1)
                        }
                    }
                    .accessibilityLabel("Reset zoom")
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            Spacer()

            if !source.alt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(source.alt)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.92))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
            }
        }
    }

    // MARK: - Loading

    private static func loadImage(from source: CardImageSource) async -> LoadedCardImage {
        switch source {
        case .localFile(_, let url, _):
            let isSVGByExt = url.pathExtension.lowercased() == "svg"
            let data = try? await Task.detached(priority: .userInitiated) {
                try Data(contentsOf: url, options: .mappedIfSafe)
            }.value
            guard let data, !data.isEmpty else {
                return .failed("Couldn't load image file.")
            }
            return await decode(data: data, hintSVG: isSVGByExt)

        case .dataURL(_, let raw, _):
            guard let parsed = parseDataURL(raw) else {
                return .failed("Unsupported embedded image format.")
            }
            return await decode(data: parsed.data, hintSVG: parsed.isSVG)

        case .remoteURL(_, let url, _):
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                let mime = response.mimeType?.lowercased() ?? ""
                let isSVG = url.pathExtension.lowercased() == "svg" || mime.contains("svg")
                return await decode(data: data, hintSVG: isSVG)
            } catch {
                return .failed("Couldn't download image: \(error.localizedDescription)")
            }
        }
    }

    private static func decode(data: Data, hintSVG: Bool) async -> LoadedCardImage {
        if hintSVG || looksLikeSVG(data) {
            return .svg(data)
        }
        let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            if let decoded = UIImage(data: data) {
                return decoded.preparingForDisplay() ?? decoded
            }
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let cgImage = CGImageSourceCreateImageAtIndex(
                      source,
                      0,
                      [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
                  ) else {
                return nil
            }
            return UIImage(cgImage: cgImage)
        }.value
        guard let image else {
            return .failed("Couldn't decode image.")
        }
        return .raster(image)
    }

    private static func looksLikeSVG(_ data: Data) -> Bool {
        let prefix = String(decoding: data.prefix(256), as: UTF8.self).lowercased()
        return prefix.contains("<svg")
    }

    private static func parseDataURL(_ raw: String) -> (data: Data, isSVG: Bool)? {
        guard raw.lowercased().hasPrefix("data:"),
              let comma = raw.firstIndex(of: ",") else {
            return nil
        }
        let headerStart = raw.index(raw.startIndex, offsetBy: 5)
        let header = raw[headerStart..<comma].lowercased()
        let payload = String(raw[raw.index(after: comma)...])
        let isSVG = header.contains("image/svg+xml")

        if header.contains(";base64") {
            guard let data = Data(base64Encoded: payload, options: .ignoreUnknownCharacters) else {
                return nil
            }
            return (data, isSVG)
        }
        let decoded = payload.removingPercentEncoding ?? payload
        guard let data = decoded.data(using: .utf8) else {
            return nil
        }
        return (data, isSVG)
    }
}

// MARK: - Raster Zoom Scroll View

@MainActor
private struct ZoomablePhotoScrollView: UIViewRepresentable {
    let image: UIImage
    let resetZoomID: Int
    let onSingleTap: () -> Void
    let onZoomScaleChange: (CGFloat) -> Void
    let onDismissDrag: (CGFloat) -> Void
    let onDismissCommit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onSingleTap: onSingleTap,
            onZoomScaleChange: onZoomScaleChange,
            onDismissDrag: onDismissDrag,
            onDismissCommit: onDismissCommit
        )
    }

    func makeUIView(context: Context) -> ZoomablePhotoContainer {
        let scrollView = ZoomablePhotoContainer(image: image)
        scrollView.delegate = context.coordinator
        context.coordinator.scrollView = scrollView
        context.coordinator.attachGestures(to: scrollView)
        return scrollView
    }

    func updateUIView(_ scrollView: ZoomablePhotoContainer, context: Context) {
        context.coordinator.onSingleTap = onSingleTap
        context.coordinator.onZoomScaleChange = onZoomScaleChange
        context.coordinator.onDismissDrag = onDismissDrag
        context.coordinator.onDismissCommit = onDismissCommit

        scrollView.updateImageIfNeeded(image)
        if context.coordinator.lastResetZoomID != resetZoomID {
            context.coordinator.lastResetZoomID = resetZoomID
            scrollView.setZoomScale(1, animated: true)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        weak var scrollView: ZoomablePhotoContainer?
        var lastResetZoomID: Int = 0
        var onSingleTap: () -> Void
        var onZoomScaleChange: (CGFloat) -> Void
        var onDismissDrag: (CGFloat) -> Void
        var onDismissCommit: () -> Void

        private var dismissPan: UIPanGestureRecognizer?
        private var lastReportedScale: CGFloat = 1

        init(
            onSingleTap: @escaping () -> Void,
            onZoomScaleChange: @escaping (CGFloat) -> Void,
            onDismissDrag: @escaping (CGFloat) -> Void,
            onDismissCommit: @escaping () -> Void
        ) {
            self.onSingleTap = onSingleTap
            self.onZoomScaleChange = onZoomScaleChange
            self.onDismissDrag = onDismissDrag
            self.onDismissCommit = onDismissCommit
        }

        func attachGestures(to scrollView: ZoomablePhotoContainer) {
            let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
            doubleTap.numberOfTapsRequired = 2

            let singleTap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap))
            singleTap.numberOfTapsRequired = 1
            singleTap.require(toFail: doubleTap)

            let pan = UIPanGestureRecognizer(target: self, action: #selector(handleDismissPan(_:)))
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
            dismissPan = pan

            scrollView.addGestureRecognizer(doubleTap)
            scrollView.addGestureRecognizer(singleTap)
            scrollView.addGestureRecognizer(pan)
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            (scrollView as? ZoomablePhotoContainer)?.imageView
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            (scrollView as? ZoomablePhotoContainer)?.centerImageView()
            let scale = scrollView.zoomScale
            if abs(scale - lastReportedScale) >= 0.05 || (scale <= 1.02 && lastReportedScale > 1.02) {
                lastReportedScale = scale
                onZoomScaleChange(scale)
            }
        }

        func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
            lastReportedScale = scale
            onZoomScaleChange(scale)
        }

        @objc private func handleSingleTap() {
            onSingleTap()
        }

        @objc private func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
            guard let scrollView else { return }
            if scrollView.zoomScale > 1.05 {
                scrollView.setZoomScale(1, animated: true)
            } else {
                let targetScale: CGFloat = min(2.5, scrollView.maximumZoomScale)
                let point = recognizer.location(in: scrollView.imageView)
                let width = scrollView.bounds.width / targetScale
                let height = scrollView.bounds.height / targetScale
                let zoomRect = CGRect(
                    x: point.x - width * 0.5,
                    y: point.y - height * 0.5,
                    width: width,
                    height: height
                )
                scrollView.zoom(to: zoomRect, animated: true)
            }
        }

        @objc private func handleDismissPan(_ recognizer: UIPanGestureRecognizer) {
            guard let scrollView else { return }
            let translationY = max(0, recognizer.translation(in: scrollView).y)
            let velocityY = recognizer.velocity(in: scrollView).y

            switch recognizer.state {
            case .changed:
                onDismissDrag(translationY)
            case .ended:
                if translationY > 110 || velocityY > 650 {
                    onDismissCommit()
                } else {
                    onDismissDrag(0)
                }
            case .cancelled, .failed:
                onDismissDrag(0)
            default:
                break
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard gestureRecognizer === dismissPan, let scrollView else { return true }
            guard scrollView.zoomScale <= 1.02 else { return false }
            let minOffsetY = -scrollView.adjustedContentInset.top
            guard scrollView.contentOffset.y <= minOffsetY + 2 else { return false }
            let velocity = dismissPan?.velocity(in: scrollView) ?? .zero
            return velocity.y > 0 && abs(velocity.y) > abs(velocity.x) * 1.2
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            false
        }
    }
}

private final class ZoomablePhotoContainer: UIScrollView {
    let imageView: UIImageView
    private var lastBoundsSize: CGSize = .zero
    private var currentImage: UIImage

    init(image: UIImage) {
        self.currentImage = image
        self.imageView = UIImageView(image: image)
        super.init(frame: .zero)

        backgroundColor = .clear
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        bouncesZoom = true
        decelerationRate = .fast
        minimumZoomScale = 1
        maximumZoomScale = 8

        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true
        addSubview(imageView)
    }

    required init?(coder: NSCoder) {
        fatalError()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != lastBoundsSize, bounds.width > 0, bounds.height > 0 {
            lastBoundsSize = bounds.size
            if zoomScale <= 1.02 {
                relayoutImage(resetZoom: true)
            }
        }
        centerImageView()
    }

    func updateImageIfNeeded(_ image: UIImage) {
        guard currentImage !== image else { return }
        currentImage = image
        imageView.image = image
        relayoutImage(resetZoom: true)
    }

    func centerImageView() {
        var frame = imageView.frame
        frame.origin.x = frame.width < bounds.width ? (bounds.width - frame.width) * 0.5 : 0
        frame.origin.y = frame.height < bounds.height ? (bounds.height - frame.height) * 0.5 : 0
        imageView.frame = frame
    }

    private func relayoutImage(resetZoom: Bool) {
        guard bounds.width > 0, bounds.height > 0,
              currentImage.size.width > 0, currentImage.size.height > 0 else { return }
        let widthScale = bounds.width / currentImage.size.width
        let heightScale = bounds.height / currentImage.size.height
        let fitScale = min(widthScale, heightScale)
        let fittedSize = CGSize(
            width: currentImage.size.width * fitScale,
            height: currentImage.size.height * fitScale
        )
        if resetZoom, zoomScale != 1 {
            setZoomScale(1, animated: false)
        }
        imageView.frame = CGRect(origin: .zero, size: fittedSize)
        contentSize = fittedSize
        centerImageView()
    }
}

// MARK: - SVG Fallback Viewer (sandboxed, JS disabled)

@MainActor
private struct ZoomableSVGWebView: UIViewRepresentable {
    let svgData: Data
    let resetZoomID: Int
    let onSingleTap: () -> Void
    let onZoomScaleChange: (CGFloat) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onSingleTap: onSingleTap, onZoomScaleChange: onZoomScaleChange)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = true
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.scrollView.showsHorizontalScrollIndicator = false
        webView.scrollView.showsVerticalScrollIndicator = false
        webView.scrollView.bouncesZoom = true
        webView.scrollView.delegate = context.coordinator

        let singleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSingleTap))
        singleTap.numberOfTapsRequired = 1
        singleTap.delegate = context.coordinator
        webView.addGestureRecognizer(singleTap)

        let base64 = svgData.base64EncodedString()
        let html = """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="UTF-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, minimum-scale=1, maximum-scale=10, user-scalable=yes">
        <style>
        html, body {
            margin: 0; padding: 0; width: 100%; height: 100%;
            background: #000; display: flex; align-items: center; justify-content: center;
        }
        img { max-width: 100vw; max-height: 100vh; width: auto; height: auto; object-fit: contain; }
        </style>
        </head>
        <body><img src="data:image/svg+xml;base64,\(base64)" alt="" /></body>
        </html>
        """
        webView.loadHTMLString(html, baseURL: nil)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onSingleTap = onSingleTap
        context.coordinator.onZoomScaleChange = onZoomScaleChange
        if context.coordinator.lastResetZoomID != resetZoomID {
            context.coordinator.lastResetZoomID = resetZoomID
            webView.scrollView.setZoomScale(1, animated: true)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        var lastResetZoomID: Int = 0
        var onSingleTap: () -> Void
        var onZoomScaleChange: (CGFloat) -> Void
        private var lastReportedScale: CGFloat = 1

        init(
            onSingleTap: @escaping () -> Void,
            onZoomScaleChange: @escaping (CGFloat) -> Void
        ) {
            self.onSingleTap = onSingleTap
            self.onZoomScaleChange = onZoomScaleChange
        }

        @objc func handleSingleTap() {
            onSingleTap()
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            let scale = scrollView.zoomScale
            if abs(scale - lastReportedScale) >= 0.05 || (scale <= 1.02 && lastReportedScale > 1.02) {
                lastReportedScale = scale
                onZoomScaleChange(scale)
            }
        }

        func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
            lastReportedScale = scale
            onZoomScaleChange(scale)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}
