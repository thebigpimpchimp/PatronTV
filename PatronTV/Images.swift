import CoreImage.CIFilterBuiltins
import ImageIO
import SwiftUI

/// Fills its frame with a remote image. AsyncImage tends to give up when a lazy grid
/// recycles a cell mid-download, so this loads and caches images itself.
struct RemoteImage: View {
    let url: URL?
    var maxPixels = 900
    @State private var image: UIImage?

    var body: some View {
        Rectangle()
            .fill(Color(white: 0.17))
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                }
            }
            .clipped()
            .accessibilityHidden(true)
            .task(id: url) {
                guard let url else { return image = nil }
                let loaded = await ImageStore.image(at: url, maxPixels: maxPixels)
                withAnimation(.easeOut(duration: 0.2)) { image = loaded }
            }
    }
}

private enum ImageStore {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 100
        return cache
    }()

    static func image(at url: URL, maxPixels: Int) async -> UIImage? {
        let key = "\(maxPixels) \(url.absoluteString)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let image = downsample(data, maxPixels: maxPixels) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    /// Creators upload huge images. Decode them at the size they're shown to keep memory in check.
    private static func downsample(_ data: Data, maxPixels: Int) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        return UIImage(cgImage: image)
    }
}

struct QRCode: View {
    let url: URL

    var body: some View {
        if let image = render() {
            Image(uiImage: image)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .padding(22)
                .background(.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .accessibilityLabel("QR code")
        }
    }

    private func render() -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        guard let output = filter.outputImage,
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: image)
    }
}
