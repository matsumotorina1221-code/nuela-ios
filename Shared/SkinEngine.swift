import CoreImage
import Vision

enum SkinEngine {
    // 顔矩形内の正規化座標を保持。Vision と CI はともに左下原点。
    struct Face {
        let box: CGRect
        let contour: [CGPoint]
        let features: [[CGPoint]]
        let outer: [CGPoint]
        let inner: [CGPoint]
    }

    static func preview(of image: CIImage) -> CIImage {
        let size = image.extent.size
        let scale = 1200 / max(size.width, size.height)
        guard scale < 1 else { return image }
        return image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    }

    static func detect(in preview: CIImage) -> [Face] {
        let request = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(ciImage: preview, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return []
        }
        return (request.results ?? []).compactMap { observation -> Face? in
            guard let marks = observation.landmarks else { return nil }
            let contour = marks.faceContour?.normalizedPoints ?? []
            let outer = marks.outerLips?.normalizedPoints ?? []
            guard contour.count >= 3 || outer.count >= 3 else { return nil }
            let nose = marks.nose?.normalizedPoints ?? []
            let bottom = nose.map { $0.y }.min() ?? 0
            let top = nose.map { $0.y }.max() ?? 0
            let nostrils = nose.filter { $0.y <= bottom + (top - bottom) * 0.45 }
            let features = [marks.leftEye, marks.rightEye, marks.leftEyebrow, marks.rightEyebrow]
                .compactMap { $0?.normalizedPoints }
            return Face(box: observation.boundingBox, contour: contour,
                        features: features + [nostrils, outer], outer: outer,
                        inner: marks.innerLips?.normalizedPoints ?? [])
        }
    }

    // 符号付きの高周波を中間画像に量子化せず、そのまま足し戻す。
    // CIColorKernel のソース形式は非推奨だが iOS 17 で利用可能。
    private static let skinKernel = CIColorKernel(source: """
        kernel vec4 skin(__sample src, __sample low, __sample wide,
                         float smoothAmount, float textureAmount, float rednessAmount) {
            vec3 base = mix(low.rgb, wide.rgb, smoothAmount);
            float red = max(base.r - max(base.g, base.b), 0.0);
            float yellow = max(min(base.r, base.g) - base.b, 0.0);
            base.r -= red * rednessAmount * 0.18;
            base.b += yellow * rednessAmount * 0.08;
            return vec4(base + (src.rgb - low.rgb) * textureAmount, src.a);
        }
        """)

    static func apply(to image: CIImage, preset: NuelaPreset, faces: [Face]) -> CIImage {
        let smooth = min(70, max(0, preset.smooth)) / 100
        let texture = min(100, max(50, preset.texture)) / 100
        let redness = min(60, max(0, preset.redness)) / 60
        let lip = min(30, max(0, preset.lip)) / 30
        var result = image
        for face in faces {
            let extent = image.extent
            let box = CGRect(x: extent.minX + face.box.minX * extent.width,
                             y: extent.minY + face.box.minY * extent.height,
                             width: face.box.width * extent.width,
                             height: face.box.height * extent.height)
            let radius = box.width * 0.035
            let area = box.insetBy(dx: -radius * 3, dy: -radius * 3).integral
            func blend(_ layer: CIImage, mask: CIImage) -> CIImage {
                let patch = layer.applyingFilter("CIBlendWithMask", parameters: [
                    kCIInputBackgroundImageKey: result, kCIInputMaskImageKey: mask
                ]).cropped(to: area.intersection(extent))
                return patch.composited(over: result).cropped(to: extent)
            }
            if (smooth > 0 || texture < 1 || redness > 0),
               let mask = mask(face, box: box, area: area, lips: false) {
                let low = image.clampedToExtent().applyingGaussianBlur(sigma: radius)
                let wide = low.applyingGaussianBlur(sigma: radius * 1.4)
                if let layer = skinKernel?.apply(extent: area, arguments: [
                    image, low, wide, smooth, texture, redness
                ]) {
                    result = blend(layer, mask: mask)
                }
            }
            if lip > 0, let mask = mask(face, box: box, area: area, lips: true) {
                let tint = image.applyingFilter("CIColorMatrix", parameters: [
                    "inputBiasVector": CIVector(x: CGFloat(lip) * 0.025, y: 0,
                                                z: CGFloat(lip) * 0.004, w: 0)
                ])
                result = blend(tint, mask: mask)
            }
        }
        return result
    }

    private static func mask(_ face: Face, box: CGRect, area: CGRect, lips: Bool) -> CIImage? {
        let outline = lips ? face.outer : face.contour
        guard outline.count >= 3,
              let ctx = CGContext(data: nil, width: Int(area.width), height: Int(area.height),
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.translateBy(x: box.minX - area.minX, y: box.minY - area.minY)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        func draw(_ points: [CGPoint], white: CGFloat, padding: CGFloat) {
            guard !points.isEmpty else { return }
            ctx.addLines(between: points.map {
                CGPoint(x: $0.x * box.width, y: $0.y * box.height)
            })
            ctx.closePath()
            ctx.setFillColor(gray: white, alpha: 1)
            ctx.setStrokeColor(gray: white, alpha: 1)
            ctx.setLineWidth(2 * padding)
            ctx.drawPath(using: padding > 0 ? .fillStroke : .fill)
        }
        draw(outline, white: 1, padding: 0)
        if lips {
            draw(face.inner, white: 0, padding: box.width * 0.002)
        } else {
            for feature in face.features {
                draw(feature, white: 0, padding: box.width * 0.025)
            }
        }
        guard let bitmap = ctx.makeImage() else { return nil }
        let hard = CIImage(cgImage: bitmap, options: [.colorSpace: NSNull()])
            .transformed(by: CGAffineTransform(translationX: area.minX, y: area.minY))
        let feather = box.width * (lips ? 0.005 : 0.015)
        let inset = hard.applyingFilter("CIMorphologyMinimum", parameters: [
            kCIInputRadiusKey: feather
        ])
        let soft = inset.applyingGaussianBlur(sigma: feather)
        // 輪郭の内側だけでフェードし、除外部分へ色を漏らさない。
        return soft.applyingFilter("CIMinimumCompositing",
                                   parameters: [kCIInputBackgroundImageKey: hard]).cropped(to: area)
    }
}
