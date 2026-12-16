import Foundation
import AppKit
import CoreText

/// Bundled fonts registered into the process-local font space at app launch.
/// We don't install fonts on the user's system — these live in
/// `mdv.app/Contents/Resources/` and disappear when the app exits.
enum FontRegistration {
    /// PostScript file names (without extension) of the bundled font weights.
    /// Alegreya: six weights for the Sevilla reading theme.
    /// OpenDyslexic: four weights for the Dyslexia themes — the FOSS face
    /// purpose-built for dyslexic readability (weighted glyph bottoms).
    /// Besley: six weights for the Solarium reading themes — Owen Earl's
    /// slab-serif revival (Indestructible Type, OFL), tuned for sustained
    /// screen reading.
    private static let alegreyaFonts = [
        "Alegreya-Regular",
        "Alegreya-Italic",
        "Alegreya-Medium",
        "Alegreya-Bold",
        "Alegreya-BoldItalic",
        "Alegreya-ExtraBold",
    ]

    private static let openDyslexicFonts = [
        "OpenDyslexic-Regular",
        "OpenDyslexic-Italic",
        "OpenDyslexic-Bold",
        "OpenDyslexic-Bold-Italic",
    ]

    private static let besleyFonts = [
        "Besley-Regular",
        "Besley-Italic",
        "Besley-SemiBold",
        "Besley-SemiBoldItalic",
        "Besley-Bold",
        "Besley-BoldItalic",
    ]

    private static let allFonts = alegreyaFonts + openDyslexicFonts + besleyFonts
    private static let lock = NSLock()
    private static var registered: Set<String> = []

    private static func registerFonts(_ names: [String]) {
        var urls: [CFURL] = []
        var toMark: [String] = []
        lock.lock()
        for name in names where !registered.contains(name) {
            if let url = Bundle.main.url(forResource: name, withExtension: "otf") {
                urls.append(url as CFURL)
                toMark.append(name)
            } else {
                NSLog("[mdv] missing bundled font: \(name).otf")
            }
        }
        for name in toMark { registered.insert(name) }
        lock.unlock()

        guard !urls.isEmpty else { return }
        for url in urls {
            var error: Unmanaged<CFError>?
            let ok = CTFontManagerRegisterFontsForURL(url, .process, &error)
            if !ok, let e = error?.takeRetainedValue() {
                NSLog("[mdv] register font: \(e)")
            }
        }
    }

    /// Synchronously ensures bundled fonts required by `themeID` are registered
    /// before that theme renders. No-op for SF Pro themes.
    static func ensureRegistered(forThemeID themeID: String) {
        switch themeID {
        case "sevilla":
            registerFonts(alegreyaFonts)
        case "solarium-daylight", "solarium-moonlight":
            registerFonts(besleyFonts)
        case "standard-erin-light", "standard-erin-dark":
            registerFonts(openDyslexicFonts)
        default:
            break
        }
    }

    static func registerBundledFonts() {
        // Resolve whether the commercial Dyslexie family is installed using a
        // targeted CoreText descriptor lookup instead of enumerating every font
        // family on the system via `NSFontManager.shared.availableFontFamilies`.
        for candidate in ["Dyslexie", "Dyslexie LT", "Dyslexie Regular"] {
            let desc = CTFontDescriptorCreateWithAttributes(
                [kCTFontFamilyNameAttribute: candidate] as CFDictionary
            )
            if CTFontDescriptorCreateMatchingFontDescriptor(desc, nil) != nil {
                dyslexiaBodyFamily = candidate
                break
            }
        }

        // Only register the active theme's bundled font synchronously at launch;
        // register the remaining bundled faces asynchronously so startup isn't
        // blocked registering 16 OTF files when the active theme uses SF Pro.
        let storedThemeID = UserDefaults.standard.string(forKey: "mdv_theme_id") ?? MDVTheme.default.id
        ensureRegistered(forThemeID: storedThemeID)

        DispatchQueue.global(qos: .userInitiated).async {
            registerFonts(allFonts)
        }
    }

    /// Family name to use for the Standard Erin themes' body text. Prefers
    /// Dyslexie (Christian Boer's commercial face) when the user has it
    /// installed system-wide via Font Book; falls back to bundled OpenDyslexic.
    /// Both faces share the weighted-bottom design and have effectively the
    /// same measure and cap height, so the rest of the theme works for either.
    /// Set in `registerBundledFonts()` — App.init calls that before any
    /// MDVTheme accesses this, so by the time the theme constructs the value
    /// is final.
    static private(set) var dyslexiaBodyFamily: String = "OpenDyslexic"

    /// Whether the resolved family is the user's system-installed Dyslexie
    /// rather than the bundled OpenDyslexic. Surfaced for menu help text.
    static var dyslexiaUsingDyslexie: Bool {
        dyslexiaBodyFamily != "OpenDyslexic"
    }
}
