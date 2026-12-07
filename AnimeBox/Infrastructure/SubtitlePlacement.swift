import CoreGraphics
import Foundation

enum SubtitlePlacement {
    static func videoRect(container: CGSize, video: CGSize, fills: Bool) -> CGRect {
        guard container.width.isFinite, container.height.isFinite, container.width > 0, container.height > 0 else { return .zero }
        guard !fills, video.width.isFinite, video.height.isFinite, video.width > 0, video.height > 0 else { return CGRect(origin: .zero, size: container) }
        let scale = min(container.width / video.width, container.height / video.height)
        let size = CGSize(width: video.width * scale, height: video.height * scale)
        return CGRect(x: (container.width - size.width) / 2, y: (container.height - size.height) / 2, width: size.width, height: size.height)
    }
    static func visibleRect(_ picture: CGRect, coveredLeadingWidth: CGFloat) -> CGRect {
        let leading = max(picture.minX, coveredLeadingWidth)
        let available = picture.maxX - leading
        guard available >= 144 else { return picture }
        return CGRect(x: leading, y: picture.minY, width: available, height: picture.height)
    }

    static func centerY(fraction: Double, rect: CGRect, textHeight: CGFloat, controlsBottom: CGFloat? = nil) -> CGFloat {
        let half = min(max(0, textHeight), max(0, rect.height - 16)) / 2
        let lower = rect.minY + half + 8
        var upper = rect.maxY - half - 8
        if let controlsBottom, controlsBottom - half - 8 >= lower { upper = min(upper, controlsBottom - half - 8) }
        guard upper >= lower else { return rect.midY }
        let value = fraction.isFinite ? min(1, max(0, fraction)) : 0.9
        return min(upper, max(lower, rect.minY + rect.height * value))
    }
}
