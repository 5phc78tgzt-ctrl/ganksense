import AppKit

// SwiftUI ImageRenderer replaces AppKit controls with yellow placeholder blocks.
// A valid PNG with the expected dimensions is not enough to validate a quick panel.
for path in CommandLine.arguments.dropFirst() {
    let bytes = try Data(contentsOf: URL(fileURLWithPath:path))
    guard let bitmap = NSBitmapImageRep(data:bytes) else { exit(1) }
    var placeholders = 0
    for x in stride(from:max(0,bitmap.pixelsWide-340),to:bitmap.pixelsWide,by:4) {
        for y in stride(from:bitmap.pixelsHigh/2-160,to:bitmap.pixelsHigh/2+160,by:4) {
            if let c = bitmap.colorAt(x:x,y:y)?.usingColorSpace(NSColorSpace.sRGB),
               c.redComponent > 0.96, abs(c.greenComponent - 0.8) < 0.05, c.blueComponent < 0.05 {
                placeholders += 1
            }
        }
    }
    guard placeholders < 100 else { fatalError("Missing controls in \(path)") }
}
