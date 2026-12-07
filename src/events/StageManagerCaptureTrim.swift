import CoreGraphics
import Foundation

/// On macOS 26 with Stage Manager enabled, WindowServer parks inactive-stage windows off-screen as small
/// strip miniatures (e.g. x = -307, 137×103). Capturing those windows with `CGSHWCaptureWindowList(..., .fullSize)`
/// returns a full-size transparent `CGImage` canvas with only the tiny strip miniature painted in the top-left
/// corner. `StageManagerCaptureTrim` detects that top-left-only opaque bounding box via a lightweight alpha-only
/// raster pass and crops out the empty transparent margins so the tile renders full-bleed instead of stranded in
/// the top-left corner.
enum StageManagerCaptureTrim {
    struct Result {
        let image: CGImage
        let wasTrimmed: Bool
        let fullPixelSize: CGSize
        let opaquePixelRect: CGRect?
    }

    private static let sampleMaxDimension = 256
    private static let alphaThreshold: UInt8 = 16
    /// A real full-size window (even with macOS drop shadow padding) covers well over 85% of its canvas.
    /// Only treat a frame as a Stage Manager top-left miniature when opaque content is strictly smaller
    /// on BOTH axes and anchored near the top-left origin.
    private static let maxMiniatureCoverageRatio: CGFloat = 0.85
    private static let maxTopLeftOriginRatio: CGFloat = 0.15
    private static let minOpaqueDimensionPx = 24

    static func trimIfTopLeftMiniature(_ image: CGImage) -> Result {
        let imgW = image.width
        let imgH = image.height
        let fullSize = CGSize(width: imgW, height: imgH)
        guard imgW >= minOpaqueDimensionPx, imgH >= minOpaqueDimensionPx else {
            return Result(image: image, wasTrimmed: false, fullPixelSize: fullSize, opaquePixelRect: nil)
        }
        let analysis = analyzeOpaqueBounds(image)
        guard let cropRect = analysis.miniatureCropRect, let cropped = image.cropping(to: cropRect) else {
            return Result(image: image, wasTrimmed: false, fullPixelSize: fullSize, opaquePixelRect: analysis.opaquePixelRect)
        }
        return Result(image: cropped, wasTrimmed: true, fullPixelSize: fullSize, opaquePixelRect: analysis.opaquePixelRect)
    }

    /// Returns a crop rect in `CGImage` top-left pixel coordinates when opaque pixels occupy only a
    /// top-left sub-region of the canvas, or `nil` for normal full-canvas frames.
    static func detectTopLeftMiniatureRect(_ image: CGImage) -> CGRect? {
        analyzeOpaqueBounds(image).miniatureCropRect
    }

    private static func analyzeOpaqueBounds(_ image: CGImage) -> (opaquePixelRect: CGRect?, miniatureCropRect: CGRect?) {
        let imgW = image.width
        let imgH = image.height
        let scale = min(1.0, CGFloat(sampleMaxDimension) / CGFloat(max(imgW, imgH)))
        let sw = max(1, Int((CGFloat(imgW) * scale).rounded()))
        let sh = max(1, Int((CGFloat(imgH) * scale).rounded()))
        var rgba = [UInt8](repeating: 0, count: sw * sh * 4)
        guard let ctx = CGContext(data: &rgba, width: sw, height: sh, bitsPerComponent: 8, bytesPerRow: sw * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return (nil, nil)
        }
        ctx.interpolationQuality = .none
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: sw, height: sh))
        var minX = sw
        var maxX = -1
        var minY = sh
        var maxY = -1
        for y in 0..<sh {
            let rowStart = y * sw * 4
            for x in 0..<sw where rgba[rowStart + x * 4 + 3] > alphaThreshold {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
        guard maxX >= minX, maxY >= minY else { return (nil, nil) }
        let scaleX = CGFloat(imgW) / CGFloat(sw)
        let scaleY = CGFloat(imgH) / CGFloat(sh)
        let cropX = max(0, Int(floor(CGFloat(minX) * scaleX)))
        let cropY = max(0, Int(floor(CGFloat(minY) * scaleY)))
        let cropMaxX = min(imgW, Int(ceil(CGFloat(maxX + 1) * scaleX)))
        let cropMaxY = min(imgH, Int(ceil(CGFloat(maxY + 1) * scaleY)))
        let cropW = cropMaxX - cropX
        let cropH = cropMaxY - cropY
        let opaqueRect = CGRect(x: cropX, y: cropY, width: cropW, height: cropH)
        let occW = maxX - minX + 1
        let occH = maxY - minY + 1
        let widthRatio = CGFloat(occW) / CGFloat(sw)
        let heightRatio = CGFloat(occH) / CGFloat(sh)
        let originXRatio = CGFloat(minX) / CGFloat(sw)
        let originYRatio = CGFloat(minY) / CGFloat(sh)
        guard widthRatio < maxMiniatureCoverageRatio,
              heightRatio < maxMiniatureCoverageRatio,
              originXRatio < maxTopLeftOriginRatio,
              originYRatio < maxTopLeftOriginRatio,
              cropW >= minOpaqueDimensionPx, cropH >= minOpaqueDimensionPx else {
            return (opaqueRect, nil)
        }
        return (opaqueRect, opaqueRect)
    }
}
