import SwiftUI

/// 本体アプリ：最初に一度だけ「いつもの加工」を作る画面。
struct ContentView: View {
    @State private var preset = PresetStore.load()

    var body: some View {
        NavigationStack {
            Form {
                Section("フィルター") {
                    Picker("フィルター", selection: $preset.filterIndex) {
                        ForEach(0..<FilterEngine.names.count, id: \.self) { i in
                            Text(FilterEngine.names[i]).tag(i)
                        }
                    }
                    slider("強さ", value: $preset.filterStrength, range: 0...100)
                }
                Section("ぼかさない美肌") {
                    slider("なめらかさ", value: $preset.smooth, range: 0...70)
                    slider("質感を残す", value: $preset.texture, range: 50...100)
                    slider("赤み・色ムラ", value: $preset.redness, range: 0...60)
                    slider("唇の血色", value: $preset.lip, range: 0...30)
                }
                Section {
                    Text("保存すると、写真アプリの編集画面（…）から nuéla を選ぶだけで、この設定が当たります。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("nuéla")
            .onChange(of: preset) { _, newValue in PresetStore.save(newValue) }
        }
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading) {
            HStack { Text(title); Spacer(); Text("\(Int(value.wrappedValue))").foregroundStyle(.secondary) }
            Slider(value: value, in: range, step: 1)
        }
    }
}
