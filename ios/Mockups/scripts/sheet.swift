// Lays out PNG captures as a labelled grid: rows × columns, each image scaled to `cellWidth`.
//
//   swift sheet.swift <dir> <output.png> <rows: label=prefix,…> <columns: label=suffix,…>
//
// Reads <dir>/<prefix>-<suffix>.png for every row and column. CoreGraphics only, so it runs on
// any Mac with Xcode and needs no packages.
import AppKit

let args = CommandLine.arguments
guard args.count == 5 else {
    FileHandle.standardError.write(Data("usage: swift sheet.swift <dir> <output.png> <rows> <columns>\n".utf8))
    exit(2)
}
let dir = URL(fileURLWithPath: args[1])
let output = URL(fileURLWithPath: args[2])
func pairs(_ spec: String) -> [(label: String, key: String)] {
    spec.split(separator: ",").map { item in
        let parts = item.split(separator: "=", maxSplits: 1).map(String.init)
        return (parts[0], parts.count > 1 ? parts[1] : parts[0])
    }
}
let rows = pairs(args[3])
let columns = pairs(args[4])

let cellWidth: CGFloat = 600
let gap: CGFloat = 28
let rowLabelWidth: CGFloat = rows.count > 1 ? 260 : 0
let headerHeight: CGFloat = 90

func load(_ name: String) -> CGImage {
    let url = dir.appendingPathComponent(name)
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else {
        FileHandle.standardError.write(Data("cannot read \(url.path)\n".utf8))
        exit(1)
    }
    return image
}

let images = rows.map { row in columns.map { load("\(row.key)-\($0.key).png") } }
let first = images[0][0]
let cellHeight = cellWidth * CGFloat(first.height) / CGFloat(first.width)
let width = rowLabelWidth + CGFloat(columns.count) * cellWidth + CGFloat(columns.count + 1) * gap
let height = headerHeight + CGFloat(rows.count) * cellHeight + CGFloat(rows.count + 1) * gap

let context = CGContext(
    data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
context.setFillColor(CGColor(gray: 0.13, alpha: 1))
context.fill(CGRect(x: 0, y: 0, width: width, height: height))

/// Draws `text` with its top-left at (x, top) in a top-down coordinate space, wrapped to `maxWidth`.
func draw(
    _ text: String, x: CGFloat, top: CGFloat, size: CGFloat, weight: NSFont.Weight, maxWidth: CGFloat,
    center: Bool = false
) {
    let style = NSMutableParagraphStyle()
    style.alignment = center ? .center : .left
    let string = NSAttributedString(
        string: text,
        attributes: [
            .font: NSFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: NSColor(white: 0.95, alpha: 1),
            .paragraphStyle: style,
        ])
    let framesetter = CTFramesetterCreateWithAttributedString(string)
    let box = CGRect(x: x, y: height - top - 400, width: maxWidth, height: 400)
    let frame = CTFramesetterCreateFrame(framesetter, CFRange(), CGPath(rect: box, transform: nil), nil)
    CTFrameDraw(frame, context)
}

for (c, column) in columns.enumerated() {
    let x = rowLabelWidth + gap + CGFloat(c) * (cellWidth + gap)
    draw(column.label, x: x, top: 26, size: 40, weight: .bold, maxWidth: cellWidth, center: true)
}
for (r, row) in rows.enumerated() {
    let top = headerHeight + gap + CGFloat(r) * (cellHeight + gap)
    if rowLabelWidth > 0 {
        draw(row.label, x: gap, top: top + cellHeight / 2 - 50, size: 40, weight: .bold, maxWidth: rowLabelWidth - gap)
    }
    for c in columns.indices {
        let x = rowLabelWidth + gap + CGFloat(c) * (cellWidth + gap)
        context.draw(images[r][c], in: CGRect(x: x, y: height - top - cellHeight, width: cellWidth, height: cellHeight))
    }
}

let destination = CGImageDestinationCreateWithURL(output as CFURL, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(destination, context.makeImage()!, nil)
guard CGImageDestinationFinalize(destination) else { exit(1) }
print(output.path)
