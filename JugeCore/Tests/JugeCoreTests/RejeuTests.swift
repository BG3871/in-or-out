import Foundation
import XCTest
@testable import JugeCore

/// Rejeu des détections de IMG_1299 et IMG_1323 (exportées depuis juge_ligne.py) :
/// le cœur Swift doit retrouver les mêmes rebonds que le script, et les verdicts
/// doivent concorder avec les annotations de Bruno (dossiers « Balles bonnes » et « Balles fautes »).
final class RejeuTests: XCTestCase {
    struct Video {
        let dets: [Detection]
        let ligne: LigneAxe
        let attendus: [[String: Any]]
    }

    static var cache: [String: Video] = [:]

    func video(_ stem: String) throws -> Video {
        if let v = Self.cache[stem] { return v }
        let dir = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!
        let pts = try String(contentsOf: dir.appendingPathComponent("\(stem)_pts.csv"), encoding: .utf8)
            .split(separator: "\n").map { Double($0)! }
        let dets = try String(contentsOf: dir.appendingPathComponent("\(stem)_det.csv"), encoding: .utf8)
            .split(separator: "\n").map { l -> Detection in
                let c = l.split(separator: ",").map { Double($0)! }
                let f = Int(c[0])
                return Detection(image: f, temps: pts[f], x: c[1], y: c[2], aire: c[3])
            }
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent("\(stem)_expected.json"))) as! [String: Any]
        let l = json["line"] as! [String: Any]
        // Sur les deux vidéos, les balles fautes sont à droite de la ligne (côté vert).
        let ligne = LigneAxe(gauche: l["left"] as! [Double], droite: l["right"] as! [Double],
                             y0: l["y0"] as! Int, y1: l["y1"] as! Int, coteFaute: .droite)
        let v = Video(dets: dets, ligne: ligne, attendus: json["bounces"] as! [[String: Any]])
        Self.cache[stem] = v
        return v
    }

    func classes(_ v: Video, sans masque: (Double, Double)? = nil) -> [RebondClasse] {
        var d = v.dets
        if let (t, w) = masque { d = d.filter { abs($0.temps - t) > w } }
        return Classement.classer(AnalyseHorsLigne.rebonds(d), ligne: v.ligne)
    }

    /// Même liste de rebonds que juge_ligne.py, aux mêmes instants et distances.
    func testPariteAvecLeScript() throws {
        for stem in ["IMG_1299", "IMG_1323"] {
            let v = try video(stem)
            let B = classes(v)
            XCTAssertEqual(B.count, v.attendus.count, "\(stem) : nombre de rebonds")
            for (b, e) in zip(B, v.attendus) {
                XCTAssertEqual(b.rebond.t, e["t"] as! Double, accuracy: 1e-4, "\(stem) instant")
                XCTAssertEqual(b.rebond.x, e["x"] as! Double, accuracy: 0.05, "\(stem) x à \(b.rebond.t)")
                XCTAssertEqual(b.jeu, e["jeu"] as! Bool, "\(stem) jeu à \(b.rebond.t)")
                XCTAssertEqual(b.dribble, e["dribble"] as! Bool, "\(stem) dribble à \(b.rebond.t)")
                if let dcm = e["d_cm"] as? Double {
                    let a = try XCTUnwrap(b.appel, "\(stem) appel manquant à \(b.rebond.t)")
                    XCTAssertEqual(a.distanceCm, dcm, accuracy: 0.05, "\(stem) distance à \(b.rebond.t)")
                    XCTAssertEqual(a.margeCm, e["unc_cm"] as! Double, accuracy: 0.05, "\(stem) marge à \(b.rebond.t)")
                    XCTAssertEqual(a.niveau.rawValue, e["cls"] as! String, "\(stem) niveau à \(b.rebond.t)")
                    XCTAssertEqual(a.confiance.rawValue, e["conf"] as! String)
                } else {
                    XCTAssertNil(b.appel)
                }
            }
        }
    }

    /// Les 10 balles annotées par Bruno sur IMG_1323, et les 2 balles bonnes de IMG_1299 :
    /// jamais de flash sur une balle bonne, et chaque faute est annoncée.
    func testAnnotationsDeBruno() throws {
        let cas: [(String, Double, [Verdict])] = [
            ("IMG_1323", 349.375, [.bonne]), ("IMG_1323", 385.491, [.bonne, .douteuse]),
            ("IMG_1323", 446.923, [.bonne, .douteuse]), ("IMG_1323", 464.727, [.bonne]),
            ("IMG_1323", 610.166, [.bonne, .douteuse]), ("IMG_1323", 692.780, [.bonne]),
            ("IMG_1323", 466.594, [.faute]), ("IMG_1323", 731.779, [.faute]),
            ("IMG_1323", 833.479, [.faute]), ("IMG_1323", 858.282, [.faute]),
            ("IMG_1299", 1209.494, [.bonne]), ("IMG_1299", 1275.603, [.bonne]),
        ]
        for (stem, t, ok) in cas {
            let a = try appels(stem).filter { Self.complet($0) && abs($0.t - t) < 0.05 }
            XCTAssertEqual(a.count, 1, "\(stem) \(t) : appel absent ou en double")
            if let a = a.first { XCTAssertTrue(ok.contains(a.verdict), "\(stem) \(t) : \(a.verdict), attendu \(ok)") }
        }
    }

    /// Modèle d'empreinte (essai) : sur les deux vidéos, il ne change que la balle de 06:25.491
    /// (centre à 2 cm à l'intérieur du bord, marge 2,3 cm), douteuse avant et bonne après, comme
    /// l'a annotée Bruno. Tous les autres verdicts restent identiques.
    func testModeleEmpreinte() throws {
        var r = Reglages(); r.modeleEmpreinte = true
        var changes: [Double] = []
        for stem in ["IMG_1299", "IMG_1323"] {
            let v = try video(stem)
            let rebonds = AnalyseHorsLigne.rebonds(v.dets)
            let avant = Classement.classer(rebonds, ligne: v.ligne).filter(\.jeu).compactMap(\.appel)
            let apres = Classement.classer(rebonds, ligne: v.ligne, reglages: r).filter(\.jeu).compactMap(\.appel)
            XCTAssertEqual(avant.count, apres.count)
            for (a, b) in zip(avant, apres) where a.verdict != b.verdict {
                changes.append(a.t)
                XCTAssertEqual(a.verdict, .douteuse, "\(stem) \(a.t)")
                XCTAssertEqual(b.verdict, .bonne, "\(stem) \(a.t)")
            }
        }
        XCTAssertEqual(changes.count, 1)
        if let t = changes.first { XCTAssertEqual(t, 385.491, accuracy: 0.05) }
    }

    /// En direct, on doit annoncer exactement les mêmes rebonds de jeu que l'analyse complète.
    func testJugeDirectIdentiqueAuRejeu() throws {
        for stem in ["IMG_1299", "IMG_1323"] {
            let direct = try appels(stem).filter(Self.complet)
            let horsLigne = classes(try video(stem)).filter { $0.jeu }.compactMap(\.appel)
            XCTAssertEqual(direct.count, horsLigne.count, "\(stem)")
            // seule la durée d'image médiane (donc la marge) peut différer très légèrement :
            // en direct, les positions plus de 30 images après le rebond ne sont pas encore connues
            for (a, b) in zip(direct, horsLigne) {
                XCTAssertEqual(a.t, b.t); XCTAssertEqual(a.distanceCm, b.distanceCm)
                XCTAssertEqual(a.margeCm, b.margeCm, accuracy: 0.05)
                XCTAssertEqual(a.niveau, b.niveau); XCTAssertEqual(a.confiance, b.confiance)
                if a.verdict != b.verdict { XCTAssertLessThan(abs(abs(a.dehorsCm) - b.margeCm), 0.05) }
            }
        }
    }

    /// Délai entre le rebond et l'annonce en direct : moins de 0,25 s.
    func testDelaiDAnnonce() throws {
        let v = try video("IMG_1323")
        let juge = JugeDirect(ligne: v.ligne)
        let parImage = Dictionary(grouping: v.dets, by: \.image)
        let dir = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!
        let pts = try String(contentsOf: dir.appendingPathComponent("IMG_1323_pts.csv"), encoding: .utf8)
            .split(separator: "\n").map { Double($0)! }
        var pires = 0.0
        for (i, t) in pts.enumerated() {
            for a in juge.image(i, temps: t, detections: parImage[i] ?? []) { pires = max(pires, t - a.t) }
        }
        XCTAssertLessThan(pires, 0.25)
    }

    /// Balle masquée ±15 ms au contact : le rebond est retrouvé par extrapolation.
    func testBalleMasquee() throws {
        for (stem, t) in [("IMG_1323", 610.166), ("IMG_1299", 508.409)] {
            let v = try video(stem)
            let ref = classes(v).first { $0.jeu && abs($0.rebond.t - t) < 0.05 }?.appel
            let m = classes(v, sans: (t, 0.015)).first { $0.jeu && abs($0.rebond.t - t) < 0.05 }?.appel
            let r = try XCTUnwrap(ref), a = try XCTUnwrap(m, "\(stem) \(t) perdu quand la balle est masquée")
            XCTAssertGreaterThanOrEqual(a.extrapoleMs, 5)
            XCTAssertLessThanOrEqual(abs(a.distanceCm - r.distanceCm), max(3, a.margeCm))
        }
    }

    /// Verdict complet (et non l'annonce rapide, ni l'annulation d'une annonce rapide).
    static func complet(_ a: Appel) -> Bool { a.anticipation != .anticipee && a.anticipation != .annulee }

    /// Annonce rapide en bonne lumière : chaque faute annoncée en avance est confirmée par le
    /// verdict complet, jamais sur une balle bonne ou douteuse, et elle part en moins de 80 ms.
    func testAnnonceRapideToujoursConfirmee() throws {
        var total = 0, fautes = 0
        for stem in ["IMG_1299", "IMG_1323"] {
            let (tous, delais) = try direct(stem)
            let rapides = tous.filter { $0.anticipation == .anticipee }
            for a in tous where a.anticipation == .corrigee || a.anticipation == .annulee {
                XCTFail("\(stem) : annonce rapide contredite \(a)")
            }
            for a in rapides {
                let c = tous.filter { $0.anticipation == .confirmee && abs($0.t - a.t) < 0.05 }
                XCTAssertEqual(c.count, 1, "\(stem) \(a.t) : pas de confirmation")
                XCTAssertLessThan(delais[a.t]!, 0.08, "\(stem) \(a.t)")
                if let c = c.first { XCTAssertEqual(c.dehorsCm, a.dehorsCm, accuracy: 0.5) }
            }
            total += rapides.count
            fautes += tous.filter { Self.complet($0) && $0.verdict == .faute }.count
            let lents = tous.filter { Self.complet($0) && $0.verdict == .faute && $0.anticipation == nil }
            print("\(stem) : \(rapides.count) fautes sur \(rapides.count + lents.count) annoncées en avance")
        }
        XCTAssertGreaterThan(total, fautes / 3, "trop peu d'annonces rapides")
        // les 4 fautes annotées par Bruno sur IMG_1323 sont annoncées en avance ou normalement, jamais en double
        let (tous, _) = try direct("IMG_1323")
        for t in [466.594, 731.779, 833.479, 858.282] {
            let signaux = tous.filter { abs($0.t - t) < 0.05 && ($0.anticipation == .anticipee || ($0.anticipation == nil && $0.verdict == .faute)) }
            XCTAssertEqual(signaux.count, 1, "\(t)")
        }
    }

    /// Prudence : si la balle n'est pas vue sur chaque image autour du rebond (moins bonne lumière,
    /// balle cachée), pas d'annonce rapide ; on attend le verdict complet.
    func testPasDAnnonceRapideAvecUnTrou() throws {
        let v = try video("IMG_1323")
        for t in [466.594, 731.779, 833.479, 858.282] {
            // une image sur trois perdue autour du rebond
            let f0 = v.dets.min { abs($0.temps - t) < abs($1.temps - t) }!.image
            let dets = v.dets.filter { abs($0.image - f0) > 20 || $0.image % 3 != 0 }
            let juge = JugeDirect(ligne: v.ligne)
            let parImage = Dictionary(grouping: dets, by: \.image)
            var out: [Appel] = []
            for fr in parImage.keys.sorted() { out += juge.image(fr, temps: parImage[fr]![0].temps, detections: parImage[fr]!) }
            out += juge.terminer()
            XCTAssertFalse(out.contains { abs($0.t - t) < 0.05 && $0.anticipation == .anticipee }, "\(t)")
        }
    }

    /// Tous les appels en direct, avec le délai (temps de l'image où l'appel sort − instant du rebond).
    func direct(_ stem: String) throws -> ([Appel], [Double: Double]) {
        let v = try video(stem)
        let juge = JugeDirect(ligne: v.ligne)
        let parImage = Dictionary(grouping: v.dets, by: \.image)
        let dir = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!
        let pts = try String(contentsOf: dir.appendingPathComponent("\(stem)_pts.csv"), encoding: .utf8)
            .split(separator: "\n").map { Double($0)! }
        var out: [Appel] = [], delais: [Double: Double] = [:]
        for (i, t) in pts.enumerated() {
            for a in juge.image(i, temps: t, detections: parImage[i] ?? []) {
                out.append(a)
                if a.anticipation == .anticipee { delais[a.t] = t - a.t }
            }
        }
        return (out + juge.terminer(), delais)
    }

    func appels(_ stem: String) throws -> [Appel] {
        let v = try video(stem)
        let juge = JugeDirect(ligne: v.ligne)
        var out: [Appel] = []
        let parImage = Dictionary(grouping: v.dets, by: \.image)
        for fr in parImage.keys.sorted() {
            out += juge.image(fr, temps: parImage[fr]![0].temps, detections: parImage[fr]!)
        }
        return out + juge.terminer()
    }
}
