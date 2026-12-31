import NocthlyCapture
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Every state of the captures: the library, the editor, a video, the overlay, the notices and the compact notch.
public enum CaptureScenes {
    public static func all() -> [SnapshotScene] {
        let samples = CaptureSamples()
        return library(samples) + editor(samples) + video(samples) + picker(samples) + notices(samples) + compact
    }

    private static let panel = NotchLayout.size(for: .captures(capture: nil))

    private static func openNotch() -> NotchModel {
        let notch = NotchModel()
        notch.send(.open(.captures(capture: nil)))
        return notch
    }

    private static func defaults() -> UserDefaults { UserDefaults(suiteName: "nocthly.capture-scenes-\(UUID().uuidString)") ?? .standard }

    // MARK: Library

    private static func library(_ samples: CaptureSamples) -> [SnapshotScene] {
        let brief = Array(samples.shots.prefix(3))
        return [
            library("capture-library", samples) { model in
                model.drafts.keep(.init(document: AnnotationDocument(baseSize: .zero), onDisk: EditorContent()), for: samples.shots[2].item.id)
            },
            library("capture-library-few", samples, services: samples.services(shots: brief), height: 300) { _ in },
            library("capture-library-picking", samples) { model in
                [0, 1, 3].forEach { model.pick(samples.shots[$0].item.id) }
            },
            library("capture-library-search", samples) { $0.query = L("fatura", "invoice") },
            library("capture-library-no-results", samples) { $0.query = L("passaporte", "passport") },
            library("capture-library-videos", samples) { $0.filter = .videos },
            library("capture-library-recording", samples, services: samples.services(recordingSince: Date(timeIntervalSinceNow: -83))) { _ in },
            library("capture-library-empty", samples, services: samples.services(shots: []), height: 250) { _ in },
            library("capture-library-permission", samples, services: samples.services(shots: [], screen: .denied), height: 230) { _ in },
            library("capture-library-permission-lost", samples, services: samples.services(screen: .denied)) { _ in },
            library("capture-library-error", samples, services: samples.services(captures: SampleBrokenCaptures(fails: true))) { _ in },
            library("capture-library-delete", samples) { $0.deleting = [samples.invoice.item] },
            library("capture-library-undo", samples) { model in
                Task {
                    try? await Task.sleep(for: .milliseconds(200))
                    await model.remove(samples.invoice.item)
                }
            },
        ]
    }

    private static func library(
        _ name: String, _ samples: CaptureSamples, services: AppServices? = nil, height: CGFloat = panel.height,
        prepare: (CaptureHistoryModel) -> Void
    ) -> SnapshotScene {
        let services = services ?? samples.services()
        let model = CaptureHistoryModel(
            services: services, thumbnails: samples.thumbnails(), drafts: CaptureDrafts(), words: samples.words(), defaults: defaults()
        )
        prepare(model)
        let notch = openNotch()
        return SnapshotScene(name, size: CGSize(width: panel.width, height: height)) {
            CaptureRootView(services: services, notch: notch, settings: SettingsStore(fileURL: nil), history: model)
                .environment(\.captureKeys, CaptureKeys(area: "⌃⌥4", record: "⌃⌥5"))
                .nocthlyEnvironment()
        }
    }

    // MARK: Editor

    private static func editor(_ samples: CaptureSamples) -> [SnapshotScene] {
        [
            editor("capture-editor", samples) { annotate($0) },
            editor("capture-editor-untouched", samples) { _ in },
            editor("capture-editor-selected", samples) { model in
                annotate(model)
                model.choose(.select)
                _ = model.pointerDown(at: CGPoint(x: 1118, y: 753))
                model.pointerUp()
            },
            editor("capture-editor-shape", samples) { model in
                model.choose(.rectangle)
                model.setColor(EditorPalette.colors[2])
            },
            editor("capture-editor-typing", samples) { model in
                model.choose(.text)
                model.setColor(EditorPalette.colors[3])
                model.toggleFill()
                _ = model.pointerDown(at: CGPoint(x: 560, y: 800))
                model.type(L("Conferir este valor", "Check this amount"))
            },
            editor("capture-editor-crop", samples) { model in
                model.choose(.crop)
                _ = model.pointerDown(at: CGPoint(x: 40, y: 260))
                model.pointerDragged(to: CGPoint(x: 1400, y: 780))
                model.pointerUp()
            },
            editor("capture-editor-reading", samples) { $0.text = .reading },
            editor("capture-editor-text", samples) { model in
                model.text = .found(L(
                    "Fatura 2041\nVence em 15 de junho\nIdentidade visual  4.200\nSite, 6 páginas  7.800\nFotografia de produto  2.150\nTotal  14.150",
                    "Invoice 2041\nDue on June 15\nBrand identity  4.200\nWebsite, 6 pages  7.800\nProduct photography  2.150\nTotal  14.150"
                ))
            },
            editor("capture-editor-missing", samples, hasImage: false) { _ in },
            editor("capture-editor-window", samples, isWindow: true) { annotate($0) },
        ]
    }

    private static func editor(
        _ name: String, _ samples: CaptureSamples, hasImage: Bool = true, isWindow: Bool = false,
        prepare: (AnnotationEditorModel) -> Void
    ) -> SnapshotScene {
        let shot = samples.invoice
        let notch = openNotch()
        let model = AnnotationEditorModel(
            item: shot.item, image: hasImage ? CapturedImage(image: shot.image, scale: 2) : nil, services: samples.services(),
            settings: SettingsStore(fileURL: nil), notch: notch, drafts: CaptureDrafts(), memory: EditorMemory(defaults: nil)
        )
        prepare(model)
        let points = CGSize(width: 720, height: 450)
        let size = if isWindow {
            EditorMetrics.windowSize(forImage: points)
        } else if hasImage {
            CGSize(width: panel.width, height: EditorMetrics.panelHeight(forImage: points, header: notch.notchSize.height + NTheme.Space.xs))
        } else { panel }
        var onOpenWindow: (@MainActor () -> Void)?
        if !isWindow { onOpenWindow = {} }
        return SnapshotScene(name, size: size) {
            AnnotationEditorView(model: model, placement: isWindow ? .window : .panel, onOpenWindow: onOpenWindow).nocthlyEnvironment()
        }
    }

    /// What someone would mark on an invoice before sending it.
    private static func annotate(_ model: AnnotationEditorModel) {
        func draw(_ tool: EditorTool, from start: CGPoint, to end: CGPoint? = nil) {
            model.choose(tool)
            _ = model.pointerDown(at: start)
            if let end { model.pointerDragged(to: end) }
            model.pointerUp()
        }
        draw(.blur, from: CGPoint(x: 1050, y: 178), to: CGPoint(x: 1384, y: 226))
        draw(.highlighter, from: CGPoint(x: 72, y: 456), to: CGPoint(x: 320, y: 456))
        draw(.step, from: CGPoint(x: 36, y: 364))
        draw(.step, from: CGPoint(x: 36, y: 548))
        draw(.rectangle, from: CGPoint(x: 1196, y: 630), to: CGPoint(x: 1388, y: 704))
        model.choose(.text)
        _ = model.pointerDown(at: CGPoint(x: 540, y: 800))
        model.type(L("Valor já com desconto", "Discount included"))
        model.finishTyping()
        draw(.arrow, from: CGPoint(x: 1050, y: 790), to: CGPoint(x: 1186, y: 716))
    }

    // MARK: Video

    private static func video(_ samples: CaptureSamples) -> [SnapshotScene] {
        [
            video("capture-video", samples) { _ in },
            video("capture-video-trim", samples) { model in
                model.moveEnd(to: 39)
                model.moveStart(to: 7.4)
            },
            video("capture-video-saving", samples) { model in
                model.moveStart(to: 7.4)
                Task {
                    // Only an open video can be cut.
                    await model.load()
                    model.saveCut(replacing: false)
                }
            },
            video("capture-video-replace", samples) { model in
                model.moveStart(to: 7.4)
                model.isConfirmingReplace = true
            },
            video("capture-video-missing", samples, media: RecordingMedia(
                poster: { _ in throw CaptureFileError.missing }, filmstrip: { _, _ in [] }, makesPlayer: false
            )) { _ in },
        ]
    }

    private static func video(
        _ name: String, _ samples: CaptureSamples, media: RecordingMedia? = nil, prepare: (RecordingDetailModel) -> Void
    ) -> SnapshotScene {
        let notch = openNotch()
        let model = RecordingDetailModel(item: samples.demo.item, services: samples.services(), notch: notch, media: media ?? samples.media())
        prepare(model)
        return SnapshotScene(name, size: CGSize(width: panel.width, height: RecordingDetailView.height(of: samples.demo.item, in: notch))) {
            RecordingDetailView(model: model, notch: notch).nocthlyEnvironment()
        }
    }

    // MARK: Overlay

    private static func picker(_ samples: CaptureSamples) -> [SnapshotScene] {
        [
            picker("capture-picker-first", samples, .area, .screenshot, pointer: CGPoint(x: 420, y: 250), isNew: true) { _ in },
            picker("capture-picker", samples, .area, .screenshot, pointer: CGPoint(x: 420, y: 250)) { _ in },
            picker("capture-picker-drawing", samples, .area, .screenshot, pointer: CGPoint(x: 350, y: 250)) { model in
                model.pointer(.down, at: CGPoint(x: 350, y: 250), modifiers: .ignoresSnapping)
                model.pointer(.dragged, at: CGPoint(x: 868, y: 404), modifiers: .ignoresSnapping)
            },
            picker("capture-picker-window", samples, .window, .screenshot, pointer: CGPoint(x: 600, y: 300)) { _ in },
            picker("capture-picker-screen", samples, .screen, .recording, pointer: CGPoint(x: 600, y: 300)) { model in
                model.recordsMicrophone = false
            },
            picker("capture-picker-recording", samples, .area, .recording, pointer: SampleDesktop.front.origin) { model in
                model.recordsMicrophone = true
                model.recordsSystemAudio = true
                drawArea(model)
            },
            picker("capture-picker-countdown", samples, .area, .recording, pointer: SampleDesktop.front.origin) { model in
                drawArea(model)
                if let target = model.selection.target { model.count(3, target: target) }
            },
        ]
    }

    private static func drawArea(_ model: RegionPickerModel) {
        let area = SampleDesktop.front
        model.pointer(.down, at: area.origin)
        model.pointer(.dragged, at: CGPoint(x: area.maxX, y: area.maxY))
        model.pointer(.up, at: CGPoint(x: area.maxX, y: area.maxY))
    }

    private static func picker(
        _ name: String, _ samples: CaptureSamples, _ mode: CaptureMode, _ purpose: CapturePurpose, pointer: CGPoint, isNew: Bool = false,
        prepare: (RegionPickerModel) -> Void
    ) -> SnapshotScene {
        let display = CaptureSamples.display
        let defaults = defaults()
        if !isNew { defaults.set(RegionPickerModel.hintedCaptures, forKey: RegionPickerModel.capturesKey) }
        let model = RegionPickerModel(
            displays: [display], windows: CaptureSamples.windows, mode: mode, purpose: purpose, pointer: pointer,
            settings: SettingsStore(fileURL: nil), defaults: defaults, microphone: { AsyncStream { $0.yield(0.7) } }
        )
        model.showStill(CapturedImage(image: samples.desktop, scale: 2), of: display.id)
        prepare(model)
        return SnapshotScene(name, size: CaptureSamples.desktopSize) {
            RegionPickerView(model: model, display: display)
                .background { Image(decorative: samples.desktop, scale: 2) }
                .nocthlyEnvironment()
        }
    }

    // MARK: Notices

    private static func notices(_ samples: CaptureSamples) -> [SnapshotScene] {
        [
            notice("capture-notice", CapturePeeks.screenshot(samples.invoice.item, isOnClipboard: true), samples),
            notice("capture-notice-tall", CapturePeeks.screenshot(samples.shots[2].item, isOnClipboard: false), samples),
            notice("capture-notice-edited", CapturePeeks.edited(samples.shots[3].item), samples),
            notice("capture-notice-video", CapturePeeks.recording(samples.demo.item), samples),
        ]
    }

    /// The part of the notch below the camera housing.
    private static func notice(_ name: String, _ peek: Peek, _ samples: CaptureSamples) -> SnapshotScene {
        SnapshotScene(name, size: NotchLayout.size(for: .peek(peek), notch: .zero)) {
            CaptureNotice(peek: peek, thumbnails: samples.thumbnails(), onOpen: {}, onAction: { _ in }, onDismiss: {}).nocthlyEnvironment()
        }
    }

    // MARK: Compact notch

    private static var compact: [SnapshotScene] {
        [
            compact("capture-compact", elapsed: 83, isFinishing: false),
            compact("capture-compact-hour", elapsed: 4_325, isFinishing: false),
            compact("capture-compact-finishing", elapsed: 734, isFinishing: true),
        ]
    }

    private static func compact(_ name: String, elapsed: TimeInterval, isFinishing: Bool) -> SnapshotScene {
        let ear = NotchLayout.compactEarWidth
        return SnapshotScene(name, size: CGSize(width: ear * 2 + 185, height: 32)) {
            HStack(spacing: 0) {
                RecordingCompactLeading(startedAt: Date(timeIntervalSinceNow: -elapsed)).frame(width: ear)
                Color.clear
                RecordingCompactTrailing(isFinishing: isFinishing) {}.frame(width: ear)
            }
            .nocthlyEnvironment()
        }
    }
}
