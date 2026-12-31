import Foundation

/// 本体アプリと写真編集拡張で共有する「いつもの加工」設定。
struct NuelaPreset: Codable, Equatable {
    var filterIndex: Int = 1        // 0なし 1抜け感 2窓あかり 3ブラッシュ 4グレージュ 5夜カフェ
    var filterStrength: Double = 70 // 0-100
    var smooth: Double = 35         // なめらかさ 0-70
    var texture: Double = 70        // 質感を残す 50-100
    var redness: Double = 30        // 赤み・色ムラ 0-60
    var lip: Double = 10            // 唇の血色 0-30
}

enum PresetStore {
    // 本番では自分のApp Group IDに差し替える。未設定でも既定値で動く。
    static let suiteName = "group.com.example.nuela"
    private static let key = "nuela.preset.v1"

    static func load() -> NuelaPreset {
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        guard let data = defaults.data(forKey: key),
              let preset = try? JSONDecoder().decode(NuelaPreset.self, from: data)
        else { return NuelaPreset() }
        return preset
    }

    static func save(_ preset: NuelaPreset) {
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        if let data = try? JSONEncoder().encode(preset) {
            defaults.set(data, forKey: key)
        }
    }
}
