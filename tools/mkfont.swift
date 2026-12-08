// Usage: swift mkfont.swift <ttf> <pxSize> <charset.txt> <outDir> <name>
// 出力: AngelCode BMFont テキスト形式の <name>.fnt と <name>.png（8bit グレースケール・黒地に白、1 ページ）
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
let ttf = URL(fileURLWithPath: args[1])
let size = CGFloat(Double(args[2])!)
let charset = try! String(contentsOfFile: args[3], encoding: .utf8)
let outDir = URL(fileURLWithPath: args[4])
let name = args[5]

let descs = CTFontManagerCreateFontDescriptorsFromURL(ttf as CFURL) as! [CTFontDescriptor]
let font = CTFontCreateWithFontDescriptor(descs[0], size, nil)
let ascent = ceil(CTFontGetAscent(font))
let descent = ceil(CTFontGetDescent(font))
let lineH = Int(ascent + descent)

struct G { let id: Int; let glyph: CGGlyph; let adv: Int; let w: Int }
var glyphs: [G] = []
for scalar in charset.unicodeScalars {
    var u = [UniChar](String(scalar).utf16)
    var g = [CGGlyph](repeating: 0, count: u.count)
    guard CTFontGetGlyphsForCharacters(font, &u, &g, u.count), g[0] != 0 else { continue }
    var adv = CGSize.zero
    CTFontGetAdvancesForGlyphs(font, .horizontal, &g, &adv, 1)
    let a = Int(adv.width.rounded())
    glyphs.append(G(id: Int(scalar.value), glyph: g[0], adv: a, w: max(a, 1) + 1))
}

let atlasW = 2048
var x = 0, y = 0
var places: [(G, Int, Int)] = []
for g in glyphs {
    if x + g.w > atlasW { x = 0; y += lineH + 1 }
    places.append((g, x, y))
    x += g.w + 1
}
let atlasH = y + lineH + 1

// Garmin 推奨の BMFont 出力（8bit・全チャンネル glyph）に合わせ、黒地に白の 8bit グレースケールで出す。
// RGBA（白＋アルファ）にすると monkeyc がアンチエイリアス情報を拾わず 1bit 相当になる
let cs = CGColorSpaceCreateDeviceGray()
let ctx = CGContext(data: nil, width: atlasW, height: atlasH, bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.none.rawValue)!
ctx.setFillColor(gray: 0, alpha: 1)
ctx.fill(CGRect(x: 0, y: 0, width: atlasW, height: atlasH))
ctx.setFillColor(gray: 1, alpha: 1)
ctx.setShouldAntialias(true)
ctx.setAllowsFontSmoothing(false)
for (g, px, py) in places {
    var glyph = g.glyph
    // CG は左下原点。セル上端 py からベースラインまで ascent
    var pos = CGPoint(x: CGFloat(px), y: CGFloat(atlasH - py) - ascent)
    CTFontDrawGlyphs(font, &glyph, &pos, 1, ctx)
}
let img = ctx.makeImage()!
let pngURL = outDir.appendingPathComponent("\(name).png")
let dest = CGImageDestinationCreateWithURL(pngURL as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, img, nil)
CGImageDestinationFinalize(dest)

var fnt = "info face=\"\(name)\" size=\(Int(size)) bold=0 italic=0 charset=\"\" unicode=1 stretchH=100 smooth=1 aa=1 padding=0,0,0,0 spacing=1,1\n"
fnt += "common lineHeight=\(lineH) base=\(Int(ascent)) scaleW=\(atlasW) scaleH=\(atlasH) pages=1 packed=0\n"
fnt += "page id=0 file=\"\(name).png\"\n"
fnt += "chars count=\(places.count)\n"
for (g, px, py) in places {
    fnt += "char id=\(g.id) x=\(px) y=\(py) width=\(g.w) height=\(lineH) xoffset=0 yoffset=0 xadvance=\(g.adv) page=0 chnl=15\n"
}
try! fnt.write(to: outDir.appendingPathComponent("\(name).fnt"), atomically: true, encoding: .utf8)
print("glyphs=\(places.count) lineHeight=\(lineH) atlas=\(atlasW)x\(atlasH)")
