import CoreGraphics
import Cmpv
import Foundation

/// Grabs preview frames on demand with a second, silent mpv core, so previews work
/// the moment a file opens instead of after a full indexing pass.
final class Thumbnailer {
    var onImage: (CGImage) -> Void = { _ in }

    private let queue = DispatchQueue(label: "nano.thumbs", qos: .userInitiated)
    private var mpv: OpaquePointer?
    private var render: OpaquePointer?
    private var path: String?
    private var ready = false
    private var busy = false
    private var wanted: Double?
    private var size = (w: 0, h: 0)

    func request(path: String, time: Double, width: Int, height: Int) {
        queue.async { [self] in
            if mpv == nil { start() }
            guard let mpv else { return }
            size = (width, height)
            wanted = time
            if path != self.path {
                self.path = path
                ready = false
                busy = false
                _ = withArgv(["loadfile", path, "replace"]) { mpv_command_async(mpv, 0, $0) }
            }
            pump()
        }
    }

    private func start() {
        let h: OpaquePointer = mpv_create()
        for (k, v) in ["vo": "libmpv", "config": "no", "terminal": "no", "idle": "yes", "pause": "yes", "keep-open": "always",
                       "aid": "no", "sid": "no", "sub-auto": "no", "audio-file-auto": "no", "load-scripts": "no", "ytdl": "no",
                       "osd-level": "0", "hwdec": "auto-copy", "hr-seek": "no", "demuxer-readahead-secs": "0",
                       "demuxer-max-bytes": "512KiB", "vd-lavc-skiploopfilter": "all", "vd-lavc-fast": "yes",
                       "sws-scaler": "fast-bilinear", "input-media-keys": "no"] {
            mpv_set_option_string(h, k, v)
        }
        guard mpv_initialize(h) >= 0 else { mpv_terminate_destroy(h); return }
        let api = strdup("sw")
        defer { free(api) }
        var params = [mpv_render_param(type: MPV_RENDER_PARAM_API_TYPE, data: api),
                      mpv_render_param(type: MPV_RENDER_PARAM_INVALID, data: nil)]
        guard mpv_render_context_create(&render, h, &params) >= 0 else { mpv_terminate_destroy(h); return }
        mpv = h
        let me = Unmanaged.passUnretained(self).toOpaque()
        mpv_render_context_set_update_callback(render, { ctx in
            let t = Unmanaged<Thumbnailer>.fromOpaque(ctx!).takeUnretainedValue()
            t.queue.async { t.draw() }
        }, me)
        mpv_set_wakeup_callback(h, { ctx in
            let t = Unmanaged<Thumbnailer>.fromOpaque(ctx!).takeUnretainedValue()
            t.queue.async { t.drain() }
        }, me)
    }

    private func drain() {
        while let e = mpv_wait_event(mpv, 0)?.pointee, e.event_id != MPV_EVENT_NONE {
            switch e.event_id {
            case MPV_EVENT_FILE_LOADED: ready = true; pump()
            case MPV_EVENT_PLAYBACK_RESTART: busy = false; pump()
            default: break
            }
        }
    }

    private func pump() {
        guard ready, !busy, let t = wanted else { return }
        wanted = nil
        busy = true
        _ = withArgv(["seek", String(t), "absolute+keyframes"]) { mpv_command_async(mpv, 0, $0) }
    }

    private func draw() {
        guard let render, mpv_render_context_update(render) & UInt64(NANO_MPV_UPDATE_FRAME) != 0, size.w > 0 else { return }
        var dims = [Int32(size.w), Int32(size.h)]
        var stride = (size.w * 4 + 63) & ~63
        let bytes = stride * size.h
        guard let data = CFDataCreateMutable(nil, bytes) else { return }
        CFDataSetLength(data, bytes)
        let format = strdup("rgb0")
        defer { free(format) }
        let result = dims.withUnsafeMutableBufferPointer { dims in
            withUnsafeMutablePointer(to: &stride) { stride in
                var params = [
                    mpv_render_param(type: MPV_RENDER_PARAM_SW_SIZE, data: dims.baseAddress),
                    mpv_render_param(type: MPV_RENDER_PARAM_SW_FORMAT, data: format),
                    mpv_render_param(type: MPV_RENDER_PARAM_SW_STRIDE, data: stride),
                    mpv_render_param(type: MPV_RENDER_PARAM_SW_POINTER, data: CFDataGetMutableBytePtr(data)),
                    mpv_render_param(type: MPV_RENDER_PARAM_INVALID, data: nil),
                ]
                return mpv_render_context_render(render, &params)
            }
        }
        guard result >= 0, ready, let provider = CGDataProvider(data: data),
              let image = CGImage(width: size.w, height: size.h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: stride,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return }
        DispatchQueue.main.async { self.onImage(image) }
    }
}
