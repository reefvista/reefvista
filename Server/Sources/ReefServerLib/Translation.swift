import Foundation
import Hummingbird
import ReefCore

/// Language per request: header `X-Language` (de, it, en; sent by web app and Mac app), otherwise `Accept-Language`,
/// otherwise German. Applies to all texts the server produces (messages, names, errors) and to the number format.
/// The header `X-Units` (metric, imperial) sets the units of volumes in those texts.
public struct LanguageMiddleware: RouterMiddleware {
    public typealias Context = ReefRequestContext
    public init() {}
    public func handle(_ request: Request, context: Context, next: (Request, Context) async throws -> Response) async throws -> Response {
        let own = request.headers.first { $0.name.canonicalName == "x-language" }?.value
        let headerContent = own ?? request.headers[.acceptLanguage]
        let language = Language.detect(acceptLanguage: headerContent)
        // units of the device (since 2026-12-04): only texts naming a volume of water change, numbers in the API stay metric
        let units = request.headers.first { $0.name.canonicalName == "x-units" }.flatMap { UnitSystem(rawValue: $0.value) } ?? .metric
        // region format of the device (since 2026-12-05): numbers and numeric dates in texts made here (messages, notes)
        let locale = NumberFormat.locale(header: request.headers.first { $0.name.canonicalName == "x-locale" }?.value)
        return try await Language.$overridden.withValue(language) {
            try await UnitSystem.$overridden.withValue(units) {
                try await NumberFormat.$overriddenLocale.withValue(locale) {
                    try await next(request, context)
                }
            }
        }
    }
}

extension AdditionalParameter {
    /// Name, abbreviation and measuring devices in the current language (output only; only the key is stored).
    var translated: AdditionalParameter { var z = self; z.name = Names.t(name); z.short = Names.t(short); z.tests = Names.list(tests); return z }
}

extension ICPElement {
    var translated: ICPElement { var e = self; e.name = Names.t(name); e.groupName = Names.t(groupName); return e }
}

/// Translation of fixed names the server delivers (values, additional values, ICP elements and groups,
/// measuring devices in the home-test notes, product groups). The catalogs store the ID (`area.name`); product names in the
/// home-test lists stay untranslated (`list` keeps unknown entries).
enum Names {
    static let table: [String: (de: String, it: String, en: String)] = [
        // Water values
        "parameter.calcium": ("Calcium", "Calcio", "Calcium"),
        "parameter.magnesium": ("Magnesium", "Magnesio", "Magnesium"),
        "parameter.kh": ("KH", "KH", "KH"),
        "parameter.potassium": ("Kalium", "Potassio", "Potassium"),
        "parameter.nitrate": ("Nitrat", "Nitrati", "Nitrate"),
        "parameter.phosphate": ("Phosphat", "Fosfati", "Phosphate"),
        "parameter.temperature": ("Temperatur", "Temperatura", "Temperature"),
        "parameter.density": ("Dichte", "Densità", "Density"),
        "parameter.relativeDensity": ("Relative Dichte", "Densità relativa", "Relative density"),
        "parameter.salinity": ("Salinität", "Salinità", "Salinity"),
        "parameter.ph": ("pH", "pH", "pH"),
        "parameterShort.kh": ("KH", "KH", "KH"),
        "parameterShort.temperature": ("Temp.", "Temp.", "Temp."),
        "parameterShort.density": ("Dichte", "Densità", "Density"),
        "parameterShort.relativeDensity": ("Rel. Dichte", "Dens. rel.", "Rel. density"),
        "parameterShort.salinity": ("Salinität", "Salinità", "Salinity"),
        "parameterShort.ph": ("pH", "pH", "pH"),
        // Additional values
        "additional.nh4": ("Ammonium", "Ammonio", "Ammonium"),
        "additional.no2": ("Nitrit", "Nitriti", "Nitrite"),
        "additional.sio4": ("Silikat", "Silicati", "Silicate"),
        "additional.sr": ("Strontium", "Stronzio", "Strontium"),
        "additional.iodine": ("Iod", "Iodio", "Iodine"),
        "additional.boron": ("Bor", "Boro", "Boron"),
        "additional.cu": ("Kupfer", "Rame", "Copper"),
        "additional.fe": ("Eisen", "Ferro", "Iron"),
        "additional.o2": ("Sauerstoff", "Ossigeno", "Oxygen"),
        "additional.orp": ("Redoxpotential", "Potenziale redox", "Redox potential"),
        "additional.conductivity": ("Leitfähigkeit", "Conducibilità", "Conductivity"),
        "additionalShort.conductivity": ("LF", "CE", "EC"),
        // ICP groups
        "icpGroup.macro": ("Makroelemente und Halogene", "Macroelementi e alogeni", "Macro elements and halogens"),
        "icpGroup.nutrients": ("Nährstoffe", "Nutrienti", "Nutrients"),
        "icpGroup.traces": ("Spurenelemente", "Oligoelementi", "Trace elements"),
        "icpGroup.contaminants": ("Weitere Elemente und mögliche Schadstoffe", "Altri elementi e possibili inquinanti", "Other elements and possible pollutants"),
        // ICP elements
        "icp.na": ("Natrium", "Sodio", "Sodium"),
        "icp.cl": ("Chlorid", "Cloruri", "Chloride"),
        "icp.mg": ("Magnesium", "Magnesio", "Magnesium"),
        "icp.ca": ("Calcium", "Calcio", "Calcium"),
        "icp.k": ("Kalium", "Potassio", "Potassium"),
        "icp.sr": ("Strontium", "Stronzio", "Strontium"),
        "icp.s": ("Schwefel", "Zolfo", "Sulphur"),
        "icp.so4": ("Sulfat", "Solfati", "Sulphate"),
        "icp.b": ("Bor", "Boro", "Boron"),
        "icp.br": ("Brom", "Bromo", "Bromine"),
        "icp.f": ("Fluorid", "Fluoruri", "Fluoride"),
        "icp.i": ("Iod", "Iodio", "Iodine"),
        "icp.no3": ("Nitrat", "Nitrati", "Nitrate"),
        "icp.no2": ("Nitrit", "Nitriti", "Nitrite"),
        "icp.p": ("Phosphor", "Fosforo", "Phosphorus"),
        "icp.po4ges": ("Gesamtphosphat", "Fosfati totali", "Total phosphate"),
        "icp.po4": ("Ortho-Phosphat", "Ortofosfati", "Orthophosphate"),
        "icp.si": ("Silicium", "Silicio", "Silicon"),
        "icp.sio4": ("Silicat", "Silicati", "Silicate"),
        "icp.zn": ("Zink", "Zinco", "Zinc"),
        "icp.mn": ("Mangan", "Manganese", "Manganese"),
        "icp.fe": ("Eisen", "Ferro", "Iron"),
        "icp.mo": ("Molybdän", "Molibdeno", "Molybdenum"),
        "icp.v": ("Vanadium", "Vanadio", "Vanadium"),
        "icp.cu": ("Kupfer", "Rame", "Copper"),
        "icp.ni": ("Nickel", "Nichel", "Nickel"),
        "icp.co": ("Kobalt", "Cobalto", "Cobalt"),
        "icp.cr": ("Chrom", "Cromo", "Chromium"),
        "icp.li": ("Lithium", "Litio", "Lithium"),
        "icp.ba": ("Barium", "Bario", "Barium"),
        "icp.al": ("Aluminium", "Alluminio", "Aluminium"),
        "icp.se": ("Selen", "Selenio", "Selenium"),
        "icp.sn": ("Zinn", "Stagno", "Tin"),
        "icp.sb": ("Antimon", "Antimonio", "Antimony"),
        "icp.as": ("Arsen", "Arsenico", "Arsenic"),
        "icp.be": ("Beryllium", "Berillio", "Beryllium"),
        "icp.cd": ("Cadmium", "Cadmio", "Cadmium"),
        "icp.pb": ("Blei", "Piombo", "Lead"),
        "icp.hg": ("Quecksilber", "Mercurio", "Mercury"),
        "icp.ag": ("Silber", "Argento", "Silver"),
        "icp.la": ("Lanthan", "Lantanio", "Lanthanum"),
        "icp.ti": ("Titan", "Titanio", "Titanium"),
        "icp.w": ("Wolfram", "Tungsteno", "Tungsten"),
        "icp.zr": ("Zirkonium", "Zirconio", "Zirconium"),
        "icp.sc": ("Scandium", "Scandio", "Scandium"),
        "icp.rb": ("Rubidium", "Rubidio", "Rubidium"),
        "icp.tl": ("Thallium", "Tallio", "Thallium"),
        "icp.bi": ("Bismut", "Bismuto", "Bismuth"),
        "icp.te": ("Tellur", "Tellurio", "Tellurium"),
        // Measuring devices (home-test notes)
        "device.thermometer": ("Thermometer", "Termometro", "Thermometer"),
        "device.temperatureProbe": ("Temperaturfühler (Steuercomputer)", "Sonda di temperatura (centralina)", "Temperature probe (controller)"),
        "device.hydrometer": ("Aräometer (Dichtespindel)", "Densimetro a galleggiante", "Hydrometer"),
        "device.refractometerDensity": ("Refraktometer mit Dichteskala", "Rifrattometro con scala di densità", "Refractometer with density scale"),
        "device.refractometer": ("Refraktometer", "Rifrattometro", "Refractometer"),
        "device.conductivityProbe": ("Leitwert-Sonde", "Sonda di conducibilità", "Conductivity probe"),
        "device.phProbe": ("pH-Sonde (Steuercomputer oder Handmessgerät)", "Sonda pH (centralina o strumento portatile)", "pH probe (controller or handheld meter)"),
        "device.probe": ("Sonde", "Sonda", "Probe"),
        "device.redoxProbe": ("Redox-Sonde (Steuercomputer)", "Sonda redox (centralina)", "Redox probe (controller)"),
        "device.redSeaTraceColorsIron": ("Red Sea Trace-Colors Pro (Eisen-Teil)", "Red Sea Trace-Colors Pro (parte ferro)", "Red Sea Trace-Colors Pro (iron part)"),
        // Product groups
        "agentGroup.manufacturerProfiles": ("Dosiersysteme (Herstellerangaben)", "Sistemi di dosaggio (dati del produttore)", "Dosing systems (manufacturer statements)"),
        "agentGroup.manufacturerProfilesOutdated": ("Dosiersysteme (nicht mehr im Handel)", "Sistemi di dosaggio (non più in commercio)", "Dosing systems (no longer sold)"),
        "agentGroup.aquaCalculatorProfiles": ("AquaCalculator-Profile", "Profili AquaCalculator", "AquaCalculator profiles"),
        "agentGroup.aquaCalculatorProfilesOutdated": ("AquaCalculator-Profile (veraltet)", "Profili AquaCalculator (obsoleti)", "AquaCalculator profiles (outdated)"),
    ]

    /// Name in the current language; unknown IDs (e.g. formulas such as „NO₃“ or product names) unchanged.
    static func t(_ id: String) -> String {
        table[id] == nil ? id : localizedText(id, [:], in: table)
    }

    /// Comma-separated list (test kits and measuring devices): translate every entry the table knows.
    static func list(_ text: String) -> String {
        text.components(separatedBy: ", ").map(t).joined(separator: ", ")
    }
}
