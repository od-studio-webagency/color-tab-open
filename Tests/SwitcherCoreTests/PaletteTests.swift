import Foundation
import Testing
@testable import SwitcherCore

@Suite struct PaletteTests {
    @Test func hasSixteenEntriesInSpecOrder() {
        let expected = [
            ("빨강", "#EC1337"), ("연두", "#8CE31D"), ("하늘", "#4CC7F0"), ("남색", "#161D69"),
            ("살구", "#FDC795"), ("보라", "#B742E4"), ("올리브", "#858016"), ("분홍", "#FF91BC"),
            ("갈색", "#825126"), ("청록", "#00C8B0"), ("파랑", "#0E57E2"), ("초록", "#1D963E"),
            ("자주", "#B1176C"), ("노랑", "#FFE01A"), ("연보라", "#C1ADF8"), ("주황", "#FC7431"),
        ]
        #expect(Palette.entries.map(\.name) == expected.map(\.0))
        #expect(Palette.entries.map(\.color.hex) == expected.map(\.1))
    }

    @Test func everyPairIsClearlyDistinct() {
        let colors = Palette.entries.map(\.color)
        for i in colors.indices {
            for j in colors.indices where j > i {
                #expect(deltaE2000(colors[i], colors[j]) >= 20, "\(colors[i].hex) vs \(colors[j].hex)")
            }
        }
    }

    @Test func parsesHex() {
        #expect(HexColor("ec1337")?.hex == "#EC1337")
        #expect(HexColor("#ec1337")?.hex == "#EC1337")
        #expect(HexColor("#12") == nil)
        #expect(HexColor("#GG0000") == nil)
        #expect(HexColor("") == nil)
    }
}

// sRGB → CIELAB → CIEDE2000
private func lab(_ c: HexColor) -> (Double, Double, Double) {
    func lin(_ v: UInt8) -> Double {
        let x = Double(v) / 255
        return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
    }
    let r = lin(c.r), g = lin(c.g), b = lin(c.b)
    let x = (r * 0.4124 + g * 0.3576 + b * 0.1805) / 0.95047
    let y = r * 0.2126 + g * 0.7152 + b * 0.0722
    let z = (r * 0.0193 + g * 0.1192 + b * 0.9505) / 1.08883
    func f(_ t: Double) -> Double { t > 0.008856 ? cbrt(t) : 7.787 * t + 16.0 / 116 }
    return (116 * f(y) - 16, 500 * (f(x) - f(y)), 200 * (f(y) - f(z)))
}

private func deltaE2000(_ c1: HexColor, _ c2: HexColor) -> Double {
    let (L1, a1, b1) = lab(c1), (L2, a2, b2) = lab(c2)
    let rad = Double.pi / 180
    let C1 = hypot(a1, b1), C2 = hypot(a2, b2), Cb = (C1 + C2) / 2
    let G = 0.5 * (1 - sqrt(pow(Cb, 7) / (pow(Cb, 7) + pow(25, 7))))
    let a1p = a1 * (1 + G), a2p = a2 * (1 + G)
    let C1p = hypot(a1p, b1), C2p = hypot(a2p, b2)
    func hue(_ b: Double, _ a: Double) -> Double { let h = atan2(b, a) / rad; return h < 0 ? h + 360 : h }
    let h1 = hue(b1, a1p), h2 = hue(b2, a2p)
    let dL = L2 - L1, dC = C2p - C1p
    var dh = h2 - h1
    if C1p * C2p == 0 { dh = 0 } else if dh > 180 { dh -= 360 } else if dh < -180 { dh += 360 }
    let dH = 2 * sqrt(C1p * C2p) * sin(dh * rad / 2)
    let Lb = (L1 + L2) / 2, Cbp = (C1p + C2p) / 2
    var hb = abs(h1 - h2) <= 180 ? (h1 + h2) / 2 : (h1 + h2 + 360) / 2
    if C1p * C2p == 0 { hb = h1 + h2 }
    let T = 1 - 0.17 * cos((hb - 30) * rad) + 0.24 * cos(2 * hb * rad)
        + 0.32 * cos((3 * hb + 6) * rad) - 0.20 * cos((4 * hb - 63) * rad)
    let dth = 30 * exp(-pow((hb - 275) / 25, 2))
    let Rc = 2 * sqrt(pow(Cbp, 7) / (pow(Cbp, 7) + pow(25, 7)))
    let Sl = 1 + 0.015 * pow(Lb - 50, 2) / sqrt(20 + pow(Lb - 50, 2))
    let Sc = 1 + 0.045 * Cbp, Sh = 1 + 0.015 * Cbp * T
    let Rt = -sin(2 * dth * rad) * Rc
    return sqrt(pow(dL / Sl, 2) + pow(dC / Sc, 2) + pow(dH / Sh, 2) + Rt * (dC / Sc) * (dH / Sh))
}
