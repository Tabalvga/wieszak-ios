import UIKit

/// Pamięć podręczna zdjęć (RAM + dysk). Obsługuje zdjęcia z Vinted/OLX oraz lokalne pliki.
final class ImageCache {
    static let shared = ImageCache()

    private let memory = NSCache<NSString, UIImage>()
    private let session: URLSession
    private let diskDirectory: URL

    init() {
        memory.totalCostLimit = 120 * 1024 * 1024
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 60
        config.httpAdditionalHeaders = [
            "Accept": "image/avif,image/webp,image/apng,image/*,*/*;q=0.8",
            "Accept-Language": "pl-PL,pl;q=0.9",
        ]
        session = URLSession(configuration: config)
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        diskDirectory = caches.appendingPathComponent("WieszakImages", isDirectory: true)
        try? FileManager.default.createDirectory(at: diskDirectory, withIntermediateDirectories: true)
    }

    func cachedImage(for urlString: String) -> UIImage? {
        guard !urlString.isEmpty else { return nil }
        return memory.object(forKey: urlString as NSString)
    }

    func image(for urlString: String) async -> UIImage? {
        guard !urlString.isEmpty else { return nil }
        if let cached = memory.object(forKey: urlString as NSString) { return cached }

        if urlString.hasPrefix("file://") || urlString.hasPrefix("/") {
            let path: String
            if urlString.hasPrefix("file://") {
                path = URL(string: urlString)?.path ?? String(urlString.dropFirst(7))
            } else {
                path = urlString
            }
            if let image = UIImage(contentsOfFile: path) {
                memory.setObject(image, forKey: urlString as NSString, cost: 2 * 1024 * 1024)
                return image
            }
            return nil
        }

        guard let url = URL(string: urlString) else { return nil }
        let diskURL = diskDirectory.appendingPathComponent(ImageCache.hash(urlString))
        if let data = try? Data(contentsOf: diskURL), let image = UIImage(data: data) {
            memory.setObject(image, forKey: urlString as NSString, cost: data.count)
            return image
        }
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
            if let image = UIImage(data: data) {
                memory.setObject(image, forKey: urlString as NSString, cost: data.count)
                try? data.write(to: diskURL, options: .atomic)
                return image
            }
        } catch {
            return nil
        }
        return nil
    }

    private static func hash(_ text: String) -> String {
        var value: UInt64 = 1469598103934665603
        for byte in text.utf8 {
            value ^= UInt64(byte)
            value = value &* 1099511628211
        }
        return String(value, radix: 16)
    }
}

extension UIImage {
    /// Zdjęcie do wysyłki: obrócone wg EXIF i zmniejszone do `maxSide`.
    func normalizedForUpload(maxSide: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        let scale = longest > maxSide ? maxSide / longest : 1
        let target = CGSize(width: max(1, (size.width * scale).rounded()), height: max(1, (size.height * scale).rounded()))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        return renderer.image { _ in
            UIColor.white.setFill()
            UIRectFill(CGRect(origin: .zero, size: target))
            self.draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
