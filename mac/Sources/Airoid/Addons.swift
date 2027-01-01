// Features that stay out of the way until switched on in Settings.
enum Addon: String, CaseIterable {
    case photos, phoneFiles, clipboardHistory, autoClipboard, google, whatsapp

    var key: String { "addon." + rawValue }
    var title: String {
        switch self {
        case .photos: "Photos"
        case .phoneFiles: "Phone files"
        case .clipboardHistory: "Clipboard history"
        case .autoClipboard: "Automatic clipboard to phone"
        case .google: "Google Messages"
        case .whatsapp: "WhatsApp"
        }
    }
    var detail: String {
        switch self {
        case .photos: "Browse the phone\u{2019}s pictures and save them here. Also switch on Photos on the phone."
        case .phoneFiles: "Browse the phone\u{2019}s storage. Also switch on Phone storage on the phone."
        case .clipboardHistory: "What you copied lately, with pins. Text only; passwords marked hidden are skipped."
        case .autoClipboard: "Text you copy on the Mac is on the phone too. Phone to Mac still takes a tap."
        case .google: "Its web app, as a tab in Messages."
        case .whatsapp: "Its web app, as a tab in Messages."
        }
    }
}
