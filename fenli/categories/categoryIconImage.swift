// version: 1.0
// author: wilbur
// decription: 从文件或照片生成类别图标，随账本保存透明 PNG 缩略图。

import CoreTransferable
import Foundation
import ImageIO
import UniformTypeIdentifiers
import WebKit

struct CategoryIconImage: Transferable {
    let value: String

    enum ImportError: LocalizedError {
        case invalidImage
        case emptySVG
        case largeImage
        case largeSVG

        var errorDescription: String? {
            switch self {
            case .invalidImage: "无法识别图片，请选择有效的 SVG、PNG 或 JPG 图片。"
            case .emptySVG: "SVG 没有可见内容，请选择其他图片。"
            case .largeImage: "图片分辨率过高，请缩小后重试。"
            case .largeSVG: "SVG 文件过大，请选择不超过 4 MB 的文件。"
            }
        }
    }

    static let fileTypes: [UTType] = [.svg, .png, .jpeg]
    private static let maxSide = 160

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .png) { try await load(from: $0.file) }
        FileRepresentation(importedContentType: .jpeg) { try await load(from: $0.file) }
    }

    @concurrent
    static func load(from url: URL) async throws -> Self {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        try Task.checkCancellation()
        if url.pathExtension.lowercased() == "svg" {
            let limit = 4 * 1024 * 1024
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            guard let data = try file.read(upToCount: limit + 1) else { throw ImportError.invalidImage }
            guard data.count <= limit else { throw ImportError.largeSVG }
            return try await renderSVG(data.base64EncodedString())
        }
        return try thumbnail(from: url)
    }

    private static func thumbnail(from url: URL) throws -> Self {
        let options: [CFString: Any] = [
            kCGImageSourceAllowableTypes: [UTType.png.identifier, UTType.jpeg.identifier],
            kCGImageSourceShouldCache: false,
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options as CFDictionary),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int, width > 0,
            let height = properties[kCGImagePropertyPixelHeight] as? Int, height > 0
        else { throw ImportError.invalidImage }
        guard width <= 100_000_000 / height else { throw ImportError.largeImage }

        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        let data = NSMutableData()
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary),
            CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
            let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { throw ImportError.invalidImage }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw ImportError.invalidImage }
        return Self(value: data.base64EncodedString())
    }

    @MainActor
    private static func renderSVG(_ source: String) async throws -> Self {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: configuration)
        // 用图片模式隔离 SVG，避免把导入内容作为网页或脚本执行。
        let script = """
            const image = new Image();
            image.src = 'data:image/svg+xml;base64,' + source;
            await image.decode();
            const width = image.naturalWidth, height = image.naturalHeight;
            if (!width || !height) return null;
            const scale = maxSide / Math.max(width, height);
            const canvas = document.createElement('canvas');
            canvas.width = Math.max(1, Math.round(width * scale));
            canvas.height = Math.max(1, Math.round(height * scale));
            const context = canvas.getContext('2d');
            context.drawImage(image, 0, 0, canvas.width, canvas.height);
            const pixels = context.getImageData(0, 0, canvas.width, canvas.height).data;
            if (!pixels.some((value, index) => index % 4 === 3 && value > 0)) return null;
            return canvas.toDataURL('image/png').split(',')[1];
            """
        let result = try? await view.callAsyncJavaScript(
            script, arguments: ["source": source, "maxSide": maxSide], in: nil, contentWorld: .defaultClient)
        if result is NSNull { throw ImportError.emptySVG }
        guard let value = result as? String, !value.isEmpty else { throw ImportError.invalidImage }
        return Self(value: value)
    }

    @MainActor
    private static let cache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 64
        cache.totalCostLimit = 8 * 1024 * 1024
        return cache
    }()

    @MainActor
    static func image(for value: String) -> CGImage? {
        let key = value as NSString
        if let image = cache.object(forKey: key) { return image }
        let options = [kCGImageSourceAllowableTypes: [UTType.png.identifier]] as CFDictionary
        guard let data = Data(base64Encoded: value),
            let source = CGImageSourceCreateWithData(data as CFData, options),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
            image.width <= maxSide, image.height <= maxSide
        else { return nil }
        cache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
        return image
    }
}
