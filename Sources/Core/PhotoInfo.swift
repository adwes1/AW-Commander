import Foundation
import ImageIO
import UniformTypeIdentifiers

public struct PhotoInfo: Sendable {
    public let camera: String
    public let lens: String
    public let settings: [String]
    public let captured: String
    public let dimensions: String

    public static func read(_ url: URL) -> PhotoInfo? {
        guard UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true,
              !url.hasDirectoryPath, !Task.isCancelled else { return nil }
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options),
              !Task.isCancelled,
              let data = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any]
        else { return nil }
        return PhotoInfo(data)
    }

    init?(_ data: [CFString: Any]) {
        let exif = data[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let tiff = data[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let aux = data[kCGImagePropertyExifAuxDictionary] as? [CFString: Any] ?? [:]
        func text(_ value: Any?) -> String {
            (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        func number(_ key: CFString) -> Double? {
            guard let n = (exif[key] as? NSNumber)?.doubleValue, n.isFinite, n > 0 else { return nil }
            return n
        }
        func decimal(_ value: Double) -> String {
            value.formatted(.number.locale(Locale(identifier: "de_DE")).grouping(.never).precision(.fractionLength(0...2)))
        }
        let make = text(tiff[kCGImagePropertyTIFFMake])
        let model = text(tiff[kCGImagePropertyTIFFModel])
        camera = model.lowercased().hasPrefix(make.lowercased()) ? model :
            [make, model].filter { !$0.isEmpty }.joined(separator: " ")
        lens = text(exif[kCGImagePropertyExifLensModel] ?? aux[kCGImagePropertyExifAuxLensModel])
        var values = [String]()
        if let length = number(kCGImagePropertyExifFocalLength) { values.append(decimal(length) + " mm") }
        if let aperture = number(kCGImagePropertyExifFNumber) { values.append("ƒ/" + decimal(aperture)) }
        if let seconds = number(kCGImagePropertyExifExposureTime) {
            let reciprocal = 1 / seconds
            if reciprocal >= 2 && reciprocal.isFinite && abs(reciprocal.rounded() - reciprocal) < 0.02 {
                values.append("1/" + decimal(reciprocal.rounded()) + " s")
            } else {
                values.append(decimal(seconds) + " s")
            }
        }
        let iso = (exif[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber])?.first?.doubleValue ??
            number(kCGImagePropertyExifISOSpeedRatings)
        if let iso, iso > 0 && iso.isFinite { values.append("ISO " + decimal(iso)) }
        settings = values
        let date = text(exif[kCGImagePropertyExifDateTimeOriginal] ?? exif[kCGImagePropertyExifDateTimeDigitized])
        let parts = date.split(separator: " ")
        let day = parts.first?.split(separator: ":") ?? []
        captured = day.count == 3 ? day.reversed().joined(separator: ".") + (parts.count > 1 ? " " + parts[1] : "") : date
        guard !camera.isEmpty || !lens.isEmpty || !settings.isEmpty || !captured.isEmpty else { return nil }
        if let w = data[kCGImagePropertyPixelWidth] as? Int, let h = data[kCGImagePropertyPixelHeight] as? Int {
            let rotated = (5...8).contains(data[kCGImagePropertyOrientation] as? Int ?? 1)
            dimensions = "\(rotated ? h : w) × \(rotated ? w : h) px"
        } else { dimensions = "" }
    }
}
