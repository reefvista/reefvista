import SwiftUI
import ReefCore

// Pictograms for the test steps and color-change card, like in the web app (app.js: pictogramType, sampleProgression,
// pictogram, testBar/testStrip). Own drawings, no manufacturer images. The sample colors are approximations
// of the usual color reactions, not manufacturer data – changeable per test in the web app under “Edit”.

nonisolated enum TestPictogram {
    /// Color of the sample before and after the reaction per value (like PROBENFARBE in app.js).
    static let sampleColors: [String: (String, String)] = [
        "nitrate": ("#f6eef0", "#d6336c"), "phosphate": ("#eef4fa", "#1f6fd1"), "calcium": ("#ed93b1", "#378add"),
        "magnesium": ("#ed93b1", "#378add"), "kh": ("#378add", "#f08c3a"), "potassium": ("#eeeaf8", "#7f77dd"),
        // like PROBENFARBE in app.js: nitrite pink (Griess), ammonium yellow → green (salicylate), copper violet, silicate yellow → blue
        "no2": ("#f6eef0", "#d6336c"), "nh4": ("#efe08a", "#3f9a5a"), "cu": ("#eef4fa", "#7b4fb3"), "sio4": ("#f3e7a2", "#378add"),
    ]
    /// Color of an uncolored sample (aquarium water before the first reagent).
    static let uncolored = "#eef3f6"
    /// Color for a color word named in the step (approximation).
    static let wordColor = ["rosa": "#f2a7c3", "pink": "#e64980", "rot": "#e03131", "lila": "#9775fa", "violett": "#845ef7", "blau": "#4c8de0",
                            "grün": "#40c057", "gelb": "#fcc419", "orange": "#f08c3a", "türkis": "#3bc9db", "grau": "#adb5bd"]

    static func colorPair(_ t: TestInstruction) -> (startColor: String, endColor: String) {
        let (v0, b0) = sampleColors[t.parameter] ?? ("#eef4fa", "#378add")
        return (t.colorFrom ?? v0, t.colorTo ?? b0)
    }

    private static func has(_ text: String, _ regexPattern: String) -> Bool {
        text.range(of: regexPattern, options: .regularExpression) != nil
    }

    /// Titration directly from the dropper bottle (like `titrationFromBottle` in app.js): „Flasche“ in the text, or „tropfenweise“
    /// without a previously drawn-up syringe.
    static func fromBottle(_ t: TestInstruction, _ i: Int) -> Bool {
        let s = t.steps[i]
        guard pictogramType(s, in: t) == "titrate" else { return false }
        let text = s.mainText.lowercased()
        return has(text, "flasche") || (has(text, "tropfenweise") && !t.steps[..<i].contains { pictogramType($0, in: t) == "drawUp" })
    }

    /// Image type in the context of the test (like `pictogramTypeIn` in app.js): if the test uses a comparator, its
    /// other color-card steps show the comparator too; an explicitly set image stays.
    static func pictogramType(_ s: TestInstruction.Step, in t: TestInstruction) -> String? {
        let b = pictogramType(s)
        return b == "colorChart" && s.pictogram == nil && t.steps.contains(where: { pictogramType($0) == "comparator" }) ? "comparator" : b
    }

    /// Image type from the step text (order = priority; like bildTyp in app.js).
    static func pictogramType(_ s: TestInstruction.Step) -> String? {
        if let b = s.pictogram { return b == "none" ? nil : b }
        let t = s.mainText.lowercased()
        // Result with conversion to the app unit: calculator instead of device/color card (like app.js)
        if has(t, #"für die app umrechnen|korrigieren:|^ergebnis übernehmen:.*×\s*\d"#) { return "calculate" }
        if has(t, #"checker|nullabgleich|c\.1|c\.2|countdown|taste|gerät|anzeige in"#) { return "photometer" }
        // Preparation: wipe the dropper nozzle (e.g. Salifert K-3); „reinigen“ does not count (also appears in reading steps)
        if has(t, "abwisch|abzuwischen|papiertuch|trocken ?tupf") { return "wipe" }
        // Preparation: set out two empty vessels side by side (like app.js)
        if has(t, "nebeneinander|weiße unterlage") && has(t, "gefäß|röhrchen|küvette|gläser") && !has(t, #"zugeb|tropfen|\d\s*ml"#) { return "setUp" }
        // Only rinse vessel or syringe (no amount, nothing drawn up): own image (like app.js)
        if has(t, "spül") && !has(t, #"\d+([,.]\d+)?\s*ml(?![-\w])|aufzieh|zugeb|einfüll|\bgeben\b"#) { return "rinse" }
        // Preparation: shake reagent bottles or loosen powder (like app.js); with a drop count it is an addition
        if has(t, "flasche") && has(t, "schüttel|auflocker") && !has(t, #"\d+\s*tropfen"#) { return "shake" }
        // Shake/mix the sample for a certain time: swirling (like app.js)
        if has(t, #"^(etwa |ca\. )?\d+ (sekunden|minuten?) (lang )?(vorsichtig )?(schütteln|schwenken|mischen)"#) { return "swirl" }
        // Screw the tube onto the titrator and wait: waiting (like app.js)
        if has(t, "titrator schrauben|anschrauben") && has(t, "warten") { return "wait" }
        if ((has(t, "ablesen|abgelesen|ablesung") && has(t, #"spritze|kolben|skala|restmenge|verbrauch|titrator|\d\s*ml"#))
            || (has(t, "restmenge|kolben") && has(t, "berechnen|nachschlagen|notieren"))) && !has(t, "farbkarte|farbscheibe|komparator") { return "read" }
        // Only draw reagent into the syringe (nothing in the sample yet): own image (like app.js)
        if has(t, #"aufzieh|aufgezogen|spritze[^.;]*\bmit\b[^.;]*(reagenz|titrant|lösung)[^.;]*füllen"#) && !has(t, #"zugeb|\bgeben\b|einfüll|tropfenweise|\btitrieren\b|in die (probe|küvette|messprobe|messküvette)|ins testgefäß|in das testgefäß|ins wasser|ins glas|ins röhrchen"#) { return "drawUp" }
        if has(t, "titr|tropfenweise|umschl|restmenge|verbrauch|kolben.*ablesen|ablesen.*kolben|^aufhören") { return "titrate" }
        // Additions that only mention „zurück in den Komparator“ in passing get their addition image (like app.js)
        let additionPriority = has(t, #"\d+\s*tropfen|zugeb|\d+([,.]\d+)?\s*ml"#) && !has(t, "ablesen|verschieben|vergleich|farbkarte|farbfeld|überein|gleich")
        if additionPriority && has(t, "komparator") && has(t, #"\d+([,.]\d+)?\s*ml"#) && !has(t, #"\d+\s*tropfen"#) { return "fill" }
        if !additionPriority, has(t, "farbkarte|farbscheibe|komparator|farbfeld|farbe des feldes|farben .*(vergleich|überein)|farbe .*ablesen") { return has(t, "komparator") ? "comparator" : "colorChart" }
        // Look up the result in a table (e.g. Salifert K: counted drops → mg/l); before „tropfen“ (like app.js)
        if has(t, "tabelle") && has(t, "nachschlagen|nachsehen") { return "table" }
        // Calculate the result (convert, sum, counted drops → value); before „tropfen“ (like app.js)
        if has(t, "(be|um)rechnen|addier|summe|ergebnis übernehmen") || (has(t, "tropfen") && has(t, "ergebnis|anzahl|zahl der") && has(t, #"\s=\s|×|entspricht"#)) { return "calculate" }
        // Shake until the powder has dissolved (without an addition in the same step): swirling (like app.js)
        if has(t, "schüttel|schwenk") && has(t, "gelöst|auflös|lösen") && !has(t, "zugeb|päckchen|löffel|tablette") { return "swirl" }
        if has(t, "löffel|pulver|päckchen|tablette") { return "powder" }
        if has(t, #"\d+\s*tropfen"#) { return "drops" }
        if has(t, "schwenk|schüttel|rühr|mischen|umdreh") { return "swirl" }
        // fill up to the mark or press in: filling, not waiting (like app.js)
        if has(t, #"bis zur \d+-ml-marke"#) { return "fill" }
        if has(t, "warten|stehen lassen|entwickeln") || (s.durationSeconds ?? 0) >= timerThreshold { return "wait" }
        if has(t, #"\d+([,.]\d+)?\s*ml|einfüllen|füllen|spülen|aufziehen|probe"#) { return "fill" }
        return nil
    }

    /// Approximate German color name for #RRGGBB (like farbName in app.js).
    static func colorName(_ hex: String) -> String {
        let (r, g, b) = rgb(hex)
        let mx = max(r, g, b), mn = min(r, g, b), l = (mx + mn) / 2, d = mx - mn
        if d < 0.08 { return l > 0.85 ? "farblos" : l < 0.25 ? "schwarz" : "grau" }
        let s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn)
        if s < 0.25 && l > 0.85 { return "farblos" }
        var h = mx == r ? ((g - b) / d).truncatingRemainder(dividingBy: 6) : mx == g ? (b - r) / d + 2 : (r - g) / d + 4
        h = (h * 60 + 360).truncatingRemainder(dividingBy: 360)
        let name = h < 15 || h >= 345 ? (l > 0.7 ? "rosa" : "rot") : h < 40 ? "orange" : h < 65 ? "gelb" : h < 170 ? "grün"
            : h < 200 ? "türkis" : h < 255 ? "blau" : h < 290 ? "violett" : (l > 0.6 ? "rosa" : "pink")
        return l > 0.85 ? "hell" + name : name
    }

    /// Color name for display in the app language. `colorName` stays German because `history` uses it to compare color words of the
    /// (German) step texts.
    static func colorNameDisplay(_ hex: String) -> String {
        let n = colorName(hex)
        let light = n.hasPrefix("hell")
        let base = light ? String(n.dropFirst(4)) : n
        let names = ["farblos": tr("pictograms.colorless"), "schwarz": tr("pictograms.black"), "grau": tr("pictograms.grey"), "rosa": tr("pictograms.pink"), "rot": tr("pictograms.red"),
                     "orange": tr("pictograms.orange"), "gelb": tr("pictograms.yellow"), "grün": tr("pictograms.green"), "türkis": tr("pictograms.turquoise"), "blau": tr("pictograms.blue"),
                     "violett": tr("pictograms.violet"), "pink": tr("pictograms.magenta")]
        let name = names[base] ?? base
        return light ? tr("pictograms.lightColor", ["color": name]) : name
    }

    /// All matches of a group (ICU regex, so that lookbehind works).
    private static func captures(_ text: String, _ regexPattern: String, groupName: Int = 1) -> [String] {
        guard let re = try? NSRegularExpression(pattern: regexPattern) else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap {
            $0.range(at: groupName).location == NSNotFound ? nil : ns.substring(with: $0.range(at: groupName))
        }
    }

    /// Color of the sample before and after each step (like probenVerlauf in app.js): the sample starts uncolored, the first
    /// reagent colors it to the initial color, titration or color development lead to the final color. If a step names a
    /// color, that one applies; if it describes a color change, it goes to the named or to the final color.
    static func history(_ t: TestInstruction) -> [(before: String, after: String)] {
        let (startColor, endColor) = colorPair(t)
        let stepTypes = t.steps.map { pictogramType($0, in: t) }
        let titration = stepTypes.contains("titrate")
        func fits(_ color: String, _ w: String) -> Bool {
            colorName(color).contains(w) || (w == "lila" && has(colorName(color), "violett|pink|rosa"))
        }
        var state = uncolored
        return t.steps.enumerated().map { i, s in
            let text = s.mainText.lowercased(), pictogramType = stepTypes[i], before = state
            // An explicitly set sample color (field `sample`) takes precedence; only drawing up/attaching changes nothing (like app.js)
            if let p = s.sample, !p.isEmpty {
                state = p == "start" ? startColor : p == "end" ? endColor : p == "colorless" ? uncolored : p == "same" ? state : p
                return (before, state)
            }
            if has(text, "aufzieh|aufgezogen|anschrauben|aufstecken|spitze .*(stecken|setzen)|spritze .*füllen|spritze mit .*füllen")
                && !has(text, "zugeb|tropfenweise|titrier|in die (probe|küvette|messprobe|messküvette)|ins testgefäß|in das testgefäß") {
                return (before, state)
            }
            let colorWord = "(farblos|ungefärbt|klar|rosa|pink|rot|lila|violett|blau|grün|gelb|orange|türkis|grau)"
            let mentionsSample = has(text, "probe|lösung|farbe|färbt|wird|ist |umschl|nach |bleibt")
            let words = mentionsSample ? captures(text, "(?<![a-zäöüß])\(colorWord)(?![a-zäöüß])") : []
            let targetWord = captures(text, "(?:nach|zu)\\s+(?:klar\\s+)?(farblos|rosa|pink|rot|lila|violett|blau|grün|gelb|orange|türkis|grau)(?![a-zäöüß])").first
            let reagent = pictogramType == "drops" || pictogramType == "powder" || pictogramType == "titrate"
                || (pictogramType == "fill" && has(text, #"reagenz|titrant|\b(ca|mg|kh|no3|po4|k|alk)[- ]?\d|zugeben|hinzufügen"#) && !has(text, "aquarienwasser|beckenwasser|spül"))
            func colorFor(_ w: String) -> String {
                has(w, "farblos|ungefärbt") ? uncolored : fits(endColor, w) && !fits(startColor, w) ? endColor : fits(startColor, w) ? startColor : wordColor[w] ?? state
            }
            let addition = pictogramType != "titrate" || has(text, "tropfenweise|zugeb|zugabe|umschl|titrieren,|bis ")
            let colored = words.filter { $0 != "klar" }
            if has(text, #"umschl|färbt sich|verfärb|ändert sich|farbe ändert|wechselt|farbwechsel|bis die (farbe|lösung|probe)|von \w+ (über [\w/]+ )?(nach|zu) "#) {
                let target = targetWord ?? colored.last
                state = target.map(colorFor) ?? endColor
            } else if let w = colored.last {
                state = colorFor(w)
            } else if pictogramType == "titrate" && addition {
                state = endColor
            } else if reagent && state == uncolored {
                state = startColor
            } else if !titration && pictogramType == "wait" && state != uncolored {
                state = endColor   // Color test: color develops
            } else if !titration && !stepTypes.contains("wait") && (pictogramType == "colorChart" || pictogramType == "comparator")
                        && i == Swift.max(stepTypes.lastIndex(of: "colorChart") ?? -1, stepTypes.lastIndex(of: "comparator") ?? -1) && state != uncolored {
                state = endColor   // Color test without a waiting step (e.g. Salifert pH): at the last reading the final color applies
            }
            // same color name before and after: no visible change
            return (before, colorName(before) == colorName(state) ? before : state)
        }
    }

    static func rgb(_ hex: String) -> (Double, Double, Double) {
        let n = Int(hex.dropFirst(), radix: 16) ?? 0xEEF4FA
        return (Double(n >> 16 & 255) / 255, Double(n >> 8 & 255) / 255, Double(n & 255) / 255)
    }

    /// Color between `a` and `b` (fraction 0…1, linear in sRGB like color-mix).
    static func mix(_ a: String, _ b: String, _ f: Double) -> Color {
        let (r1, g1, b1) = rgb(a), (r2, g2, b2) = rgb(b), x = min(1, max(0, f))
        return Color(red: r1 + (r2 - r1) * x, green: g1 + (g2 - g1) * x, blue: b1 + (b2 - b1) * x)
    }
}

/// Value of the CSS animation `pg-color` (3 s, alternating, 0–15 % initial, 85–100 % final color) at time `t`.
private func colorPhase(_ t: Double, duration: Double) -> Double {
    let cycle = (t / duration).truncatingRemainder(dividingBy: 2)
    let p = cycle < 1 ? cycle : 2 - cycle
    let x = min(1, max(0, (p - 0.15) / 0.7))
    return x * x * (3 - 2 * x)   // ease-in-out
}

/// Falling drop (CSS `pg-drop`): offset and opacity.
private func dropPhase(_ t: Double, duration: Double, distance: Double) -> (dy: Double, alpha: Double) {
    let p = (t / duration).truncatingRemainder(dividingBy: 1)
    let dy = p < 0.8 ? distance * 0.875 * (p / 0.8) * (p / 0.8) : distance * (0.875 + 0.125 * (p - 0.8) / 0.2)
    let alpha = p < 0.15 ? p / 0.15 : p < 0.8 ? 1 : 1 - (p - 0.8) / 0.2
    return (dy, alpha)
}

/// Pictogram of a test step (72 × 72 units, like the SVGs of the web app). The current step is animated:
/// sample changes color, drop falls, tube swirls, pointer moves.
struct Pictogram: View {
    let pictogramType: String
    let startColor: String
    let endColor: String
    let before: String
    let after: String
    var drops: String? = nil
    var current = false
    var finished = false
    /// Titration from the dropper bottle instead of the syringe (`TestPictogram.fromBottle`)
    var bottle = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static var names: [String: String] {
        ["fill": tr("common.pictureFill"), "drops": tr("common.pictureDrops"), "powder": tr("common.picturePowder"), "swirl": tr("common.pictureSwirl"),
         "wait": tr("common.pictureWait"), "titrate": tr("common.pictureTitrate"), "read": tr("common.pictureRead"),
         "colorChart": tr("common.pictureColorChart"), "comparator": tr("common.pictureComparator"), "table": tr("common.pictureTable"), "calculate": tr("common.pictureCalculate"), "drawUp": tr("common.pictureDrawUp"), "rinse": tr("common.pictureRinse"), "shake": tr("common.pictureShake"), "setUp": tr("common.pictureSetOut"), "photometer": tr("common.picturePhotometer"), "wipe": tr("common.pictureWipe")]
    }

    /// Titration is animated as long as the step is open; otherwise only the current step.
    private var animated: Bool { !reduceMotion && !finished && (current || pictogramType == "titrate") }

    var body: some View {
        TimelineView(.animation(paused: !animated)) { ctx in
            Canvas { c, pointSize in
                let f = min(pointSize.width, pointSize.height) / 72
                c.scaleBy(x: f, y: f)
                render(&c, t: ctx.date.timeIntervalSinceReferenceDate)
            }
        }
        .scaledFrame(56, 56)
        .opacity(finished ? 0.45 : 1)
        .accessibilityLabel(Self.names[pictogramType] ?? pictogramType)
    }

    // MARK: Drawing

    private var ink: Color { .primary }
    private var muted: Color { .secondary }

    private func line(_ c: inout GraphicsContext, _ p: Path, breadth: Double = 2, color: Color? = nil, dashPattern: [CGFloat] = []) {
        c.stroke(p, with: .color(color ?? ink), style: StrokeStyle(lineWidth: breadth, lineCap: .round, lineJoin: .round, dash: dashPattern))
    }

    /// Sample color: if it changes in this step, the animation runs; done = final color.
    private func sampleColor(_ t: Double) -> Color {
        if before == after { return TestPictogram.mix(before, before, 0).opacity(0.85) }
        if finished { return TestPictogram.mix(after, after, 0) }
        if animated { return TestPictogram.mix(before, after, colorPhase(t, duration: 3)) }
        return TestPictogram.mix(before, before, 0)
    }

    private func sample(_ c: inout GraphicsContext, _ r: CGRect, _ t: Double) {
        c.fill(Path(roundedRect: r, cornerRadius: 2), with: .color(sampleColor(t)))
    }

    /// Tube without a lid with a rounded bottom.
    private func tube(x: Double, topY: Double, bottomY: Double, breadth: Double) -> Path {
        Path { p in
            p.move(to: CGPoint(x: x, y: topY))
            p.addLine(to: CGPoint(x: x, y: bottomY - 4))
            p.addQuadCurve(to: CGPoint(x: x + 4, y: bottomY), control: CGPoint(x: x, y: bottomY))
            p.addLine(to: CGPoint(x: x + breadth - 4, y: bottomY))
            p.addQuadCurve(to: CGPoint(x: x + breadth, y: bottomY - 4), control: CGPoint(x: x + breadth, y: bottomY))
            p.addLine(to: CGPoint(x: x + breadth, y: topY))
        }
    }

    private func polyline(_ points: [(Double, Double)], closed: Bool = false) -> Path {
        Path { p in
            guard let a = points.first else { return }
            p.move(to: CGPoint(x: a.0, y: a.1))
            for q in points.dropFirst() { p.addLine(to: CGPoint(x: q.0, y: q.1)) }
            if closed { p.closeSubpath() }
        }
    }

    private func render(_ c: inout GraphicsContext, t: Double) {
        switch pictogramType {
        case "fill":
            sample(&c, CGRect(x: 27, y: 40, width: 18, height: 22), t)
            line(&c, tube(x: 27, topY: 22, bottomY: 64, breadth: 18))
            line(&c, polyline([(40, 6), (40, 22)])); line(&c, polyline([(34, 6), (46, 6)])); line(&c, polyline([(37, 22), (43, 22)]))
            line(&c, polyline([(40, 22), (40, 30)]), dashPattern: [2, 3])
        case "drops":
            line(&c, tube(x: 27, topY: 34, bottomY: 64, breadth: 18)); sample(&c, CGRect(x: 27, y: 46, width: 18, height: 16), t)
            line(&c, polyline([(33, 4), (39, 4), (39, 10), (41, 14), (41, 22), (31, 22), (31, 14), (33, 10)], closed: true))
            let (dy, a) = animated ? dropPhase(t, duration: 1.4, distance: 16) : (0, 1)
            c.fill(Path(ellipseIn: CGRect(x: 33.5, y: 23.5 + dy, width: 5, height: 5)), with: .color(muted.opacity(a)))
            if let n = drops { c.draw(Text("×\(n)").font(.system(size: 11)).foregroundStyle(muted), at: CGPoint(x: 56, y: 18)) }
        case "powder":
            line(&c, tube(x: 27, topY: 34, bottomY: 64, breadth: 18)); sample(&c, CGRect(x: 27, y: 46, width: 18, height: 16), t)
            line(&c, polyline([(8, 16), (28, 28)]))
            line(&c, Path(ellipseIn: CGRect(x: 27, y: 26.5, width: 12, height: 7)))
            c.fill(Path(ellipseIn: CGRect(x: 31.4, y: 27.4, width: 3.2, height: 3.2)), with: .color(muted))
            c.fill(Path(ellipseIn: CGRect(x: 34.8, y: 28.8, width: 2.4, height: 2.4)), with: .color(muted))
        case "swirl":
            var g = c
            if animated {
                let w = sin(t / 1.2 * 2 * .pi) * 14 * .pi / 180
                g.translateBy(x: 36, y: 60); g.rotate(by: .radians(w)); g.translateBy(x: -36, y: -60)
            }
            sample(&g, CGRect(x: 28, y: 34, width: 16, height: 25), t)
            line(&g, tube(x: 28, topY: 16, bottomY: 60, breadth: 16))
            line(&c, Path { p in p.move(to: CGPoint(x: 12, y: 30)); p.addQuadCurve(to: CGPoint(x: 12, y: 46), control: CGPoint(x: 6, y: 38)) }, breadth: 1.6)
            line(&c, Path { p in p.move(to: CGPoint(x: 60, y: 30)); p.addQuadCurve(to: CGPoint(x: 60, y: 46), control: CGPoint(x: 66, y: 38)) }, breadth: 1.6)
        case "wait":
            line(&c, Path(ellipseIn: CGRect(x: 12, y: 14, width: 48, height: 48)))
            line(&c, polyline([(30, 8), (42, 8)])); line(&c, polyline([(36, 8), (36, 14)]))
            let w = animated ? (t / 4).truncatingRemainder(dividingBy: 1) * 2 * .pi : 0
            line(&c, polyline([(36, 38), (36 + 16 * sin(w), 38 - 16 * cos(w))]))
            c.fill(Path(ellipseIn: CGRect(x: 34, y: 36, width: 4, height: 4)), with: .color(muted))
            if before != after { sample(&c, CGRect(x: 31, y: 44, width: 10, height: 10), t) }
        case "titrate" where bottle:
            // Dropper bottle upside down above the tube (like app.js)
            line(&c, tube(x: 27, topY: 42, bottomY: 64, breadth: 18)); sample(&c, CGRect(x: 27, y: 50, width: 18, height: 12), t)
            var g = c
            g.translateBy(x: 36, y: 19); g.rotate(by: .degrees(180)); g.translateBy(x: -36, y: -19)
            line(&g, Path(roundedRect: CGRect(x: 26, y: 13, width: 20, height: 22), cornerRadius: 4))
            line(&g, Path(roundedRect: CGRect(x: 31, y: 7, width: 10, height: 6), cornerRadius: 1))
            line(&g, polyline([(33.5, 7), (35, 1), (37, 1), (38.5, 7)]))
            let (dy, a) = animated ? dropPhase(t, duration: 1.4, distance: 16) : (0, 1)
            c.fill(Path(ellipseIn: CGRect(x: 34, y: 36 + dy, width: 4, height: 4)), with: .color(muted.opacity(a)))
        case "titrate":
            line(&c, tube(x: 27, topY: 34, bottomY: 64, breadth: 18)); sample(&c, CGRect(x: 27, y: 44, width: 18, height: 18), t)
            line(&c, polyline([(36, 2), (36, 8)])); line(&c, polyline([(30, 8), (42, 8), (42, 22), (36, 28), (30, 22)], closed: true))
            let (dy, a) = animated ? dropPhase(t, duration: 1.4, distance: 16) : (0, 1)
            c.fill(Path(ellipseIn: CGRect(x: 34, y: 30 + dy, width: 4, height: 4)), with: .color(muted.opacity(a)))
        case "read":
            line(&c, polyline([(36, 2), (36, 10)])); line(&c, polyline([(28, 10), (44, 10), (44, 54), (36, 64), (28, 54)], closed: true))
            for (i, y) in stride(from: 18.0, through: 48, by: 6).enumerated() {
                line(&c, polyline([(28, y), (i % 2 == 0 ? 33 : 36, y)]), breadth: 1.3, color: muted)
            }
            c.fill(Path(CGRect(x: 28.5, y: 33, width: 15, height: 6)), with: .color(ink))
            let pulse = animated ? 0.35 + 0.65 * (0.5 + 0.5 * sin(t / 1.6 * 2 * .pi)) : 1
            line(&c, polyline([(46, 36), (56, 36)]), color: .orange.opacity(pulse))
            c.fill(polyline([(56, 31), (63, 36), (56, 41)], closed: true), with: .color(.orange.opacity(pulse)))
        case "colorChart":
            line(&c, Path(roundedRect: CGRect(x: 8, y: 14, width: 56, height: 20), cornerRadius: 3))
            for i in 0..<5 {
                c.fill(Path(CGRect(x: 11 + Double(i) * 10, y: 17, width: 10, height: 14)), with: .color(TestPictogram.mix(startColor, endColor, Double(i) * 0.25)))
            }
            line(&c, tube(x: 32, topY: 40, bottomY: 62, breadth: 8))
            c.fill(Path(roundedRect: CGRect(x: 32, y: 48, width: 8, height: 12), cornerRadius: 2), with: .color(TestPictogram.mix(startColor, endColor, 0.5)))
            line(&c, polyline([(36, 36), (36, 32)]), dashPattern: [2, 2])
        case "comparator":
            // Comparator in top view above the color card, two viewing openings, arrows for sliding (like app.js)
            line(&c, Path(roundedRect: CGRect(x: 4, y: 22, width: 64, height: 28), cornerRadius: 3))
            for i in 0..<5 {
                c.fill(Path(CGRect(x: 6 + Double(i) * 12, y: 24, width: 12, height: 24)), with: .color(TestPictogram.mix(startColor, endColor, Double(i) * 0.25)))
            }
            line(&c, Path(roundedRect: CGRect(x: 24, y: 14, width: 24, height: 44), cornerRadius: 4), breadth: 2.4)
            c.fill(Path(ellipseIn: CGRect(x: 29.5, y: 18.5, width: 13, height: 13)), with: .color(TestPictogram.mix(startColor, endColor, 0.5)))
            line(&c, Path(ellipseIn: CGRect(x: 29.5, y: 18.5, width: 13, height: 13)))
            line(&c, Path(ellipseIn: CGRect(x: 29.5, y: 40.5, width: 13, height: 13)))
            line(&c, polyline([(14, 64), (6, 64), (9, 61)]), breadth: 1.6); line(&c, polyline([(58, 64), (66, 64), (63, 61)]), breadth: 1.6)
        case "shake":
            // Reagent bottle being shaken, plus motion arcs (like app.js)
            var g = c
            if animated {
                let w = sin(t / 1.2 * 2 * .pi) * 14 * .pi / 180
                g.translateBy(x: 36, y: 60); g.rotate(by: .radians(w)); g.translateBy(x: -36, y: -60)
            }
            // Dropper bottle like in the test kits: bulbous bottle, screw cap with ridges, pointed dropper nozzle (like app.js)
            g.fill(Path(roundedRect: CGRect(x: 24.5, y: 45, width: 23, height: 17), cornerRadius: 3), with: .color(muted.opacity(0.35)))
            line(&g, Path(roundedRect: CGRect(x: 23, y: 31, width: 26, height: 33), cornerRadius: 5))
            line(&g, Path(roundedRect: CGRect(x: 30, y: 21, width: 12, height: 10), cornerRadius: 1.5))
            line(&g, polyline([(34, 22), (34, 30)]), breadth: 1.3, color: muted); line(&g, polyline([(38, 22), (38, 30)]), breadth: 1.3, color: muted)
            line(&g, polyline([(32.5, 21), (35, 9), (37, 9), (39.5, 21)]))
            line(&c, Path { p in p.move(to: CGPoint(x: 13, y: 30)); p.addQuadCurve(to: CGPoint(x: 13, y: 50), control: CGPoint(x: 7, y: 40)) }, breadth: 1.6)
            line(&c, Path { p in p.move(to: CGPoint(x: 59, y: 30)); p.addQuadCurve(to: CGPoint(x: 59, y: 50), control: CGPoint(x: 65, y: 40)) }, breadth: 1.6)
            line(&c, polyline([(8, 23), (12, 27)]), breadth: 1.3, color: muted); line(&c, polyline([(64, 23), (60, 27)]), breadth: 1.3, color: muted)
        case "rinse":
            // Glass tilted at an angle (tilts in the current step), water runs out, circular arrow for „mehrmals“ (like app.js)
            var g = c
            let tilt = (animated ? sin(t / 1.2 * 2 * .pi) * 14 : 0) * .pi / 180
            g.translateBy(x: 36, y: 60); g.rotate(by: .radians(tilt)); g.translateBy(x: -36, y: -60)
            g.translateBy(x: 36, y: 40); g.rotate(by: .degrees(-35)); g.translateBy(x: -36, y: -40)
            g.fill(Path(roundedRect: CGRect(x: 29, y: 38, width: 14, height: 13), cornerRadius: 2), with: .color(Color(red: 0.71, green: 0.83, blue: 0.96).opacity(0.7)))
            line(&g, tube(x: 28, topY: 18, bottomY: 56, breadth: 16))
            let water = Color(red: 0.30, green: 0.55, blue: 0.88)
            line(&c, Path { p in p.move(to: CGPoint(x: 18, y: 22)); p.addQuadCurve(to: CGPoint(x: 18, y: 36), control: CGPoint(x: 15, y: 29)) }, breadth: 1.8, color: water)
            line(&c, Path { p in p.move(to: CGPoint(x: 13, y: 30)); p.addQuadCurve(to: CGPoint(x: 13, y: 37), control: CGPoint(x: 12, y: 33.5)) }, breadth: 1.8, color: water)
            line(&c, Path { p in p.addArc(center: CGPoint(x: 56, y: 46), radius: 9, startAngle: .degrees(60), endAngle: .degrees(-100), clockwise: true) }, breadth: 1.6)
            line(&c, polyline([(53, 34), (55, 38), (59, 36)]), breadth: 1.6)
        case "drawUp":
            // Syringe sits in the reagent bottle from above, reagent in the barrel, arrow pointing up (like app.js)
            c.fill(Path(roundedRect: CGRect(x: 25.5, y: 52, width: 21, height: 10), cornerRadius: 2), with: .color(muted.opacity(0.35)))
            line(&c, Path(roundedRect: CGRect(x: 24, y: 44, width: 24, height: 20), cornerRadius: 4))
            line(&c, polyline([(32, 44), (32, 40), (40, 40), (40, 44)]))
            c.fill(Path(CGRect(x: 32, y: 24, width: 8, height: 11)), with: .color(muted.opacity(0.35)))
            line(&c, Path(roundedRect: CGRect(x: 31, y: 10, width: 10, height: 26), cornerRadius: 1.5))
            line(&c, polyline([(36, 36), (36, 44)])); line(&c, polyline([(36, 2), (36, 10)])); line(&c, polyline([(31, 2), (41, 2)]))
            let pulse = animated ? 0.35 + 0.65 * (0.5 + 0.5 * sin(t / 1.6 * 2 * .pi)) : 1
            line(&c, polyline([(54, 30), (54, 14)]), color: .orange.opacity(pulse))
            c.fill(polyline([(49, 19), (54, 13), (59, 19)], closed: true), with: .color(.orange.opacity(pulse)))
        case "setUp":
            // two empty vessels on a white surface, above them left/right as a letter of the language (like app.js)
            line(&c, tube(x: 19, topY: 24, bottomY: 58, breadth: 14)); line(&c, tube(x: 39, topY: 24, bottomY: 58, breadth: 14))
            line(&c, Path(roundedRect: CGRect(x: 8, y: 58, width: 56, height: 7), cornerRadius: 2))
            let (l, r) = Language.current == .it ? ("S", "D") : ("L", "R")
            c.draw(Text(l).font(.system(size: 16, weight: .bold)).foregroundStyle(ink), at: CGPoint(x: 26, y: 13))
            c.draw(Text(r).font(.system(size: 16, weight: .bold)).foregroundStyle(ink), at: CGPoint(x: 46, y: 13))
        case "calculate":
            // Pocket calculator (like app.js)
            line(&c, Path(roundedRect: CGRect(x: 18, y: 7, width: 36, height: 58), cornerRadius: 5))
            line(&c, Path(roundedRect: CGRect(x: 24, y: 13, width: 24, height: 12), cornerRadius: 2))
            line(&c, polyline([(39, 17.5), (45, 17.5)]), color: .orange); line(&c, polyline([(39, 21), (45, 21)]), color: .orange)
            for r in 0..<3 { for k in 0..<3 {
                c.fill(Path(roundedRect: CGRect(x: 25 + Double(k) * 8.5, y: 32 + Double(r) * 9.5, width: 5.5, height: 5.5), cornerRadius: 1.2), with: .color(muted))
            } }
        case "table":
            // Table with highlighted row and arrow (like app.js)
            c.fill(Path(CGRect(x: 10, y: 38, width: 36, height: 10)), with: .color(.orange.opacity(0.28)))
            line(&c, Path(roundedRect: CGRect(x: 10, y: 8, width: 36, height: 56), cornerRadius: 3))
            line(&c, polyline([(10, 18), (46, 18)]))
            line(&c, polyline([(24, 18), (24, 64)]), breadth: 1.3, color: muted)
            for y in [28.0, 38, 48] { line(&c, polyline([(10, y), (46, y)]), breadth: 1.3, color: muted) }
            let pulse = animated ? 0.35 + 0.65 * (0.5 + 0.5 * sin(t / 1.6 * 2 * .pi)) : 1
            line(&c, polyline([(55, 43), (64, 43)]), color: .orange.opacity(pulse))
            c.fill(polyline([(57, 37), (50, 43), (57, 49)], closed: true), with: .color(.orange.opacity(pulse)))
        case "photometer":
            line(&c, Path(roundedRect: CGRect(x: 14, y: 10, width: 44, height: 54), cornerRadius: 8))
            line(&c, Path(roundedRect: CGRect(x: 22, y: 18, width: 28, height: 14), cornerRadius: 2))
            c.draw(Text(fmt(0.05, 2)).font(.system(size: 9)).foregroundStyle(muted), at: CGPoint(x: 36, y: 25))
            line(&c, Path(ellipseIn: CGRect(x: 29, y: 41, width: 14, height: 14)))
            c.fill(Path(ellipseIn: CGRect(x: 33, y: 45, width: 6, height: 6)), with: .color(TestPictogram.mix(endColor, endColor, 0)))
        case "wipe":
            // same dropper bottle as „Reagenz aufschütteln“ (offset to the left), at the nozzle tip a paper towel
            // (wipes back and forth), plus a wiping arc (like app.js)
            c.fill(Path(roundedRect: CGRect(x: 18.5, y: 45, width: 23, height: 17), cornerRadius: 3), with: .color(muted.opacity(0.35)))
            line(&c, Path(roundedRect: CGRect(x: 17, y: 31, width: 26, height: 33), cornerRadius: 5))
            line(&c, Path(roundedRect: CGRect(x: 24, y: 21, width: 12, height: 10), cornerRadius: 1.5))
            line(&c, polyline([(28, 22), (28, 30)]), breadth: 1.3, color: muted); line(&c, polyline([(32, 22), (32, 30)]), breadth: 1.3, color: muted)
            line(&c, polyline([(26.5, 21), (29, 9), (31, 9), (33.5, 21)]))
            var g = c
            if animated {
                let w = sin(t / 1.2 * 2 * .pi)
                g.translateBy(x: 3 * w, y: -w)
            }
            let cloth = polyline([(32, 8), (50, 4), (54, 16), (36, 21)], closed: true)
            g.fill(cloth, with: .color(Color(nsColor: .windowBackgroundColor)))
            g.stroke(cloth, with: .color(ink), style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
            g.stroke(polyline([(34, 12), (48, 9)]), with: .color(muted), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
            g.stroke(polyline([(35, 16), (49, 13)]), with: .color(muted), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
            line(&c, Path { p in
                p.move(to: CGPoint(x: 46, y: 28)); p.addQuadCurve(to: CGPoint(x: 56, y: 22), control: CGPoint(x: 53, y: 27))
            }, breadth: 1.3, color: muted)
        default:
            break
        }
    }
}

// MARK: - Test card: key figures, running bar, card strip (like testBar/testStrip in app.js)

extension TestPictogram {
    private static func firstMatchGroups(_ text: String, _ regexPattern: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: regexPattern, options: [.caseInsensitive]),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: text).map { String(text[$0]) } ?? "" }
    }

    /// Short duration: „3 min“, „90 s“.
    static func shortDuration(_ d: Int) -> String { d >= 60 && d % 60 == 0 ? "\(d / 60) min" : d >= 60 ? "\(d / 60):\(String(format: "%02d", d % 60)) min" : "\(d) s" }

    /// Key figure of a step (like on the package insert: „2 ml“, „5 ×“, „10 s“, „ablesen“): field `short`,
    /// otherwise derived from the German step text (like `keyDetail` in app.js).
    static func keyDetail(_ t: TestInstruction, _ i: Int) -> String {
        let s = t.steps[i]
        if let k = s.short, !k.isEmpty { return k }
        let x = s.mainText, d = s.durationSeconds ?? 0
        switch pictogramType(s, in: t) {
        case "photometer": return d > 0 ? shortDuration(d) : tr("pictograms.meter")
        case "wipe": return tr("pictograms.wipe")
        case "rinse":
            let numbers = ["zwei": "2", "drei": "3", "vier": "4", "fünf": "5", "sechs": "6", "sieben": "7", "acht": "8", "neun": "9", "zehn": "10"]
            if let z = firstMatchGroups(x, #"(\d+|zwei|drei|vier|fünf|sechs|sieben|acht|neun|zehn)\s*-?\s*mal"#) { return "\(numbers[z[1].lowercased()] ?? z[1]) ×" }
            return tr("pictograms.rinse")
        case "drawUp":
            guard let z = firstMatchGroups(x, #"(\d+(?:[,.]\d+)?)\s*ml(?![-\w])"#) else { return tr("pictograms.drawUp") }
            let decimals = z[1].split(whereSeparator: { $0 == "," || $0 == "." }).dropFirst().first?.count ?? 0
            return "\(fmt(Double(z[1].replacingOccurrences(of: ",", with: ".")), decimals)) ml"
        case "shake": return tr("pictograms.shake")
        case "setUp": return tr("pictograms.setOut")
        case "read": return has(x.lowercased(), "notieren") ? tr("pictograms.noteDown") : tr("pictograms.read")
        case "titrate":
            // What happens in this titration step (like kernangabe in app.js)
            if let z = firstMatchGroups(x, #"nach jedem Tropfen[^.;]*?(?:(\d+)\s*[–-]\s*)?(\d+)\s*Sekunden"#) { return "⟳ \(z[2]) s" }
            if let z = firstMatchGroups(x, #"(?:die ersten|zügig die ersten)\s+(\d+(?:[,.]\d+)?)\s*ml"#) {
                let decimals = z[1].split(whereSeparator: { $0 == "," || $0 == "." }).dropFirst().first?.count ?? 0
                return "\(fmt(Double(z[1].replacingOccurrences(of: ",", with: ".")), decimals)) ml"
            }
            let k = x.lowercased()
            if has(k, "titrator schrauben|anschrauben") { return firstMatchGroups(x, #"(\d+)\s*Sekunden\s+warten"#).map { "\($0[1]) s" } ?? tr("pictograms.screwOn") }
            if has(k, "in den titrator stecken") { return tr("pictograms.insert") }
            if has(k, "notieren") { return tr("pictograms.noteDown") }
            if has(k, "^aufhören") { return tr("pictograms.endColor") }
            if has(k, "kleinen portionen") { return tr("pictograms.inPortions") }
            if let z = firstMatchGroups(x, #"(\d+)\s*Sekunden"#), has(k, "schwenk") { return "\(z[1]) s" }
            if let z = firstMatchGroups(x, #"(\d+)er-tropfen"#) { return "\(z[1]) ×" }
            if has(k, "einzeln tropfen") { return tr("pictograms.oneByOne") }
            if has(k, "tropfen zähl") { return tr("pictograms.count") }
            return has(k, "tropfenweise") ? tr("pictograms.dropwise") : has(k, "endfarbe") ? tr("pictograms.endColor") : tr("pictograms.titrate")
        case "drops": return firstMatchGroups(x, #"(\d+)\s*Tropfen"#).map { "\($0[1]) ×" } ?? tr("common.drops")
        case "powder": return firstMatchGroups(x, #"(\d+|½)\s*(?:gestrichene[nr]?\s+)?(?:Mess)?löffel"#).map { "\($0[1]) \(tr("pictograms.scoop"))" } ?? tr("pictograms.powder")
        case "swirl":
            if let z = firstMatchGroups(x, #"(\d+)\s*Sekunden"#) { return "\(z[1]) s" }
            if let z = firstMatchGroups(x, #"(\d+)\s*Minuten?"#) { return "\(z[1]) min" }
            if let z = firstMatchGroups(x, #"(\d+)\s*-?\s*mal"#) { return "\(z[1]) ×" }
            return d > 0 ? shortDuration(d) : tr("pictograms.swirl")
        case "wait":
            if d > 0 { return shortDuration(d) }
            if let z = firstMatchGroups(x, #"(\d+)\s*Minuten?"#) { return "\(z[1]) min" }
            return firstMatchGroups(x, #"(\d+)\s*Sekunden"#).map { "\($0[1]) s" } ?? tr("pictograms.wait")
        case "colorChart": return tr("pictograms.colorChart")
        case "comparator": return tr("pictograms.comparator")
        case "table": return tr("pictograms.table")
        case "calculate": return tr("pictograms.calculate")
        case "fill":
            // total amount before partial amounts, otherwise first amount, otherwise mark (like app.js)
            guard let z = firstMatchGroups(x, #"(?:zusammen|also)\s+(\d+(?:[,.]\d+)?)\s*ml"#) ?? firstMatchGroups(x, #"(\d+(?:[,.]\d+)?)\s*ml"#)
                    ?? firstMatchGroups(x, #"(\d+)-ml-Marke"#) else { return "" }
            let decimals = z[1].split(whereSeparator: { $0 == "," || $0 == "." }).dropFirst().first?.count ?? 0
            return "\(fmt(Double(z[1].replacingOccurrences(of: ",", with: ".")), decimals)) ml"
        default: return d > 0 ? shortDuration(d) : ""
        }
    }

    /// Reagent mentions in the displayed step text (all languages), like `REAGENT_MENTION` in app.js.
    /// Also the further letters of an enumeration („Reagenzien A, C und D“); lookbehind bounded because ICU requires it.
    static let reagentMention = #"\b(?:(?:Reagenz(?:ien)?|[Rr]eagent[ei]|[Rr]eagents?|[Tt]itrant)\s+[A-D](?:-(?:KH|Ca|Mg|NO3|PO4|K))?\b|(?:NO[23]|PO4|NH[34]|SiO4|Si|KH|Ca|Mg|K|Sr|B|I2|O2|Cu|Fe)-(?:\d|Ind)\b|HI\s?\d{3,4}[A-Z]+(?:-\d+)?|(?:KH|NH3|NH4|pH|Cu|Fe|PO4|NO2|NO3|Sr|I2|O2)-(?:Reagenz|Pulver)\b|[Rr]eagente\s+(?:KH|NH3|NH4|pH|Cu|Fe|PO4|NO2|NO3|Sr|I2|O2)\b|(?:KH|NH3|NH4|pH|Cu|Fe|PO4|NO2|NO3|Sr|I2|O2)\s+reagent\b|[A-D]-(?:KH|Ca|Mg|NO3|PO4|K)\b|(?<=(?:Reagenz(?:ien)?|[Rr]eagent[ei]|[Rr]eagents?)\s{1,2}[A-D](?:\s{0,2},\s{0,2}[A-D]){0,4}(?:\s{0,2},\s{0,2}|\s{1,2}(?:und|oder|e|o|and|or)\s{1,2}))[A-D]\b)"#

    /// Step text with highlighted reagents (like the label of the test card); the own field `reagent` is searched too.
    /// Preparatory part at the start of a step („Vorbereitung: … .“, it „Preparazione:“, en „Preparation:“) up to the first
    /// end of sentence: (label, preparation, remaining text) – like `PREPARATION` in app.js.
    /// Variants at the end of a step („Variante bei …: …“, it „Variante con …:“, en „Variant for …:“): main text and
    /// (condition, text) per variant – like `splitVariants` in app.js. Image, key figure, reagent and color only from the main text.
    nonisolated static func variants(_ text: String) -> (mainText: String, variants: [(condition: String, text: String)]) {
        guard let re = try? NSRegularExpression(pattern: #"(^|[.!?)]\s+)(Variante|Variant),?\s+([^:]{2,80}):\s*"#) else { return (text, []) }
        let ns = text as NSString
        let ms = re.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard let firstHit = ms.first else { return (text, []) }
        let mainText = ns.substring(to: firstHit.range.location + firstHit.range(at: 1).length).trimmingCharacters(in: .whitespaces)
        let v = ms.enumerated().map { k, m in
            let start = m.range.location + m.range.length
            let endPos = k + 1 < ms.count ? ms[k + 1].range.location + ms[k + 1].range(at: 1).length : ns.length
            return (condition: ns.substring(with: m.range(at: 3)).trimmingCharacters(in: .whitespaces),
                    text: ns.substring(with: NSRange(location: start, length: endPos - start)).trimmingCharacters(in: .whitespaces))
        }
        return (mainText, v)
    }

    static func preparation(_ text: String) -> (String, String, String)? {
        guard let re = try? NSRegularExpression(pattern: #"^(Vorbereitung|Preparazione|Preparation):\s*(.+?\.)(?:\s+|$)"#),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let a = Range(m.range(at: 1), in: text), let b = Range(m.range(at: 2), in: text), let integer = Range(m.range, in: text) else { return nil }
        return (String(text[a]), String(text[b]), String(text[integer.upperBound...]))
    }

    static func stepText(_ text: String, _ s: TestInstruction.Step, highlight: Bool = true) -> AttributedString {
        var a = AttributedString(text)
        guard highlight else { return a }
        var regexPattern = reagentMention
        if let r = s.reagent, !r.isEmpty, r != "-" { regexPattern += "|" + NSRegularExpression.escapedPattern(for: r) }
        guard let re = try? NSRegularExpression(pattern: regexPattern) else { return a }
        for m in re.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let r = Range(m.range, in: text), let lower = AttributedString.Index(r.lowerBound, within: a),
                  let upper = AttributedString.Index(r.upperBound, within: a) else { continue }
            // narrow no-break space as padding so that the highlighting does not stick to the letter
            var part = AttributedString("\u{202F}" + text[r] + "\u{202F}")
            part.backgroundColor = Color.accentColor.opacity(0.14)
            part.foregroundColor = Color.accentColor
            part.inlinePresentationIntent = .stronglyEmphasized
            a.replaceSubrange(lower..<upper, with: part)
        }
        return a
    }

    /// Reagent of a step for the label of the test card (like `reagentFrom` in app.js): field `reagent` („-“ = none),
    /// otherwise detected from the German text (without parentheses), only for additions. „Reagenz A“ → „A“, „KH-Reagenz“ → „KH“,
    /// Aquaforest „B-KH“ → „B“; titration without its own mention: reagent of the most recently drawn-up syringe.
    static func reagent(_ t: TestInstruction, _ i: Int) -> String {
        let s = t.steps[i]
        if let r = s.reagent, !r.isEmpty { return r == "-" ? "" : r }
        let mode = pictogramType(s, in: t)
        // Addition: matching image type or addition word in the text; no addition: „Flaschen vor Gebrauch schütteln“
        let addition = ["drops", "powder", "titrate", "fill", "wipe", "drawUp"].contains(mode ?? "")
            || s.mainText.range(of: #"zugeben|hinzufügen|\bgeben\b|Tropfen|Löffel|Päckchen"#, options: [.regularExpression, .caseInsensitive]) != nil
        // Table: drops are counted, not added
        guard addition, mode != "table", mode != "calculate", s.mainText.range(of: "vor Gebrauch", options: .caseInsensitive) == nil else { return "" }
        func found(_ text: String) -> [String] {
            let withoutParentheses = text.replacingOccurrences(of: #"\(.*?\)"#, with: "", options: .regularExpression)
            guard let re = try? NSRegularExpression(pattern: #"\b(?:Reagenz(?:ien)?\s+([A-D])\b|((?:NO[23]|PO4|NH[34]|SiO4|Si|KH|Ca|Mg|K|Sr|B|I2|O2|Cu|Fe)-(?:\d|Ind))\b|(HI\s?\d{3,4}[A-Z]*(?:-\d+)?)\b|(Titrant)\b|(KH|NH3|NH4|pH|Cu|Fe|PO4|NO2|NO3|Sr|I2|I|B|O2)-(?:Reagenz|Pulver)\b(?!\s+[A-D]\b)|([A-D])-(?:KH|Ca|Mg|NO3|PO4|K)\b)"#) else { return [] }
            let ns = withoutParentheses as NSString
            var list: [String] = []
            for m in re.matches(in: withoutParentheses, range: NSRange(location: 0, length: ns.length)) {
                for g in 1...6 where m.range(at: g).location != NSNotFound {
                    let w = ns.substring(with: m.range(at: g)).replacingOccurrences(of: " ", with: "")
                    if !list.contains(w) { list.append(w) }
                    break
                }
            }
            return list
        }
        var f = found(s.mainText)
        if f.isEmpty && mode == "titrate" {
            for j in stride(from: i - 1, through: 0, by: -1) where f.isEmpty && ["fill", "titrate", "drawUp"].contains(pictogramType(t.steps[j], in: t) ?? "") {
                f = found(t.steps[j].mainText)
            }
        }
        return f.first ?? ""   // only the first: later mentions are often notes („Reagenz B wird nicht gebraucht“)
    }

    /// Test with a color change (titration or color card, no measuring device).
    static func withColor(_ t: TestInstruction) -> Bool {
        let stepTypes = t.steps.map { pictogramType($0, in: t) }
        return stepTypes.contains { $0 == "titrate" || $0 == "colorChart" || $0 == "comparator" } && !stepTypes.contains("photometer")
    }
}

/// Bar above the steps (stays at the top): small tube with color change, step dots with key figure,
/// color bar with the colors of the sample in the course of the procedure.
struct TestBar: View {
    let test: TestInstruction
    let done: Set<Int>
    let current: Int?
    let jump: (Int) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let (startColor, endColor) = TestPictogram.colorPair(test)
        let withColor = TestPictogram.withColor(test)
        HStack(spacing: 10) {
            if withColor {
                TimelineView(.animation(paused: reduceMotion)) { ctx in
                    Canvas { c, g in
                        let f = min(g.width / 30, g.height / 60)
                        c.scaleBy(x: f, y: f)
                        let color = reduceMotion ? TestPictogram.mix(endColor, endColor, 0) : TestPictogram.mix(startColor, endColor, colorPhase(ctx.date.timeIntervalSinceReferenceDate, duration: 3.5))
                        c.fill(Path(roundedRect: CGRect(x: 8.5, y: 20, width: 13, height: 34), cornerRadius: 6), with: .color(color))
                        c.stroke(Path { p in
                            p.move(to: CGPoint(x: 7, y: 4)); p.addLine(to: CGPoint(x: 7, y: 48))
                            p.addArc(center: CGPoint(x: 15, y: 48), radius: 8, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true)
                            p.addLine(to: CGPoint(x: 23, y: 4))
                        }, with: .color(.primary), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    }
                }
                .scaledFrame(22, 44)
                .accessibilityHidden(true)
            }
            VStack(spacing: 6) {
                HStack(spacing: 2) {
                    ForEach(test.steps.indices, id: \.self) { i in
                        let finished = done.contains(i), isCurrent = i == current
                        Button { jump(i) } label: {
                            VStack(spacing: 2) {
                                ZStack {
                                    Circle().fill(finished ? Color.green.opacity(0.18) : isCurrent ? Color.primary : Color.clear)
                                    Circle().strokeBorder(finished || isCurrent ? Color.clear : Color.secondary.opacity(0.4))
                                    if finished { Image(systemName: "checkmark").scaledFont(.caption, .bold).foregroundStyle(.green) }
                                    else { Text("\(i + 1)").scaledFont(.caption, .bold).foregroundStyle(isCurrent ? Color(nsColor: .windowBackgroundColor) : .primary) }
                                }
                                .scaledFrame(24, 24)
                                Text(TestPictogram.keyDetail(test, i)).scaledFont(.caption2, isCurrent ? .bold : nil)
                                    .foregroundStyle(isCurrent ? .primary : .secondary).lineLimit(1).minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                        .help(tr("common.stepNumber", ["n": "\(i + 1)"]))
                    }
                }
                if withColor {
                    let v = TestPictogram.history(test)
                    let colorPair = ([v.first?.before ?? TestPictogram.uncolored] + v.map(\.after)).reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }
                    let names = colorPair.map(TestPictogram.colorNameDisplay).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
                    RoundedRectangle(cornerRadius: 4)
                        .fill(LinearGradient(colors: colorPair.map { TestPictogram.mix($0, $0, 0) }, startPoint: .leading, endPoint: .trailing))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.separator))
                        .scaledFrame(nil, 8)
                        .accessibilityLabel("\(tr("pictograms.sampleColor")): \(names.joined(separator: " → "))")
                    HStack {
                        ForEach(Array(names.enumerated()), id: \.offset) { k, n in
                            if k > 0 { Spacer() }
                            Text(n).scaledFont(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }
}

/// Card strip like on the package insert: per step key figure, image and following sample color; tap jumps to the step.
/// Columns of the card strip (like `stripColumns` in app.js): at most `maxColumns` tiles per row and each
/// at least `min` wide; otherwise as few rows as necessary, evenly distributed (5 → 3+2, 6 → 3+3, 8 → 4+4, 10 → 4+4+2).
nonisolated func stripColumns(_ n: Int, breadth: CGFloat, min: CGFloat, gap: CGFloat, maxColumns: Int = 4) -> Int {
    guard n > 0 else { return 1 }
    let perRow = max(1, Swift.min(maxColumns, Int(((breadth + gap) / (min + gap)).rounded(.down))))
    let rows = (n + perRow - 1) / perRow
    return (n + rows - 1) / rows
}

/// Grid of the card strip: full width, equally wide columns, all tiles of a row equally tall.
struct StripGrid: Layout {
    var minBreadth: CGFloat
    var gap: CGFloat = 6

    private func measureGrid(_ breadth: CGFloat, _ subviews: Subviews) -> (cols: Int, cell: CGFloat, height: CGFloat) {
        let s = stripColumns(subviews.count, breadth: breadth, min: minBreadth, gap: gap)
        let cell = max(0, (breadth - CGFloat(s - 1) * gap) / CGFloat(s))
        let h = subviews.map { $0.sizeThatFits(ProposedViewSize(width: cell, height: nil)).height }.max() ?? 0
        return (s, cell, h)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let breadth = proposal.width ?? CGFloat(subviews.count) * (minBreadth + gap)
        let m = measureGrid(breadth, subviews)
        let rows = (subviews.count + m.cols - 1) / m.cols
        return CGSize(width: breadth, height: CGFloat(rows) * m.height + CGFloat(rows - 1) * gap)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let m = measureGrid(bounds.width, subviews)
        for (i, v) in subviews.enumerated() {
            let x = bounds.minX + CGFloat(i % m.cols) * (m.cell + gap)
            let y = bounds.minY + CGFloat(i / m.cols) * (m.height + gap)
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: m.cell, height: m.height))
        }
    }
}

struct TestStrip: View {
    let test: TestInstruction
    let done: Set<Int>
    let current: Int?
    /// Tap on a tile: complete the step or start its timer (`TestRun.activate`)
    let activate: (Int) -> Void
    @Environment(\.fontFactor) private var fontFactor

    var body: some View {
        let (startColor, endColor) = TestPictogram.colorPair(test)
        let v = TestPictogram.history(test)
        StripGrid(minBreadth: 84 * fontFactor) {
            ForEach(test.steps.indices, id: \.self) { i in
                let s = test.steps[i], finished = done.contains(i), isCurrent = i == current
                Button { activate(i) } label: {
                    VStack(spacing: 2) {
                        Text(TestPictogram.keyDetail(test, i).isEmpty ? " " : TestPictogram.keyDetail(test, i)).scaledFont(.caption, .bold).lineLimit(1)
                        if let pictogramType = TestPictogram.pictogramType(s, in: test) {
                            Pictogram(pictogramType: pictogramType, startColor: startColor, endColor: endColor, before: isCurrent ? v[i].before : v[i].after, after: v[i].after,
                                       current: isCurrent, finished: false, bottle: TestPictogram.fromBottle(test, i))
                                .scaledFrame(48, 48)
                        } else {
                            Color.clear.scaledFrame(48, 48)
                        }
                        let r = TestPictogram.reagent(test, i)
                        Text(r.isEmpty ? " " : r)
                            .scaledFont(.caption, .bold).lineLimit(1)
                            .padding(.horizontal, 7).padding(.vertical, 1)
                            .background(r.isEmpty ? Color.clear : Color.accentColor.opacity(0.14), in: Capsule())
                            .foregroundStyle(Color.accentColor)
                            .help(tr("common.reagent"))
                    }
                    .padding(.vertical, 6).padding(.horizontal, 4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(isCurrent ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: isCurrent ? 2 : 0.5))
                    .overlay(alignment: .bottomLeading) {
                        Group { if finished { Image(systemName: "checkmark").foregroundStyle(.green) } else { Text("\(i + 1)").foregroundStyle(.secondary) } }
                            .scaledFont(.caption2, .bold).padding(5)
                    }
                    .opacity(finished ? 0.6 : 1)
                }
                .buttonStyle(.plain)
                .help(finished ? tr("tests.markStepOpen", ["n": "\(i + 1)"])
                      : (s.durationSeconds ?? 0) >= timerThreshold ? tr("tests.startTimer", ["duration": durationText(s.durationSeconds ?? 0)])
                      : tr("tests.markStepDone", ["n": "\(i + 1)"]))
            }
        }
        .padding(.vertical, 2)
    }
}

extension TestInstruction.Step {
    /// Step text without variants at the end (basis for image, key figure, reagent and sample color)
    nonisolated var mainText: String { TestPictogram.variants(text).mainText }
}
