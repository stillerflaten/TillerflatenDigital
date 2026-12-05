import Foundation
import SwiftData

// Alle felt har standardverdier, så det blir enkelt å skru på iCloud-synk senere.

enum Utgiftskategori: String, CaseIterable, Identifiable, Codable {
    case programvare, utstyr, driftsmiddel, kontor, telefonInternett, kurs, markedsforing, reise, regnskap, annet

    var id: String { rawValue }

    var navn: String {
        switch self {
        case .programvare: "Programvare og abonnement"
        case .utstyr: "Utstyr under 30 000 kr"
        case .driftsmiddel: "Utstyr over 30 000 kr (avskrives)"
        case .kontor: "Kontorrekvisita"
        case .telefonInternett: "Telefon og internett"
        case .kurs: "Kurs og faglitteratur"
        case .markedsforing: "Markedsføring"
        case .reise: "Reise"
        case .regnskap: "Regnskap, bank og gebyrer"
        case .annet: "Annet"
        }
    }

    var ikon: String {
        switch self {
        case .programvare: "app.badge"
        case .utstyr: "laptopcomputer"
        case .driftsmiddel: "desktopcomputer"
        case .kontor: "paperclip"
        case .telefonInternett: "wifi"
        case .kurs: "book"
        case .markedsforing: "megaphone"
        case .reise: "airplane"
        case .regnskap: "building.columns"
        case .annet: "tray"
        }
    }

    var hjelpetekst: String? {
        switch self {
        case .programvare: "F.eks. Apple Developer Program, Claude, GitHub, domene og webhotell."
        case .driftsmiddel: "Trekkes ikke fra med en gang. Legg også utstyret inn under Kalkulatorer → Avskrivning, så regner appen ut årets fradrag."
        case .telefonInternett: "Brukes det også privat? Sett næringsandelen til det du faktisk bruker i foretaket."
        default: nil
        }
    }
}

/// Noe som kan ha flere vedlegg (bilder og PDF-er): bilag og inntekter.
protocol HarVedlegg: PersistentModel {
    var vedlegg: [Vedlegg]? { get set }
}

extension HarVedlegg {
    /// Vedleggene i den rekkefølgen de ble lagt til.
    var sorterteVedlegg: [Vedlegg] {
        (vedlegg ?? []).sorted { ($0.opprettet, $0.nr) < ($1.opprettet, $1.nr) }
    }
}

/// En kvittering eller regning.
@Model
final class Bilag {
    var uuid: UUID = UUID()
    var dato: Date = Date.now
    var tittel: String = ""
    /// Totalbeløp slik det står på kvitteringen (inkl. mva).
    var belop: Double = 0
    /// Mva-beløpet på kvitteringen. Brukes bare hvis du er mva-registrert.
    var mva: Double = 0
    var kategoriRaw: String = Utgiftskategori.annet.rawValue
    /// Prosent (0–100) av utgiften som gjelder foretaket.
    var naeringsandel: Double = 100
    var notat: String = ""

    var erRegning: Bool = false
    var forfallsdato: Date? = nil
    var erBetalt: Bool = true
    /// Kjøpt fra utlandet uten norsk mva (f.eks. Apple Developer, Claude, GitHub).
    /// Er du mva-registrert, skal du selv beregne mva av slike kjøp («omvendt avgiftsplikt»).
    var fraUtlandet: Bool = false

    /// Bildet fra første versjon av appen (ett bilde per bilag). Flyttes til `vedlegg`
    /// når appen starter, se `Lagring.flyttGamleBilder`. Ikke bruk dette feltet ellers.
    @Attribute(.externalStorage) var bilde: Data? = nil

    /// Bilder av kvitteringen (flere sider, vedlegg, betalingsbekreftelse osv.).
    @Relationship(deleteRule: .cascade, inverse: \Vedlegg.bilag) var vedlegg: [Vedlegg]? = []

    var kategori: Utgiftskategori {
        get { Utgiftskategori(rawValue: kategoriRaw) ?? .annet }
        set { kategoriRaw = newValue.rawValue }
    }

    /// Om mva-en på denne kvitteringen kan trekkes fra, altså om foretaket var mva-registrert da den ble betalt.
    func harMvaFradrag(mvaRegistrert: Bool, mvaFra: Date? = Mva.registrertFra) -> Bool {
        guard mvaRegistrert else { return false }
        guard let fra = mvaFra else { return true }
        return dato >= Frister.kalender.startOfDay(for: fra)
    }

    /// Beløpet som kan trekkes fra som kostnad i år.
    func fradrag(mvaRegistrert: Bool, mvaFra: Date? = Mva.registrertFra) -> Double {
        guard kategori != .driftsmiddel else { return 0 }
        // Kjøp fra utlandet har ingen norsk mva på kvitteringen. Mva-en beregnes i mva-meldingen og nuller seg ut.
        let grunnlag = harMvaFradrag(mvaRegistrert: mvaRegistrert, mvaFra: mvaFra) && !fraUtlandet ? belop - mva : belop
        return grunnlag * naeringsandel / 100
    }

    /// Mva du får tilbake for denne kvitteringen (bare den delen som gjelder foretaket).
    func inngaendeMva(mvaRegistrert: Bool, mvaFra: Date? = Mva.registrertFra) -> Double {
        harMvaFradrag(mvaRegistrert: mvaRegistrert, mvaFra: mvaFra) && !fraUtlandet ? mva * naeringsandel / 100 : 0
    }

    init(dato: Date = .now, tittel: String = "", belop: Double = 0, kategori: Utgiftskategori = .annet) {
        self.dato = dato
        self.tittel = tittel
        self.belop = belop
        self.kategoriRaw = kategori.rawValue
    }
}

/// Et bilde eller en PDF knyttet til et bilag eller en inntekt.
@Model
final class Vedlegg {
    var uuid: UUID = UUID()
    var opprettet: Date = Date.now
    /// Rekkefølge når flere bilder legges til samtidig (f.eks. sider fra skanneren).
    var nr: Int = 0
    @Attribute(.externalStorage) var data: Data? = nil
    /// «jpg» for bilder og skann, «pdf» for kvitteringer som kom som PDF, ellers filendelsen,
    /// f.eks. «csv», «txt» eller «xlsx» for rapporter og regneark.
    var filtype: String = "jpg"
    var bilag: Bilag?
    var inntekt: Inntekt?

    init(data: Data, nr: Int = 0, filtype: String = "jpg") {
        self.data = data
        self.nr = nr
        self.filtype = filtype
    }

    var erPdf: Bool { filtype.lowercased() == "pdf" }
    /// Bilder og skann. Alt annet (PDF, regneark, tekstfiler) åpnes i forhåndsvisningen.
    var erBilde: Bool { ["jpg", "jpeg", "png", "heic"].contains(filtype.lowercased()) }
}

/// En utbetaling eller annen inntekt.
@Model
final class Inntekt {
    var uuid: UUID = UUID()
    var dato: Date = Date.now
    var belop: Double = 0
    var kilde: String = "App Store"
    var notat: String = ""
    /// Måneden salget gjelder (første dag i måneden), f.eks. oktober for en Apple-utbetaling i desember.
    /// Bare til informasjon: inntekten regnes alltid med i året den kom på konto (`dato`).
    var salgsperiode: Date? = nil
    /// Dokumentasjonen fra første versjon (ett bilde eller én PDF). Flyttes til `vedlegg`
    /// når appen starter, se `Lagring.flyttGamleBilder`. Ikke bruk dette feltet ellers.
    @Attribute(.externalStorage) var bilde: Data? = nil
    /// «jpg» eller «pdf».
    var bildeFiltype: String = "jpg"

    /// Dokumentasjon: utbetalingsrapport, skjermbilde fra nettbanken, faktura osv.
    @Relationship(deleteRule: .cascade, inverse: \Vedlegg.inntekt) var vedlegg: [Vedlegg]? = []

    /// F.eks. «oktober 2026», eller nil hvis salgsperioden ikke er valgt.
    var salgsperiodeTekst: String? {
        salgsperiode.map(Inntekt.periodeTekst)
    }

    /// Notatet, med salgsperioden foran når den er valgt. Brukes i CSV og årsrapport.
    var notatMedPeriode: String {
        guard let periode = salgsperiodeTekst else { return notat }
        return notat.isEmpty ? "Salg \(periode)" : "Salg \(periode). \(notat)"
    }

    static func periodeTekst(_ dato: Date) -> String {
        var format = Date.FormatStyle.dateTime.month(.wide).year()
        format.timeZone = Frister.kalender.timeZone
        return dato.formatted(format)
    }

    /// Første dag i måneden, så samme måned alltid lagres likt.
    static func maanedStart(_ dato: Date) -> Date {
        Frister.kalender.dateInterval(of: .month, for: dato)?.start ?? dato
    }

    init(dato: Date = .now, belop: Double = 0, kilde: String = "App Store") {
        self.dato = dato
        self.belop = belop
        self.kilde = kilde
    }

    /// Appbutikkene som betaler ut fra utlandet (Apple og Google).
    /// Salget til dem er fritatt for norsk mva.
    static let appbutikker: Set<String> = ["App Store", "Google Play"]

    /// Utbetaling fra App Store eller Google Play.
    var erFraAppbutikk: Bool { Inntekt.appbutikker.contains(kilde) }
}

/// Utstyr som avskrives (eller trekkes fra direkte).
@Model
final class Driftsmiddel {
    var uuid: UUID = UUID()
    var navn: String = ""
    var kjopsdato: Date = Date.now
    /// Inkl. mva hvis du ikke er mva-registrert.
    var kostpris: Double = 0
    var gruppeRaw: String = Saldogruppe.a.rawValue
    var naeringsandel: Double = 100
    var levetidMinst3Aar: Bool = true
    var notat: String = ""

    var gruppe: Saldogruppe {
        get { Saldogruppe(rawValue: gruppeRaw) ?? .a }
        set { gruppeRaw = newValue.rawValue }
    }

    var kjopsaar: Int { Frister.kalender.component(.year, from: kjopsdato) }

    func metode(satser: Skattesatser) -> Fradragsmetode {
        Avskrivning.metode(kostpris: kostpris, naeringsandel: naeringsandel / 100,
                           levetidMinst3Aar: levetidMinst3Aar, gruppe: gruppe, satser: satser)
    }

    init(navn: String = "", kjopsdato: Date = .now, kostpris: Double = 0, gruppe: Saldogruppe = .a) {
        self.navn = navn
        self.kjopsdato = kjopsdato
        self.kostpris = kostpris
        self.gruppeRaw = gruppe.rawValue
    }
}

/// Kjøring med egen bil for foretaket.
@Model
final class Kjoretur {
    var uuid: UUID = UUID()
    var dato: Date = Date.now
    var fra: String = ""
    var til: String = ""
    var formal: String = ""
    var km: Double = 0

    init(dato: Date = .now, fra: String = "", til: String = "", formal: String = "", km: Double = 0) {
        self.dato = dato
        self.fra = fra
        self.til = til
        self.formal = formal
        self.km = km
    }
}

extension Bilag: HarVedlegg {}
extension Inntekt: HarVedlegg {}

extension Date {
    var aar: Int { Frister.kalender.component(.year, from: self) }
}
