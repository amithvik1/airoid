// Features that stay out of the way until switched on in Settings.
enum Addon: String, CaseIterable {
    case photos, phoneFiles, clipboardHistory, autoClipboard, media, phoneControls, usb, camera, ring, earbuds, google, whatsapp

    var key: String { "addon." + rawValue }
    var title: String {
        switch self {
        case .photos: "Photos"
        case .phoneFiles: "Phone files"
        case .clipboardHistory: "Clipboard history"
        case .autoClipboard: "Automatic clipboard to phone"
        case .media: "Media remote"
        case .phoneControls: "Phone controls"
        case .usb: "Connect over USB"
        case .camera: "Camera and sound"
        case .ring: "Quick ring"
        case .earbuds: "Earbud switching"
        case .google: "Google Messages"
        case .whatsapp: "WhatsApp"
        }
    }
    var detail: String {
        switch self {
        case .photos: "Browse the phone\u{2019}s pictures and save them here. Also switch on Photos on the phone."
        case .phoneFiles: "Browse the phone\u{2019}s storage. Also switch on Phone storage on the phone."
        case .clipboardHistory: "What you copied lately, with pins. Option-Command-V lists it anywhere. Passwords marked hidden are skipped."
        case .autoClipboard: "Text you copy on the Mac is on the phone too. Phone to Mac still takes a tap."
        case .media: "Play, pause and skip what the phone is playing, from Home. Needs Notification access on the phone."
        case .phoneControls: "Do Not Disturb and wallpaper from the sidebar. Also switch on the same on the phone."
        case .usb: "Keeps working over a USB cable when there is no shared Wi-Fi. Needs USB debugging."
        case .camera: "Show the phone\u{2019}s camera in a window, or hear its microphone or sound here. Needs debugging."
        case .ring: "A small button floating over other windows: drop files on it, click it for actions."
        case .earbuds: "Connect your earbuds to this Mac, or let them go back to the phone."
        case .google: "Its web app, as a tab in Messages."
        case .whatsapp: "Its web app, as a tab in Messages."
        }
    }
}
