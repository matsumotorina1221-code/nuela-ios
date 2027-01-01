import UIKit
import Photos
import PhotosUI
import CoreImage
import ImageIO

// 1 回の編集専用。画像の準備・プレビュー・保存は queue 上で順に実行する。
private final class EditingSession {
    let queue = DispatchQueue(label: "nuela.edit", qos: .userInitiated)
    let context = CIContext(options: [.cacheIntermediates: false])
    private(set) var original: CIImage?
    private(set) var preview: CIImage?
    private(set) var faces: [SkinEngine.Face] = []

    func prepare(url: URL, orientation: Int32) {
        guard let raw = CIImage(contentsOf: url, options: [.applyOrientationProperty: false]) else { return }
        let upright = raw.oriented(forExifOrientation: orientation)
        original = upright
        // ImageIO で縮小デコード。回転・反転は Photos の向きで一度だけ適用。
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 1200,
            kCGImageSourceCreateThumbnailWithTransform: false
        ]
        let small: CIImage
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            small = CIImage(cgImage: thumbnail).oriented(forExifOrientation: orientation)
        } else {
            small = SkinEngine.preview(of: upright)
        }
        preview = small
        faces = SkinEngine.detect(in: small)
    }
}

final class PhotoEditingViewController: UIViewController, PHContentEditingController {
    private var input: PHContentEditingInput?
    private var preset = PresetStore.load()
    private var session: EditingSession?
    private var pending: DispatchWorkItem?
    private var revision = 0
    private let imageView = UIImageView()
    private let status = UILabel()
    private let ink = UIColor(red: 58/255, green: 59/255, blue: 57/255, alpha: 1)
    private let fields: [(String, WritableKeyPath<NuelaPreset, Double>, Float, Float)] = [
        ("強さ", \.filterStrength, 0, 100),
        ("なめらかさ", \.smooth, 0, 70),
        ("質感を残す", \.texture, 50, 100),
        ("赤み・色ムラ", \.redness, 0, 60),
        ("唇の血色", \.lip, 0, 30)
    ]
    private var sliders: [UISlider] = []
    private var values: [UILabel] = []
    private var rows: [UIStackView] = []
    private let filterLabel = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.94, green: 0.93, blue: 0.91, alpha: 1)
        imageView.contentMode = .scaleAspectFit
        imageView.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        let panel = UIStackView()
        panel.axis = .vertical
        status.font = .systemFont(ofSize: 11)
        status.textColor = ink
        status.textAlignment = .center
        panel.addArrangedSubview(status)
        for (i, field) in fields.enumerated() {
            let title = i == 0 ? filterLabel : UILabel()
            title.text = field.0
            title.textColor = ink
            title.font = .systemFont(ofSize: 13)
            title.adjustsFontSizeToFitWidth = true
            title.widthAnchor.constraint(equalToConstant: 94).isActive = true
            let slider = UISlider()
            slider.minimumValue = field.2
            slider.maximumValue = field.3
            slider.tintColor = ink
            slider.tag = i
            slider.accessibilityLabel = field.0
            slider.addTarget(self, action: #selector(changed(_:)), for: .valueChanged)
            let value = UILabel()
            value.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
            value.textColor = ink
            value.textAlignment = .right
            value.widthAnchor.constraint(equalToConstant: 28).isActive = true
            let row = UIStackView(arrangedSubviews: [title, slider, value])
            row.spacing = 6
            row.alignment = .center
            panel.addArrangedSubview(row)
            rows.append(row)
            sliders.append(slider)
            values.append(value)
        }
        let safe = view.safeAreaLayoutGuide
        for item in [imageView, panel] as [UIView] {
            item.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(item)
            item.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 16).isActive = true
            item.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -16).isActive = true
        }
        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: safe.topAnchor, constant: 4),
            panel.topAnchor.constraint(equalTo: imageView.bottomAnchor, constant: 6),
            panel.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -6)
        ])
    }

    private func setSkinEnabled(_ enabled: Bool, message: String?) {
        status.text = message
        status.isHidden = message == nil
        for i in sliders.indices.dropFirst() {
            sliders[i].isEnabled = enabled
            rows[i].alpha = enabled ? 1 : 0.45
        }
    }

    @objc private func changed(_ slider: UISlider) {
        let i = slider.tag
        slider.value = slider.value.rounded()
        preset[keyPath: fields[i].1] = Double(slider.value)
        values[i].text = String(Int(slider.value))
        renderPreview(delay: 0.08)
    }

    private func renderPreview(delay: TimeInterval) {
        guard let session else { return }
        pending?.cancel()
        revision += 1
        let token = revision
        let settings = preset
        let work = DispatchWorkItem { [weak self, weak session] in
            guard let session, let preview = session.preview else { return }
            let photo = autoreleasepool {
                let result = FilterEngine.apply(to: preview, preset: settings, faces: session.faces)
                return FilterEngine.render(result, context: session.context)
            }
            DispatchQueue.main.async {
                guard let self, self.session === session, self.revision == token else { return }
                if let photo { self.imageView.image = photo }
            }
        }
        pending = work
        session.queue.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func canHandle(_ adjustmentData: PHAdjustmentData) -> Bool {
        adjustmentData.formatIdentifier == "com.example.nuela"
    }

    func startContentEditing(with contentEditingInput: PHContentEditingInput,
                             placeholderImage: UIImage) {
        loadViewIfNeeded()
        cancelContentEditing()
        input = contentEditingInput
        preset = PresetStore.load()
        imageView.image = placeholderImage
        let index = max(0, min(FilterEngine.names.count - 1, preset.filterIndex))
        filterLabel.text = FilterEngine.names[index] + " 強さ"
        for i in sliders.indices {
            sliders[i].value = Float(preset[keyPath: fields[i].1])
            values[i].text = String(Int(sliders[i].value))
        }
        setSkinEnabled(false, message: "顔を確認中…")
        guard let url = contentEditingInput.fullSizeImageURL else {
            status.text = "写真を読み込めませんでした"
            return
        }
        let orientation = contentEditingInput.fullSizeImageOrientation
        let edit = EditingSession()
        session = edit
        edit.queue.async { [weak self] in
            edit.prepare(url: url, orientation: orientation)
            let ready = edit.preview != nil
            let found = !edit.faces.isEmpty
            DispatchQueue.main.async {
                guard let self, self.session === edit else { return }
                guard ready else {
                    self.status.text = "写真を読み込めませんでした"
                    return
                }
                self.setSkinEnabled(found, message: found ? nil : "顔が見つからないため、フィルターのみ適用します")
            }
        }
        renderPreview(delay: 0)
    }

    func finishContentEditing(completionHandler: @escaping (PHContentEditingOutput?) -> Void) {
        guard let input, let session else { completionHandler(nil); return }
        pending?.cancel()
        revision += 1
        let settings = preset
        let output = PHContentEditingOutput(contentEditingInput: input)
        session.queue.async {
            guard let original = session.original else {
                DispatchQueue.main.async { completionHandler(nil) }
                return
            }
            do {
                let result = FilterEngine.apply(to: original, preset: settings, faces: session.faces)
                try session.context.writeJPEGRepresentation(of: result, to: output.renderedContentURL,
                                                            colorSpace: CGColorSpaceCreateDeviceRGB(),
                                                            options: [:])
                output.adjustmentData = PHAdjustmentData(formatIdentifier: "com.example.nuela",
                                                         formatVersion: "1.0",
                                                         data: try JSONEncoder().encode(settings))
                DispatchQueue.main.async { completionHandler(output) }
            } catch {
                DispatchQueue.main.async { completionHandler(nil) }
            }
        }
    }

    var shouldShowCancelConfirmation: Bool { false }

    func cancelContentEditing() {
        pending?.cancel()
        pending = nil
        session = nil
        input = nil
    }
}
