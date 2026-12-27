import Foundation
import Testing
import BatteryEngines
import VoltsyCore

struct LocalizationCatalogTests {
    private struct Catalog: Decodable {
        struct Entry: Decodable {
            struct Translation: Decodable {
                struct Unit: Decodable {
                    let state: String
                    let value: String
                }
                let stringUnit: Unit
            }
            let localizations: [String: Translation]
        }
        let strings: [String: Entry]
    }

    private func catalog(_ path: String) throws -> Catalog {
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let url = tests.appendingPathComponent("../../../../apps/" + path + ".xcstrings")
        return try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url))
    }

    @Test(arguments: [
        "Voltsy/Resources/Localizable", "Voltsy/Resources/InfoPlist",
        "Voltsy/Resources/CrossPromotion", "Shared/LiveActivity/Charging",
    ])
    func resourcesMatchAcrossLanguages(_ path: String) throws {
        let languages: Set<String> = [
            "ar", "bn", "ca", "cs", "da", "de", "el", "en", "es", "es-MX", "fi", "fr",
            "fr-CA", "gu", "he", "hi", "hr", "hu", "id", "it", "ja", "kn", "ko", "ml",
            "mr", "ms", "nb", "nl", "or", "pa", "pl", "pt-BR", "pt-PT", "ro", "ru", "sk",
            "sl", "sv", "ta", "te", "th", "tr", "uk", "ur", "vi", "zh-Hans", "zh-Hant",
        ]
        let strings = try catalog(path).strings
        try #require(!strings.isEmpty)
        let tokens = /%(@|lld|%)/
        for (key, entry) in strings {
            try #require(languages.isSubset(of: entry.localizations.keys), "Missing languages for \(key)")
            let expected = key.matches(of: tokens).map { String($0.0) }
            for (language, translation) in entry.localizations {
                let unit = translation.stringUnit
                #expect(unit.state == "translated", "\(language) · \(key)")
                #expect(!unit.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                        "\(language) · \(key)")
                #expect(unit.value.matches(of: tokens).map { String($0.0) } == expected,
                        "Format mismatch in \(language) for \(key)")
            }
        }
    }

    private func german(_ path: String) throws -> [String: String] {
        let catalog = try catalog(path)
        var translations: [String: String] = [:]
        for (key, entry) in catalog.strings {
            let unit = try #require(entry.localizations["de"]?.stringUnit, "Missing German for \(key)")
            translations[key] = unit.value
        }
        return translations
    }

    @Test func appCopyCoversEveryMoodTipAndDynamicValue() throws {
        let strings = try german("Voltsy/Resources/Localizable")
        let moods = VoltMood.allCases.flatMap { [$0.rawValue.capitalized, VoltCaption.text(for: $0)] }
        let tips = CareTips.all.flatMap { [$0.title, $0.body] }
        let controls = [
            "Unplug nudge at %lld%%", "Low alert at %lld%%", "~%lldh %lldm left",
            "Unlock Pro for %@", "90 days of charge history", "Custom charge alert thresholds",
            "Unlimited Power Nap streak freezes", "Zero ads, forever", "badge", "badges",
            "Time", "Charge", "day in a row", "days in a row", "Unlock 90 days of history with Pro",
            "Daily average of %lld%% in range", "Waiting for your first battery reading.",
            "Volt averages each day’s share of readings between 20% and 80% charge. Days without readings are skipped.",
        ]
        for key in moods + tips + controls {
            #expect(strings[key] != nil, "Missing runtime key \(key)")
        }
        let price = try #require(strings["Unlock Pro for %@"])
        #expect(String(format: price, "4,99 €").contains("4,99 €"))
        let low = try #require(strings["Low alert at %lld%%"])
        #expect(String(format: low, Int64(15)).contains("15 %"))
        let daily = try #require(strings["Daily average of %lld%% in range"])
        #expect(String(format: daily, Int64(100)).contains("100 %"))
    }

    @Test func widgetAndNotificationFormatsAreLocalized() throws {
        let widget = try german("Shared/LiveActivity/Charging")
        for key in ["Your battery buddy at a glance.", "%lld%%", "Charging to 80%…",
                    "Charging to full…", "≈%lld min to 80%%", "≈%lld min to full",
                    "Full. You can unplug 💚"] {
            #expect(widget[key] != nil, "Missing widget key \(key)")
        }
        let app = try german("Voltsy/Resources/Localizable")
        let alert = try #require(app["I'm at %lld%%. Time to unplug? ✨"])
        #expect(String(format: alert, Int64(80)).contains("80 %"))
        #expect(app["I'm fading… %lld%% and dropping. Got a charger? 🔌"] != nil)
        #expect(app["Phew, I'm getting toasty. Give me a breather? 🥵"] != nil)
        #expect(app["Keep our %lld-day streak going. Check in with Volt today! 🔥"] != nil)
        let recurring = try #require(app["Keep your streak going. Check in with Volt today! 🔥"])
        #expect(!recurring.contains("%"))
    }
}
