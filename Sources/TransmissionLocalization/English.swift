/// English is the source language: a UI key is its own English text, so ordinary strings
/// need no entry here.
///
/// The exceptions are keys with a context suffix. They keep apart strings that read the same
/// in English but need different translations elsewhere; this table removes the suffix.
let englishStrings: [String: String] = [
    "Add (button)": "Add",
    "Add (labels)": "Add",
    "Apply (rules)": "Apply",
    "Download (action)": "Download",
    "Download limit (rule)": "Download limit",
    "Error (filter)": "Error",
    "Open (port)": "Open",
    "Remove (labels)": "Remove",
    "Start (time)": "Start",
    "Upload limit (rule)": "Upload limit",
]

let englishPack = LanguagePack(
    title: "English", localeIdentifier: "en_US", languageCodes: ["en"],
    strings: englishStrings
)
