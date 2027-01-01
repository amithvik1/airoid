// The phone's screen over Wi-Fi, to look at: H.264 pictures from MirrorService.kt in a window.
// Controlling the phone is what advanced mirroring (Mirror.swift) is for.
import AiroidCore
import AppKit
import AVFoundation

@MainActor
final class ScreenMirror: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let layer = AVSampleBufferDisplayLayer()
    private let hint = NSTextField(wrappingLabelWithString: "")
    private var format: CMVideoFormatDescription?
    private var closed: () -> Void = {}

    func open(title: String, closed: @escaping () -> Void) {
        self.closed = closed
        if window == nil { makeWindow() }
        window?.title = title
        NSApplication.shared.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 324, height: 720),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.backgroundColor = .black
        window.appearance = NSAppearance(named: .darkAqua)  // the hint sits on black whatever the Mac uses
        window.collectionBehavior = [.fullScreenPrimary]
        // The video has a view of its own: AppKit does not draw subviews of a view that hosts a layer.
        let view = NSView(frame: window.contentLayoutRect)
        let video = NSView(frame: view.bounds)
        video.autoresizingMask = [.width, .height]
        video.layer = layer
        video.wantsLayer = true
        view.addSubview(video)
        layer.videoGravity = .resizeAspect
        hint.stringValue = "On your phone, tap the Airoid notification and allow screen sharing.\\n\\nNo notification? Open Airoid\u{2019}s menu and tap Share screen."
        hint.textColor = .secondaryLabelColor
        hint.alignment = .center
        hint.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hint)
        NSLayoutConstraint.activate([
            hint.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            hint.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            hint.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
        ])
        window.contentView = view
        window.center()
        self.window = window
    }

    /// The phone stopped sharing, refused, or left.
    func end() { window?.close() }

    func windowWillClose(_ notification: Notification) {
        window = nil
        format = nil
        hint.isHidden = false
        layer.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil)
        layer.removeFromSuperlayer()
        hint.removeFromSuperview()
        closed()
    }

    /// One picture, with the stream's settings ahead of it when it is a whole one.
    func show(_ data: Data) {
        guard let window else { return }
        var sets: [UInt8: Data] = [:], picture = Data()
        for unit in nalUnits(data) {
            guard let first = unit.first else { continue }
            let type = first & 0x1F
            if type == 7 || type == 8 {
                sets[type] = unit
            } else {
                withUnsafeBytes(of: UInt32(unit.count).bigEndian) { picture.append(contentsOf: $0) }
                picture.append(unit)
            }
        }
        if let sps = sets[7], let pps = sets[8], let new = Self.format(sps, pps), new != format {
            format = new
            let size = CMVideoFormatDescriptionGetDimensions(new)
            window.contentAspectRatio = NSSize(width: Int(size.width), height: Int(size.height))
            if !window.styleMask.contains(.fullScreen) {
                // Keeps the longer side, so turning the phone does not blow the window past the screen.
                let shown = window.contentLayoutRect.size
                let scale = max(shown.width, shown.height) / CGFloat(max(size.width, size.height))
                window.setContentSize(NSSize(width: CGFloat(size.width) * scale, height: CGFloat(size.height) * scale))
            }
        }
        guard let format, !picture.isEmpty, let sample = Self.sample(picture, format) else { return }
        hint.isHidden = true
        let renderer = layer.sampleBufferRenderer
        if renderer.status == .failed { renderer.flush() }
        renderer.enqueue(sample)
    }

    private static func format(_ sps: Data, _ pps: Data) -> CMVideoFormatDescription? {
        let sps = [UInt8](sps), pps = [UInt8](pps)
        var format: CMVideoFormatDescription?
        sps.withUnsafeBufferPointer { a in
            pps.withUnsafeBufferPointer { b in
                _ = CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: nil, parameterSetCount: 2, parameterSetPointers: [a.baseAddress!, b.baseAddress!],
                    parameterSetSizes: [a.count, b.count], nalUnitHeaderLength: 4, formatDescriptionOut: &format)
            }
        }
        return format
    }

    private static func sample(_ picture: Data, _ format: CMVideoFormatDescription) -> CMSampleBuffer? {
        var block: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: picture.count, blockAllocator: nil,
                                           customBlockSource: nil, offsetToData: 0, dataLength: picture.count,
                                           flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
        guard let block else { return nil }
        _ = picture.withUnsafeBytes {
            CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: picture.count)
        }
        var sample: CMSampleBuffer?, size = picture.count
        CMSampleBufferCreateReady(allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1,
                                  sampleTimingEntryCount: 0, sampleTimingArray: nil, sampleSizeEntryCount: 1,
                                  sampleSizeArray: &size, sampleBufferOut: &sample)
        // No clock: each picture is shown as soon as it arrives.
        if let sample, let all = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) {
            let first = unsafeBitCast(CFArrayGetValueAtIndex(all, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(first, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        return sample
    }
}
