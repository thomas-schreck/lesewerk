import Foundation

/// User-facing texts are English literals; this table holds the German
/// translations. `LocalizationTests` checks that every L(...) call in the
/// sources has one and that none is unused.
public func L(_ key: String, _ args: CVarArg...) -> String {
    let format = isGerman ? (german[key] ?? key) : key
    return args.isEmpty ? format : String(format: format, arguments: args)
}

public let germanTranslations: [String: String] = german

private let isGerman: Bool = {
    let override = ProcessInfo.processInfo.environment["LESEWERK_LANG"]
    return (override ?? Locale.preferredLanguages.first ?? "en").hasPrefix("de")
}()

private let german: [String: String] = [
    "Search": "Suchen",
    "No matches": "Keine Treffer",
    "%ld of %ld": "%ld von %ld",
    "Loading…": "Wird geladen …",
    "The file is too large to show (%@, at most %@).": "Die Datei ist zu groß für die Anzeige (%@, höchstens %@).",
    "Image not loaded: %@": "Bild nicht geladen: %@",
    "Link blocked: %@": "Link blockiert: %@",
    "Note": "Hinweis",
    "Tip": "Tipp",
    "Important": "Wichtig",
    "Warning": "Warnung",
    "Caution": "Vorsicht",
    "No headings": "Keine Überschriften",
    "Bigger": "Größer",
    "Check for Updates…": "Nach Updates suchen …",
    "About lesewerk": "Über lesewerk",
    "build %@": "Build %@",
    "Markdown viewer for macOS with dark mode and Vim keys.": "Markdown-Betrachter für macOS mit Dark Mode und Vim-Tasten.",
    "Released under the MIT License.": "Veröffentlicht unter der MIT-Lizenz.",
    "Includes swift-markdownkit (Apache-2.0), SwiftMath, beautiful-mermaid-swift and Sparkle (MIT) and elk-swift (EPL-2.0).":
        "Enthält swift-markdownkit (Apache-2.0), SwiftMath, beautiful-mermaid-swift und Sparkle (MIT) sowie elk-swift (EPL-2.0).",
    "Third-Party Notices": "Hinweise zu Drittanbieter-Software",
    "Smaller": "Kleiner",
    "Actual Size": "Originalgröße",
    "The diagram is empty.": "Das Diagramm ist leer.",
    "The diagram could not be drawn: %@": "Das Diagramm konnte nicht gezeichnet werden: %@",
    "The diagram is too large to draw.": "Das Diagramm ist zu groß zum Zeichnen.",
    "Too many large diagrams are open to draw this one.": "Es sind zu viele große Diagramme offen, um dieses zu zeichnen.",
    "This part is too large to show formatted. Its text follows.":
        "Dieser Teil ist zu groß für die formatierte Anzeige. Sein Text folgt.",
    "Remote image not loaded: %@": "Bild aus dem Netz nicht geladen: %@",
    "This document has images from the web. Loading them tells their servers that you opened it.":
        "Dieses Dokument enthält Bilder aus dem Netz. Wer sie lädt, verrät deren Servern, dass das Dokument geöffnet wurde.",
    "Load Images": "Bilder laden",
    "Image not shown in the preview: %@": "Bild in der Vorschau nicht gezeigt: %@",
    "The file could not be read.": "Die Datei ließ sich nicht lesen.",
    "Only https addresses on the internet are loaded.": "Geladen werden nur https-Adressen im Internet.",
    "The image could not be downloaded.": "Das Bild ließ sich nicht herunterladen.",
    "lesewerk may read the images and Markdown files in this folder and its subfolders.":
        "lesewerk darf die Bilder und Markdown-Dateien in diesem Ordner und seinen Unterordnern lesen.",
    "Allow": "Freigeben",
    "Allow Folder…": "Ordner freigeben …",
    "Not now": "Jetzt nicht",
    "Open this link?": "Diesen Link öffnen?",
    "The link shows “%@” but leads to %@.": "Der Link zeigt „%@“, führt aber zu %@.",
    "Cancel": "Abbrechen",
    "Open Link": "Link öffnen",
    "Remove Folder Access": "Ordner-Freigaben entfernen",
    "This document shows images from “%@”.": "Dieses Dokument zeigt Bilder aus „%@“.",
    "Not a file.": "Keine Datei.",
    "The image is too large.": "Das Bild ist zu groß.",
    "Only PNG, JPEG and GIF images are shown.": "Nur PNG-, JPEG- und GIF-Bilder werden gezeigt.",
    "The image could not be read.": "Das Bild konnte nicht gelesen werden.",
    "The image decoder stopped.": "Der Bilddecoder hat abgebrochen.",
]
