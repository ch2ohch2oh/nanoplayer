import AppKit

/// Frame preview shown above the timeline while pointing at it.
final class HoverPreview: NSView {
    let image = NSImageView()
    private let text = label("", 12, .semibold)
    private var hasImage = false
    private let maxWidth: CGFloat = 208
    var imageSize = CGSize(width: 208, height: 117)

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer!.backgroundColor = Theme.panel.cgColor
        layer!.cornerRadius = 8
        layer!.masksToBounds = true
        image.imageScaling = .scaleAxesIndependently
        text.alignment = .center
        addSubview(image); addSubview(text)
        isHidden = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }

    func fit(_ video: CGSize) {
        guard video.width > 0, video.height > 0 else { return }
        let k = min(maxWidth / video.width, 150 / video.height)
        imageSize = CGSize(width: (video.width * k).rounded(), height: (video.height * k).rounded())
    }

    func show(_ caption: String, picture: Bool, centre x: CGFloat, bottom y: CGFloat, within w: CGFloat) {
        text.stringValue = caption
        image.isHidden = !picture
        let tw = min(maxWidth, ceil(text.intrinsicContentSize.width) + 20)
        let width = picture ? max(imageSize.width, tw) : tw, ih = picture ? imageSize.height : 0
        frame = NSRect(x: min(max(8, x - width / 2), w - width - 8), y: y, width: width, height: ih + 26)
        image.frame = NSRect(x: (width - imageSize.width) / 2, y: 26, width: imageSize.width, height: ih)
        text.frame = NSRect(x: 6, y: 5, width: width - 12, height: 16)
        isHidden = false
    }
}
