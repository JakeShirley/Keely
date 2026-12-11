import ImageIO
import KeyboardCore
import PhotosUI
import SwiftUI
import Theming
import UniformTypeIdentifiers

struct ThemesView: View {
    @EnvironmentObject var model: AppModel
    @State private var pickerItem: PhotosPickerItem?
    @State private var importError: String?
    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 14)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Toggle("Use a separate dark mode theme", isOn: $model.selection.followSystemAppearance)
                    .padding(.horizontal)

                slotSection(title: model.selection.followSystemAppearance ? "Light mode" : "Theme", binding: $model.selection.lightThemeID)
                if model.selection.followSystemAppearance {
                    slotSection(title: "Dark mode", binding: $model.selection.darkThemeID)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Photo themes").font(.headline)
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Label("Create from a photo", systemImage: "photo.on.rectangle")
                    }
                    .buttonStyle(.bordered)
                    if let importError { Text(importError).font(.footnote).foregroundStyle(.red) }
                    ForEach(model.customThemes) { theme in
                        HStack {
                            Text(theme.name)
                            Spacer()
                            Button("Delete", role: .destructive) { model.deleteCustom(theme) }
                        }
                    }
                }
                .padding(.horizontal)
            }
            .padding(.vertical)
        }
        .navigationTitle("Themes")
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task { await importPhoto(item) }
        }
    }

    private func slotSection(title: String, binding: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline).padding(.horizontal)
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(model.allThemes) { theme in
                    Button {
                        binding.wrappedValue = theme.id
                    } label: {
                        VStack(spacing: 6) {
                            ThemePreview(theme: theme, image: image(for: theme))
                                .frame(height: 96)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(binding.wrappedValue == theme.id ? Color.accentColor : .clear, lineWidth: 3))
                            Text(theme.name).font(.caption).foregroundStyle(.primary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
        }
    }

    private func image(for theme: KeyboardTheme) -> UIImage? {
        guard let url = model.themeStore?.imageURL(for: theme) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    /// Downsamples the photo here (in the app, not the keyboard) so the
    /// keyboard only ever loads a small JPEG within its memory budget.
    private func importPhoto(_ item: PhotosPickerItem) async {
        importError = nil
        guard let dir = model.themeStore?.imagesDirectory else {
            importError = "Photo themes need the App Group container."
            return
        }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { return }
            guard let jpeg = Self.downsampledJPEG(data, maxPixel: 1400) else {
                importError = "Couldn't read that image."
                return
            }
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let id = "photo-\(UUID().uuidString.prefix(8))"
            let name = "\(id).jpg"
            try jpeg.write(to: dir.appendingPathComponent(name), options: .atomic)
            let theme = KeyboardTheme(id: id, name: "Photo \(model.customThemes.count + 1)", palette: .dark,
                                      backgroundImage: name, imageDim: 0.35, keyBorders: false)
            model.saveCustom(theme)
            model.selection.lightThemeID = id
            if model.selection.followSystemAppearance { model.selection.darkThemeID = id }
        } catch {
            importError = "Couldn't import that photo."
        }
        pickerItem = nil
    }

    static func downsampledJPEG(_ data: Data, maxPixel: Int) -> Data? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg).jpegData(compressionQuality: 0.82)
    }
}

/// Miniature keyboard drawn with the theme's colors.
struct ThemePreview: View {
    let theme: KeyboardTheme
    var image: UIImage?

    private func color(_ c: RGBA) -> Color { Color(red: c.r, green: c.g, blue: c.b, opacity: c.a) }

    var body: some View {
        let p = theme.palette
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
                Color.black.opacity(theme.imageDim)
            } else if theme.glass {
                Rectangle().fill(.ultraThinMaterial)
            } else {
                color(p.background)
            }
            VStack(spacing: 4) {
                ForEach([10, 9, 9, 5], id: \.self) { count in
                    HStack(spacing: 3) {
                        ForEach(0 ..< count, id: \.self) { i in
                            RoundedRectangle(cornerRadius: 2)
                                .fill(count == 5 && i != 2 ? color(p.functionKeyFill) : color(p.keyFill))
                                .opacity(image != nil || theme.glass ? 0.8 : 1)
                                .frame(maxWidth: count == 5 && i == 2 ? .infinity : nil)
                        }
                    }
                }
            }
            .padding(6)
        }
    }
}
