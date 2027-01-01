import CoreImage
import UIKit

/// 向きを補正済みの画像に肌・唇、全体フィルターの順で適用する。
enum FilterEngine {
    static let names = ["なし", "抜け感", "窓あかり", "ブラッシュ", "グレージュ", "夜カフェ"]

    // (明るさ, 彩度, コントラスト, セピア, 色相回転)
    private static let params: [(Double, Double, Double, Double, Double)] = [
        (1.00, 1.00, 1.00, 0.00, 0),
        (1.15, 0.70, 1.08, 0.00, -3),   // 抜け感
        (1.09, 0.84, 1.09, 0.16, 0),    // 窓あかり
        (1.12, 0.80, 1.03, 0.06, -12),  // ブラッシュ
        (1.04, 0.42, 1.10, 0.10, 0),    // グレージュ
        (1.05, 0.90, 1.08, 0.38, 0),    // 夜カフェ
    ]

    /// 強さカーブ。抜け感・窓あかりは70→100で一段強くする（試作と同じ）。
    static func effectiveStrength(index: Int, strength: Double) -> Double {
        let s = max(0, min(100, strength)) / 100
        if s == 0 { return 0 }
        var eff = pow(s, 0.72)
        if (index == 1 || index == 2) && s > 0.7 {
            eff *= 1 + (s - 0.7) / 0.3 * 0.4
        }
        return eff
    }

    static func apply(to image: CIImage, preset: NuelaPreset) -> CIImage {
        let preview = SkinEngine.preview(of: image)
        return apply(to: image, preset: preset, faces: SkinEngine.detect(in: preview))
    }

    static func apply(to source: CIImage, preset: NuelaPreset, faces: [SkinEngine.Face]) -> CIImage {
        let image = SkinEngine.apply(to: source, preset: preset, faces: faces)
        let index = max(0, min(params.count - 1, preset.filterIndex))
        if index == 0 { return image }
        let k = effectiveStrength(index: index, strength: preset.filterStrength)
        let p = params[index]
        var result = image
        if let f = CIFilter(name: "CIColorControls") {
            f.setValue(result, forKey: kCIInputImageKey)
            f.setValue(1 + (p.0 - 1) * k, forKey: kCIInputBrightnessKey)
            f.setValue(1 + (p.1 - 1) * k, forKey: kCIInputSaturationKey)
            f.setValue(1 + (p.2 - 1) * k, forKey: kCIInputContrastKey)
            result = f.outputImage ?? result
        }
        if p.3 > 0, let f = CIFilter(name: "CISepiaTone") {
            f.setValue(result, forKey: kCIInputImageKey)
            f.setValue(p.3 * k, forKey: kCIInputIntensityKey)
            result = f.outputImage ?? result
        }
        if p.4 != 0, let f = CIFilter(name: "CIHueAdjust") {
            f.setValue(result, forKey: kCIInputImageKey)
            f.setValue(p.4 * k * .pi / 180, forKey: kCIInputAngleKey)
            result = f.outputImage ?? result
        }
        return result.cropped(to: image.extent)
    }

    static func render(_ image: CIImage, context: CIContext = CIContext()) -> UIImage? {
        guard let cg = context.createCGImage(image, from: image.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
