import NocthlyCapture
import NocthlyCore
import NocthlyDesign
import SwiftUI

/// Every state of the captures screen, the editor, the overlay and the compact notch.
public enum CaptureScenes {
    public static func all() -> [SnapshotScene] {
        let samples = CaptureSamples()
        return history(samples) + editor(samples) + recording(samples) + picker(samples) + compact
    }

    private static let panel = NotchLayout.size(for: .captures(capture: nil))
    private static let notchHeight: CGFloat = 32

    // MARK: History

    private static func history(_ samples: CaptureSamples) -> [SnapshotScene] {
        [
            history("capture-history", samples) { model in
                let slide = samples.shots[7]
                model.drafts.keep(.init(document: AnnotationDocument(baseSize: .zero), onDisk: EditorContent()), for: samples.shots[2].item.id)
                model.selectedID = slide.item.id
            },
            history("capture-history-empty", samples, services: samples.services(shots: [])),
            history("capture-history-loading", samples, services: samples.services(captures: SampleBrokenCaptures(fails: false))),
            history("capture-history-error", samples, services: samples.services(captures: SampleBrokenCaptures(fails: true))),
            history("capture-history-no-permission", samples, services: samples.services(screen: .denied)),
            history("capture-history-recording", samples, services: samples.services(recordingSince: Date(timeIntervalSinceNow: -83))),
            history("capture-history-search", samples) { $0.query = L("fatura", "invoice") },
            history("capture-history-no-results", samples) { $0.query = L("passaporte", "passport") },
            history("capture-history-no-videos", samples, services: samples.services(shots: [samples.invoice])) { $0.filter = .videos },
            history("capture-history-delete", samples) { $0.deleting = samples.invoice.item },
            history("capture-history-undo", samples) { model in
                Task {
                    try? await Task.sleep(for: .milliseconds(200))
                    await model.remove(samples.invoice.item)
                }
            },
        ]
    }

    private static func history(
        _ name: String, _ samples: CaptureSamples, services: AppServices? = nil, prepare: (CaptureHistoryModel) -> Void = { _ in }
    ) -> SnapshotScene {
        let services = services ?? samples.services()
        let model = CaptureHistoryModel(services: services, thumbnails: samples.thumbnails(), drafts: CaptureDrafts())
        prepare(model)
        let notch = NotchModel()
        notch.send(.open(.captures(capture: nil)))
        return SnapshotScene(name, size: panel) {
            CaptureRootView(services: services, notch: notch, settings: SettingsStore(fileURL: nil), history: model).nocthlyEnvironment()
        }
    }

    // MARK: Editor

    private static func editor(_ samples: CaptureSamples) -> [SnapshotScene] {
        [
            editor("capture-editor", samples) { annotate($0) },
            editor("capture-editor-untouched", samples) { _ in },
            editor("capture-editor-typing", samples) { model in
                model.choose(.text)
                model.setColor(.blue)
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
            editor("capture-editor-text", samples) { model in
                model.foundText = L(
                    "Fatura 2041\nVence em 15 de junho\nIdentidade visual  4.200\nSite, 6 páginas  7.800\nFotografia de produto  2.150\nTotal  14.150",
                    "Invoice 2041\nDue on June 15\nBrand identity  4.200\nWebsite, 6 pages  7.800\nProduct photography  2.150\nTotal  14.150"
                )
                model.preview = .found
            },
            editor("capture-editor-discard", samples) { model in
                annotate(model)
                model.isConfirmingClose = true
            },
            editor("capture-editor-saved", samples) { model in
                annotate(model)
                model.fileChanged(to: EditorContent(model.document))
                model.toast = NToastItem(L("Alterações salvas", "Changes saved"), symbol: "checkmark", duration: 60)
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
        let model = AnnotationEditorModel(
            item: shot.item, image: hasImage ? CapturedImage(image: shot.image, scale: 2) : nil, services: samples.services(),
            settings: SettingsStore(fileURL: nil), notch: NotchModel(), drafts: CaptureDrafts()
        )
        prepare(model)
        let size = isWindow ? EditorMetrics.windowSize(forImage: CGSize(width: 720, height: 450)) : panel
        var onOpenWindow: (@MainActor () -> Void)?
        if !isWindow { onOpenWindow = {} }
        return SnapshotScene(name, size: size) {
            AnnotationEditorView(model: model, placement: isWindow ? .window : .panel(notchHeight: notchHeight), onOpenWindow: onOpenWindow)
                .nocthlyEnvironment()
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

    // MARK: Recording

    private static func recording(_ samples: CaptureSamples) -> [SnapshotScene] {
        [
            recording("capture-video", samples) { _ in },
            recording("capture-video-trim", samples) { model in
                model.moveEnd(to: 39)
                model.moveStart(to: 7.4)
            },
            recording("capture-video-saving", samples) { model in
                model.moveStart(to: 7.4)
                Task {
                    // Only an open video can be cut.
                    await model.load()
                    model.saveCut(replacing: false)
                }
            },
            recording("capture-video-missing", samples, media: RecordingMedia(
                poster: { _ in throw CaptureFileError.missing }, filmstrip: { _, _ in [] }, makesPlayer: false
            )) { _ in },
        ]
    }

    private static func recording(
        _ name: String, _ samples: CaptureSamples, media: RecordingMedia? = nil, prepare: (RecordingDetailModel) -> Void
    ) -> SnapshotScene {
        let model = RecordingDetailModel(
            item: samples.demo.item, services: samples.services(), notch: NotchModel(), media: media ?? samples.media()
        )
        prepare(model)
        return SnapshotScene(name, size: panel) {
            RecordingDetailView(model: model, notchHeight: notchHeight, onBack: {}).nocthlyEnvironment()
        }
    }

    // MARK: Overlay

    private static func picker(_ samples: CaptureSamples) -> [SnapshotScene] {
        [
            picker("capture-picker", samples, .area, .screenshot, pointer: CGPoint(x: 420, y: 250)) { _ in },
            picker("capture-picker-drawing", samples, .area, .screenshot, pointer: CGPoint(x: 350, y: 250)) { model in
                model.pointer(.down, at: CGPoint(x: 350, y: 250), modifiers: .ignoresSnapping)
                model.pointer(.dragged, at: CGPoint(x: 868, y: 404), modifiers: .ignoresSnapping)
            },
            picker("capture-picker-window", samples, .window, .screenshot, pointer: CGPoint(x: 600, y: 300)) { _ in },
            picker("capture-picker-screen", samples, .screen, .screenshot, pointer: CGPoint(x: 600, y: 300)) { _ in },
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
        _ name: String, _ samples: CaptureSamples, _ mode: CaptureMode, _ purpose: CapturePurpose, pointer: CGPoint,
        prepare: (RegionPickerModel) -> Void
    ) -> SnapshotScene {
        let display = CaptureSamples.display
        let model = RegionPickerModel(
            displays: [display], windows: CaptureSamples.windows, mode: mode, purpose: purpose, pointer: pointer,
            settings: SettingsStore(fileURL: nil), defaults: UserDefaults(suiteName: "nocthly.capture-scenes") ?? .standard
        )
        model.showStill(CapturedImage(image: samples.desktop, scale: 2), of: display.id)
        prepare(model)
        return SnapshotScene(name, size: CaptureSamples.desktopSize) {
            RegionPickerView(model: model, display: display)
                .background { Image(decorative: samples.desktop, scale: 2) }
                .nocthlyEnvironment()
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
        return SnapshotScene(name, size: CGSize(width: ear * 2 + 185, height: notchHeight)) {
            HStack(spacing: 0) {
                RecordingCompactLeading(startedAt: Date(timeIntervalSinceNow: -elapsed)).frame(width: ear)
                Color.clear
                RecordingCompactTrailing(isFinishing: isFinishing) {}.frame(width: ear)
            }
            .nocthlyEnvironment()
        }
    }
}
