import AppKit

let args = CommandLine.arguments
guard args.count == 3, ["online", "retry"].contains(args[1]),
      let data = try? Data(contentsOf: URL(fileURLWithPath: args[2])),
      let image = NSBitmapImageRep(data: data) else { exit(1) }

let width = image.pixelsWide
let height = image.pixelsHigh

// Require the card and its state indicator in the same region, regardless of Y origin.
for mirrored in [false, true] {
    var samples = 0
    var navy = 0
    var indicator = 0
    for row in stride(from: height / 10, to: height * 22 / 100, by: 4) {
        let y = mirrored ? height - 1 - row : row
        for x in stride(from: width * 6 / 100, to: width * 17 / 100, by: 4) {
            samples += 1
            guard let color = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
            let (r, g, b) = (color.redComponent, color.greenComponent, color.blueComponent)
            if r < 0.18 && g < 0.32 && b > 0.22 && b < 0.5 && b > g && g > r { navy += 1 }
            let mint = r < 0.3 && g > 0.55 && b > 0.55
            let orange = r > 0.8 && g > 0.35 && g < 0.8 && b < 0.25
            if args[1] == "online" ? mint : orange { indicator += 1 }
        }
    }
    if navy * 3 > samples && indicator >= 5 { exit(0) }
}
exit(1)
