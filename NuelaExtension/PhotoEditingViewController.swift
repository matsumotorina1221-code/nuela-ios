import UIKit
import Photos
import PhotosUI
import CoreImage

/// 写真アプリの編集画面から呼ばれる拡張。
/// 開いた時点で保存済みプリセットを当て、強さだけ変えて完了できる。
final class PhotoEditingViewController: UIViewController, PHContentEditingController {
    private var input: PHContentEditingInput?
    private var preset = PresetStore.load()
    private let context = CIContext()
    private var originalImage: CIImage?

    private let imageView = UIImageView()
    private let strengthSlider = UISlider()
    private let strengthLabel = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.94, green: 0.93, blue: 0.91, alpha: 1) // 生成り
        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        strengthSlider.minimumValue = 0
        strengthSlider.maximumValue = 100
        strengthSlider.value = Float(preset.filterStrength)
        strengthSlider.addTarget(self, action: #selector(strengthChanged), for: .valueChanged)
        strengthSlider.translatesAutoresizingMaskIntoConstraints = false
        strengthLabel.textAlignment = .center
        strengthLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(imageView)
        view.addSubview(strengthLabel)
        view.addSubview(strengthSlider)
        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            imageView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            imageView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            strengthLabel.topAnchor.constraint(equalTo: imageView.bottomAnchor, constant: 12),
            strengthLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            strengthLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            strengthSlider.topAnchor.constraint(equalTo: strengthLabel.bottomAnchor, constant: 8),
            strengthSlider.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            strengthSlider.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            strengthSlider.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -20),
        ])
        updateLabel()
    }

    @objc private func strengthChanged() {
        preset.filterStrength = Double(strengthSlider.value)
        updateLabel()
        renderPreview()
    }

    private func updateLabel() {
        let name = FilterEngine.names[max(0, min(FilterEngine.names.count - 1, preset.filterIndex))]
        strengthLabel.text = "\(name) \(Int(preset.filterStrength))"
    }

    private func renderPreview() {
        guard let originalImage else { return }
        let filtered = FilterEngine.apply(to: originalImage, preset: preset)
        imageView.image = FilterEngine.render(filtered, context: context)
    }

    // MARK: - PHContentEditingController

    func canHandle(_ adjustmentData: PHAdjustmentData) -> Bool {
        adjustmentData.formatIdentifier == "com.example.nuela"
    }

    func startContentEditing(with contentEditingInput: PHContentEditingInput,
                             placeholderImage: UIImage) {
        input = contentEditingInput
        preset = PresetStore.load()
        strengthSlider.value = Float(preset.filterStrength)
        updateLabel()
        if let url = contentEditingInput.fullSizeImageURL,
           let image = CIImage(contentsOf: url) {
            originalImage = image
            renderPreview()
        } else {
            imageView.image = placeholderImage
        }
    }

    func finishContentEditing(completionHandler: @escaping (PHContentEditingOutput?) -> Void) {
        guard let input, let originalImage else { completionHandler(nil); return }
        let output = PHContentEditingOutput(contentEditingInput: input)
        let filtered = FilterEngine.apply(to: originalImage, preset: preset)
        // フルサイズのまま書き出す（寸法を落とさない）
        if let data = context.jpegRepresentation(of: filtered,
                                                  colorSpace: CGColorSpaceCreateDeviceRGB(),
                                                  options: [:]) {
            do {
                try data.write(to: output.renderedContentURL)
                if let presetData = try? JSONEncoder().encode(preset) {
                    output.adjustmentData = PHAdjustmentData(
                        formatIdentifier: "com.example.nuela",
                        formatVersion: "1.0",
                        data: presetData)
                }
                completionHandler(output)
                return
            } catch {
                completionHandler(nil)
                return
            }
        }
        completionHandler(nil)
    }

    var shouldShowCancelConfirmation: Bool { false }

    func cancelContentEditing() {}
}
