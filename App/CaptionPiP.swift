import AVKit
import UIKit

// Fenêtre flottante (Picture in Picture) qui affiche les sous-titres par-dessus les autres applis
final class CaptionPiP: NSObject, ObservableObject,
                        AVPictureInPictureSampleBufferPlaybackDelegate,
                        AVPictureInPictureControllerDelegate {
    let displayLayer = AVSampleBufferDisplayLayer()
    private var controller: AVPictureInPictureController?
    private var timer: Timer?
    private var lastTime: Double = 0
    private var lastRender = Date.distantPast
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let size = CGSize(width: 1280, height: 400)

    @Published var isActive = false
    @Published var en = ""
    @Published var fr = "Les sous-titres apparaîtront ici"
    var fontSize: CGFloat = 60 { didSet { render() } }

    override init() {
        super.init()
        displayLayer.videoGravity = .resizeAspect

        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, options: [.mixWithOthers]) // ne coupe pas le son des vidéos
        try? s.setActive(true)

        if AVPictureInPictureController.isPictureInPictureSupported() {
            let src = AVPictureInPictureController.ContentSource(
                sampleBufferDisplayLayer: displayLayer, playbackDelegate: self)
            let c = AVPictureInPictureController(contentSource: src)
            c.delegate = self
            c.canStartPictureInPictureAutomaticallyFromInline = true
            c.requiresLinearPlayback = true
            controller = c
        }

        render()
        let t = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func start() {
        startSilentAudio() // garde l'appli active en arrière-plan
        render()
        if controller?.isPictureInPictureActive == true { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            self.controller?.startPictureInPicture()
        }
    }

    func stop() { controller?.stopPictureInPicture() }

    private func startSilentAudio() {
        guard !engine.isRunning else { return }
        let fmt = engine.mainMixerNode.outputFormat(forBus: 0)
        guard fmt.sampleRate > 0,
              let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(fmt.sampleRate)) else { return }
        buf.frameLength = buf.frameCapacity // rempli de zéros = silence
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: fmt)
        try? engine.start()
        player.scheduleBuffer(buf, at: nil, options: .loops)
        player.play()
    }

    private func poll() {
        if let c = Shared.readCaption(), c.time != lastTime {
            lastTime = c.time
            en = c.en
            fr = c.fr
            render()
        } else if Date().timeIntervalSince(lastRender) > 1 {
            render() // garde la fenêtre vivante
        }
    }

    // MARK: - Dessin du sous-titre

    private func render() {
        lastRender = Date()
        let w = Int(size.width), h = Int(size.height)
        var pbOut: CVPixelBuffer?
        let attrs = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any]
        ] as CFDictionary
        CVPixelBufferCreate(kCFAllocatorDefault, w, h, kCVPixelFormatType_32BGRA, attrs, &pbOut)
        guard let pb = pbOut else { return }

        CVPixelBufferLockBaseAddress(pb, [])
        if let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: w, height: h,
                               bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
                               space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                   | CGBitmapInfo.byteOrder32Little.rawValue) {
            ctx.translateBy(x: 0, y: CGFloat(h))
            ctx.scaleBy(x: 1, y: -1)
            UIGraphicsPushContext(ctx)
            let rect = CGRect(origin: .zero, size: size)
            UIColor.black.setFill()
            UIRectFill(rect)

            let box = rect.insetBy(dx: 40, dy: 24)
            let para = NSMutableParagraphStyle()
            para.alignment = .center
            para.lineBreakMode = .byWordWrapping
            var fs = fontSize
            var a: [NSAttributedString.Key: Any] = [:]
            var bounds = CGRect.zero
            repeat {
                a = [.font: UIFont.systemFont(ofSize: fs, weight: .bold),
                     .foregroundColor: UIColor.white, .paragraphStyle: para]
                bounds = (fr as NSString).boundingRect(
                    with: CGSize(width: box.width, height: .greatestFiniteMagnitude),
                    options: .usesLineFragmentOrigin, attributes: a, context: nil)
                fs -= 4
            } while bounds.height > box.height && fs > 22

            let y = box.minY + max(0, (box.height - bounds.height) / 2)
            (fr as NSString).draw(with: CGRect(x: box.minX, y: y, width: box.width, height: box.height),
                                  options: .usesLineFragmentOrigin, attributes: a, context: nil)
            UIGraphicsPopContext()
        }
        CVPixelBufferUnlockBaseAddress(pb, [])

        var fmt: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault,
                                                     imageBuffer: pb, formatDescriptionOut: &fmt)
        guard let fmt else { return }
        var timing = CMSampleTimingInfo(duration: .invalid,
                                        presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
                                        decodeTimeStamp: .invalid)
        var sbOut: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pb,
                                                 formatDescription: fmt, sampleTiming: &timing,
                                                 sampleBufferOut: &sbOut)
        guard let sb = sbOut else { return }
        if let arr = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: true),
           CFArrayGetCount(arr) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(arr, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(dict,
                                 Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        if displayLayer.status == .failed { displayLayer.flush() }
        displayLayer.enqueue(sb)
    }

    // MARK: - PiP (flux "en direct", jamais en pause)

    func pictureInPictureController(_ c: AVPictureInPictureController, setPlaying playing: Bool) {}
    func pictureInPictureControllerTimeRangeForPlayback(_ c: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }
    func pictureInPictureControllerIsPlaybackPaused(_ c: AVPictureInPictureController) -> Bool { false }
    func pictureInPictureController(_ c: AVPictureInPictureController,
                                    didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}
    func pictureInPictureController(_ c: AVPictureInPictureController, skipByInterval skipInterval: CMTime,
                                    completion completionHandler: @escaping () -> Void) { completionHandler() }

    func pictureInPictureControllerDidStartPictureInPicture(_ c: AVPictureInPictureController) {
        DispatchQueue.main.async { self.isActive = true }
    }
    func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) {
        DispatchQueue.main.async { self.isActive = false }
    }
}
