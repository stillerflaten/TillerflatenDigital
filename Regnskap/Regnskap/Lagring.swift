import Foundation
import SwiftData

/// Hvor dataene lagres: i appen på telefonen, og synkronisert til din private iCloud.
enum Lagring {
    /// Må være lik containeren under Signing & Capabilities → iCloud i Xcode.
    static let iCloudContainer = "iCloud.Silje.Regnskap"

    static let schema = Schema([Bilag.self, Vedlegg.self, Inntekt.self, Driftsmiddel.self, Kjoretur.self,
                                     Kunde.self, Faktura.self, FakturaLinje.self, FastUtgift.self,
                                     Prosjekt.self, Timeforing.self, Avtale.self, Dokument.self,
                                     Huskepunkt.self])

    /// Om appen fikk koblet seg til iCloud ved oppstart.
    private(set) static var brukerICloud = false

    /// Er du logget inn på iCloud på denne enheten?
    static var iCloudKontoFinnes: Bool {
        FileManager.default.ubiquityIdentityToken != nil
    }

    static func lagContainer() -> ModelContainer {
        // Prøv iCloud-synk først. Hvis iCloud ikke er satt opp i Xcode ennå,
        // lagres alt lokalt i samme fil, så ingenting forsvinner.
        do {
            let konfig = ModelConfiguration(schema: schema, cloudKitDatabase: .private(iCloudContainer))
            let container = try ModelContainer(for: schema, configurations: konfig)
            brukerICloud = true
            return container
        } catch {
            print("iCloud-synk er ikke tilgjengelig, lagrer lokalt: \(error)")
        }
        do {
            let konfig = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
            return try ModelContainer(for: schema, configurations: konfig)
        } catch {
            fatalError("Klarte ikke å åpne databasen: \(error)")
        }
    }

    /// Flytter bilder fra første versjon (ett bilde per bilag eller inntekt) over til vedlegg.
    @MainActor
    static func flyttGamleBilder(_ context: ModelContext) {
        var endret = false
        for inntekt in (try? context.fetch(FetchDescriptor<Inntekt>())) ?? [] {
            guard let data = inntekt.bilde else { continue }
            let vedlegg = Vedlegg(data: data, filtype: inntekt.bildeFiltype)
            vedlegg.opprettet = inntekt.dato
            context.insert(vedlegg)
            inntekt.vedlegg = (inntekt.vedlegg ?? []) + [vedlegg]
            inntekt.bilde = nil
            inntekt.bildeFiltype = "jpg"
            endret = true
        }
        guard let alle = try? context.fetch(FetchDescriptor<Bilag>()) else {
            if endret { try? context.save() }
            return
        }
        for bilag in alle {
            guard let data = bilag.bilde else { continue }
            let vedlegg = Vedlegg(data: data)
            vedlegg.opprettet = bilag.dato
            context.insert(vedlegg)
            bilag.vedlegg = (bilag.vedlegg ?? []) + [vedlegg]
            bilag.bilde = nil
            endret = true
        }
        if endret { try? context.save() }
    }
}
