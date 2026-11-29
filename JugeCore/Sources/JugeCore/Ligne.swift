import Foundation

/// Côté de la ligne où la balle est faute, dans l'image en portrait (x vers la droite).
public enum CoteFaute: String, Codable, Sendable {
    case gauche, droite
}

/// Ligne dans l'axe du téléphone, dans l'image en portrait (1080 × 1920 en 240 i/s).
/// Chaque bord est une droite x = a·y + b, valable de y0 (bout lointain) à y1 (bout proche).
public struct LigneAxe: Codable, Equatable, Sendable {
    public var gauche: [Double]   // [a, b] du bord gauche
    public var droite: [Double]   // [a, b] du bord droit
    public var y0: Int
    public var y1: Int
    public var coteFaute: CoteFaute

    public init(gauche: [Double], droite: [Double], y0: Int, y1: Int, coteFaute: CoteFaute) {
        self.gauche = gauche; self.droite = droite; self.y0 = y0; self.y1 = y1; self.coteFaute = coteFaute
    }

    public func bords(_ y: Double) -> (Double, Double) {
        (Maths.polyval(gauche, y), Maths.polyval(droite, y))
    }

    /// Zone de l'image analysée pour la balle (mêmes marges que juge_ligne.py), bornée à l'image.
    public func zoneAnalyse(largeur: Int, hauteur: Int) -> ZoneImage {
        let xs = [gauche, droite].flatMap { p in [Double(y0), Double(y1)].map { Maths.polyval(p, $0) } }
        let x0 = max(0, Int(xs.min()!) - 300)
        let x1 = min(largeur, Int(xs.max()!) + 300)
        let yA = max(0, y0 - 80)
        let yB = min(hauteur, y1 + 40)
        return ZoneImage(x: x0, y: yA, largeur: (x1 - x0) / 2 * 2, hauteur: (yB - yA) / 2 * 2)
    }
}

public struct ZoneImage: Codable, Equatable, Sendable {
    public var x: Int, y: Int, largeur: Int, hauteur: Int
    public init(x: Int, y: Int, largeur: Int, hauteur: Int) {
        self.x = x; self.y = y; self.largeur = largeur; self.hauteur = hauteur
    }
}

/// Réglages du jugement, repris de juge_ligne.py (validés par Bruno le 2026-11-14).
public struct Reglages: Codable, Sendable {
    public var largeurLigneCm = 5.0
    public var litigeCm = 5.0
    public var procheCm = 30.0
    public var vitesseJeuPxS = 384.0
    public var maxTrou = 14
    public var minPixJaunes = 12
    /// Annonce rapide d'une faute nette quand la balle est suivie sans trou (bonne lumière).
    public var anticipation = true
    /// Images suivies sans trou après le rebond avant l'annonce rapide (10 images = 42 ms à 240 i/s).
    public var imagesAnticipation = 10
    /// Images suivies sans trou juste avant le rebond.
    public var imagesAvantAnticipation = 8
    /// Marge de sécurité en plus pour l'annonce rapide (cm) : seules les fautes nettes partent en avance.
    public var margeAnticipationCm = 3.0
    /// Modèle d'empreinte (essai, coupé par défaut). La position mesurée est le centre du contact,
    /// mais la balle est bonne si une partie de son empreinte touche la ligne. Au lieu du plancher
    /// fixe de 5 cm, on encadre la demi-largeur de l'empreinte entre un minimum et un maximum :
    /// bonne si le centre est à moins de « minimum − marge » du bord extérieur, faute au-delà de
    /// « maximum + marge ». La zone douteuse passe de [−marge, max(marge, 5 cm)] à
    /// [min − marge, max + marge].
    public var modeleEmpreinte = false
    public var demiEmpreinteMinCm = 1.0
    public var demiEmpreinteMaxCm = 2.5
    public init() {}

    /// Distance au bord extérieur au-delà de laquelle une balle peut être annoncée faute.
    public func seuilFauteCm(marge: Double) -> Double {
        modeleEmpreinte ? demiEmpreinteMaxCm + marge : max(marge, litigeCm)
    }

    /// Distance au bord extérieur en deçà de laquelle la balle est bonne.
    public func seuilBonneCm(marge: Double) -> Double {
        modeleEmpreinte ? demiEmpreinteMinCm - marge : -marge
    }
}
