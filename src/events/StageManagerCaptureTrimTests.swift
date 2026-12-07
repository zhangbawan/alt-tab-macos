import XCTest
import CoreGraphics

final class StageManagerCaptureTrimTests: XCTestCase {
    /// Creates an RGBA `CGImage` of size `canvas` with a single opaque rectangle placed at
    /// `topLeftRect` (in top-left pixel coordinates, matching `CGImage.cropping(to:)`).
    private func makeTestImage(canvas: CGSize, opaqueTopLeftRect: CGRect) -> CGImage {
        let w = Int(canvas.width)
        let h = Int(canvas.height)
        var raw = [UInt8](repeating: 0, count: w * h * 4)
        let x0 = max(0, Int(opaqueTopLeftRect.minX))
        let x1 = min(w, Int(opaqueTopLeftRect.maxX))
        let y0 = max(0, Int(opaqueTopLeftRect.minY))
        let y1 = min(h, Int(opaqueTopLeftRect.maxY))
        for y in y0..<y1 {
            for x in x0..<x1 {
                let i = (y * w + x) * 4
                raw[i] = 200     // R
                raw[i + 1] = 80  // G
                raw[i + 2] = 40  // B
                raw[i + 3] = 255 // A
            }
        }
        let provider = CGDataProvider(data: Data(raw) as CFData)!
        return CGImage(
            width: w, height: h,
            bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }

    private func alphaAt(_ image: CGImage, x: Int, y: Int) -> UInt8 {
        var pixel = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        // Draw only the requested pixel (top-left y -> Quartz bottom-left offset)
        let quartzY = CGFloat(image.height - 1 - y)
        ctx.draw(image, in: CGRect(x: -CGFloat(x), y: -quartzY, width: CGFloat(image.width), height: CGFloat(image.height)))
        return pixel[3]
    }

    func testTrimsTopLeftStageManagerMiniature() {
        // Simulate a 1280x1024 full canvas with only a 205x162 Stage Manager miniature at top-left
        let img = makeTestImage(canvas: CGSize(width: 1280, height: 1024),
                                opaqueTopLeftRect: CGRect(x: 0, y: 0, width: 205, height: 162))
        let result = StageManagerCaptureTrim.trimIfMiniature(img)
        XCTAssertTrue(result.wasTrimmed)
        XCTAssertFalse(result.isBlank)
        XCTAssertEqual(result.fullPixelSize, CGSize(width: 1280, height: 1024))
        XCTAssertEqual(result.image.width, 205, accuracy: 8)
        XCTAssertEqual(result.image.height, 162, accuracy: 8)
        // Verify we actually cropped the TOP-LEFT opaque region (not flipped bottom-left transparent!)
        XCTAssertGreaterThan(alphaAt(result.image, x: result.image.width / 2, y: result.image.height / 2), 200)
    }

    func testTrimsLowerLeftStripStageManagerMiniature() {
        // Real macOS 26.1 Stage Manager strip capture: 1280x1328 canvas with 94x167 miniature at (15, 1042)
        let img = makeTestImage(canvas: CGSize(width: 1280, height: 1328),
                                opaqueTopLeftRect: CGRect(x: 15, y: 1042, width: 94, height: 167))
        let result = StageManagerCaptureTrim.trimIfMiniature(img)
        XCTAssertTrue(result.wasTrimmed)
        XCTAssertFalse(result.isBlank)
        XCTAssertEqual(result.image.width, 94, accuracy: 12)
        XCTAssertEqual(result.image.height, 167, accuracy: 12)
        XCTAssertGreaterThan(alphaAt(result.image, x: result.image.width / 2, y: result.image.height / 2), 200)
    }

    func testLeavesFullSizeWindowUntouched() {
        let img = makeTestImage(canvas: CGSize(width: 1280, height: 1024),
                                opaqueTopLeftRect: CGRect(x: 20, y: 20, width: 1240, height: 984))
        let result = StageManagerCaptureTrim.trimIfMiniature(img)
        XCTAssertFalse(result.wasTrimmed)
        XCTAssertFalse(result.isBlank)
        XCTAssertEqual(result.image.width, 1280)
        XCTAssertEqual(result.image.height, 1024)
    }

    func testDetectsFullyTransparentBlankImage() {
        let img = makeTestImage(canvas: CGSize(width: 400, height: 300),
                                opaqueTopLeftRect: .zero)
        let result = StageManagerCaptureTrim.trimIfMiniature(img)
        XCTAssertFalse(result.wasTrimmed)
        XCTAssertTrue(result.isBlank)
        XCTAssertNil(result.opaquePixelRect)
    }
}
