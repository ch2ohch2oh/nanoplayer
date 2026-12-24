import AppKit
import Cmpv
import OpenGL.GL3

/// Draws mpv's frames. Rendering happens on its own queue so UI work never drops frames.
final class VideoLayer: CAOpenGLLayer {
    private var pixelFormat: CGLPixelFormatObj!
    private var context: CGLContextObj!
    private var render: OpaquePointer?
    private let queue = DispatchQueue(label: "nano.render", qos: .userInteractive)
    private let lock = NSLock()
    private var framePending = false

    init(mpv: OpaquePointer) {
        super.init()
        // Virtual Macs have no accelerated OpenGL, so fall back to drawing in software.
        for hardware in [[kCGLPFAAccelerated], []] where pixelFormat == nil {
            var attrs: [CGLPixelFormatAttribute] = [
                kCGLPFAOpenGLProfile, CGLPixelFormatAttribute(kCGLOGLPVersion_3_2_Core.rawValue),
                kCGLPFADoubleBuffer, kCGLPFAAllowOfflineRenderers, kCGLPFASupportsAutomaticGraphicsSwitching,
            ] + hardware + [_CGLPixelFormatAttribute(rawValue: 0)]
            var count: GLint = 0
            CGLChoosePixelFormat(&attrs, &pixelFormat, &count)
        }
        precondition(pixelFormat != nil, "No OpenGL pixel format")
        CGLCreateContext(pixelFormat, nil, &context)
        CGLSetCurrentContext(context)

        var gl = mpv_opengl_init_params(get_proc_address: { _, name in
            let bundle = CFBundleGetBundleWithIdentifier("com.apple.opengl" as CFString)
            return CFBundleGetFunctionPointerForName(bundle, CFStringCreateWithCString(nil, name, CFStringBuiltInEncodings.ASCII.rawValue))
        }, get_proc_address_ctx: nil)
        let api = strdup("opengl")
        defer { free(api) }
        withUnsafeMutablePointer(to: &gl) { gl in
            var params = [
                mpv_render_param(type: MPV_RENDER_PARAM_API_TYPE, data: api),
                mpv_render_param(type: MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, data: gl),
                mpv_render_param(type: MPV_RENDER_PARAM_INVALID, data: nil),
            ]
            let r = mpv_render_context_create(&render, mpv, &params)
            precondition(r >= 0, "mpv renderer: \(String(cString: mpv_error_string(r)))")
        }

        autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        needsDisplayOnBoundsChange = true
        isOpaque = true
        backgroundColor = NSColor.black.cgColor
        colorspace = CGColorSpace(name: CGColorSpace.sRGB)

        mpv_render_context_set_update_callback(render, { ctx in
            let me = Unmanaged<VideoLayer>.fromOpaque(ctx!).takeUnretainedValue()
            me.queue.async { me.newFrame() }
        }, Unmanaged.passUnretained(self).toOpaque())
    }

    // Core Animation makes throwaway copies through this.
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError() }

    private func newFrame() {
        guard let render else { return }
        lock.lock()
        let wanted = mpv_render_context_update(render) & UInt64(NANO_MPV_UPDATE_FRAME) != 0
        if wanted { framePending = true }
        lock.unlock()
        guard wanted else { return }
        display()
        CATransaction.flush()
        // Hidden or occluded windows don't draw; consume the frame so playback keeps its pace.
        // Core Animation calls draw() with the context already locked, so the context always comes first.
        CGLLockContext(context)
        lock.lock()
        if framePending {
            CGLSetCurrentContext(context)
            var yes: Int32 = 1
            withUnsafeMutablePointer(to: &yes) {
                var params = [mpv_render_param(type: MPV_RENDER_PARAM_SKIP_RENDERING, data: $0),
                              mpv_render_param(type: MPV_RENDER_PARAM_INVALID, data: nil)]
                mpv_render_context_render(render, &params)
            }
            framePending = false
        }
        lock.unlock()
        CGLUnlockContext(context)
    }

    override func copyCGLPixelFormat(forDisplayMask mask: UInt32) -> CGLPixelFormatObj { CGLRetainPixelFormat(pixelFormat) }
    override func copyCGLContext(forPixelFormat pf: CGLPixelFormatObj) -> CGLContextObj { CGLRetainContext(context) }

    override func canDraw(inCGLContext ctx: CGLContextObj, pixelFormat pf: CGLPixelFormatObj,
                          forLayerTime t: CFTimeInterval, displayTime ts: UnsafePointer<CVTimeStamp>?) -> Bool { render != nil }

    override func draw(inCGLContext ctx: CGLContextObj, pixelFormat pf: CGLPixelFormatObj,
                       forLayerTime t: CFTimeInterval, displayTime ts: UnsafePointer<CVTimeStamp>?) {
        lock.lock()
        defer { lock.unlock() }
        var fboID: GLint = 0
        var viewport = [GLint](repeating: 0, count: 4)
        glGetIntegerv(GLenum(GL_DRAW_FRAMEBUFFER_BINDING), &fboID)
        glGetIntegerv(GLenum(GL_VIEWPORT), &viewport)
        var fbo = mpv_opengl_fbo(fbo: fboID, w: viewport[2], h: viewport[3], internal_format: 0)
        var flip: Int32 = 1, block: Int32 = 0
        withUnsafeMutablePointer(to: &fbo) { fbo in
            withUnsafeMutablePointer(to: &flip) { flip in
                withUnsafeMutablePointer(to: &block) { block in
                    var params = [
                        mpv_render_param(type: MPV_RENDER_PARAM_OPENGL_FBO, data: fbo),
                        mpv_render_param(type: MPV_RENDER_PARAM_FLIP_Y, data: flip),
                        mpv_render_param(type: MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME, data: block),
                        mpv_render_param(type: MPV_RENDER_PARAM_INVALID, data: nil),
                    ]
                    mpv_render_context_render(render, &params)
                }
            }
        }
        framePending = false
        glFlush()
        mpv_render_context_report_swap(render)
    }
}

final class VideoView: NSView {
    private let video: VideoLayer

    init(mpv: OpaquePointer) {
        video = VideoLayer(mpv: mpv)
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .duringViewResize
    }
    required init?(coder: NSCoder) { fatalError() }

    override func makeBackingLayer() -> CALayer { video }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        video.contentsScale = window?.backingScaleFactor ?? 2
    }
}
