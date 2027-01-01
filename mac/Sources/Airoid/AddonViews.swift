// The pages of the Photos, Phone files and Clipboard history add-ons.
import AiroidCore
import SwiftUI

struct PhotosView: View {
    let model: Model
    @State private var chosen: Set<String>?  // nil: a click saves at once

    var body: some View {
        let browse = model.state.browse
        Page("Photos") {
            if let chosen, !chosen.isEmpty {
                Button("Save \(chosen.count)") {
                    model.save(browse.photos.filter { chosen.contains($0.id) })
                    self.chosen = nil
                }
                .buttonStyle(PillStyle(go: true))
            }
            Button(chosen == nil ? "Select" : "Cancel") { chosen = chosen == nil ? [] : nil }
                .buttonStyle(PillStyle()).disabled(browse.photos.isEmpty)
            Button("Refresh") { model.loadPhotos() }.buttonStyle(PillStyle()).disabled(!model.state.connected)
        } content: {
            if browse.photos.isEmpty {
                Hint(!model.state.connected ? "Connect your phone to see its pictures."
                     : browse.photosAllowed == false ? "On your phone, open Airoid\u{2019}s menu and turn on Photos."
                     : browse.photosAllowed == nil ? "Asking your phone\u{2026}" : "No pictures.")
            } else {
                Text(chosen == nil ? "Click a picture to save it to Downloads." : "Click the pictures to save.").font(.system(size: 11)).foregroundStyle(Color.muted)
                    .padding(.horizontal, 24)
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 4)], spacing: 4) {
                        ForEach(browse.photos) { photo in
                            Button {
                                if chosen == nil { model.save([photo]) }
                                else if chosen?.remove(photo.id) == nil { chosen?.insert(photo.id) }
                            } label: {
                                Color.raised.aspectRatio(1, contentMode: .fit)
                                    .overlay {
                                        if let thumb = photo.thumb, let image = NSImage(data: thumb) {
                                            Image(nsImage: image).resizable().scaledToFill()
                                        }
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                    .overlay {
                                        if chosen?.contains(photo.id) == true {
                                            RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accent, lineWidth: 3)
                                        }
                                    }
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(PressStyle()).help("Save \(photo.name)").accessibilityLabel("Save \(photo.name)")
                        }
                    }
                    .padding(.horizontal, 24)
                    if browse.morePhotos {
                        Button("Older pictures") { model.loadPhotos(offset: browse.photos.count) }
                            .buttonStyle(PillStyle()).padding(12)
                    }
                }
                .scrollIndicators(.never)
            }
        }
        .onAppear { model.loadPhotos() }
        .onChange(of: model.state.connected) { model.loadPhotos() }
    }
}

struct PhoneFilesView: View {
    let model: Model

    var body: some View {
        let browse = model.state.browse
        Page(browse.folder.isEmpty ? "Phone files" : (browse.folder as NSString).lastPathComponent) {
            if !browse.folder.isEmpty {
                Button("Up") { model.openFolder((browse.folder as NSString).deletingLastPathComponent) }.buttonStyle(PillStyle())
            }
        } content: {
            if !model.state.connected { Hint("Connect your phone to browse it.") }
            else if browse.filesAllowed == false { Hint("On your phone, open Airoid\u{2019}s menu and turn on Phone storage.") }
            else {
                Rows(empty: browse.entries.isEmpty ? (browse.filesAllowed == nil ? "Asking your phone\u{2026}" : "Empty folder.") : nil) {
                    ForEach(browse.entries, id: \.self) { row($0) }
                }
            }
        }
        .onAppear { model.openFolder(browse.folder) }
        .onChange(of: model.state.connected) { model.openFolder("") }
    }

    private func row(_ entry: Server.Entry) -> some View {
        let folder = model.state.browse.folder
        let path = folder.isEmpty ? entry.name : folder + "/" + entry.name
        return Button { entry.dir ? model.openFolder(path) : model.saveFile(path) } label: {
            HStack(spacing: 10) {
                Image(systemName: entry.dir ? "folder.fill" : "doc").foregroundStyle(Color.accent).frame(width: 20)
                Text(entry.name).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                Spacer()
                if !entry.dir {
                    Text(ByteCountFormatter.string(fromByteCount: entry.size, countStyle: .file))
                        .font(.system(size: 11)).foregroundStyle(Color.muted)
                    Image(systemName: "arrow.down.circle").foregroundStyle(Color.muted)
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 7).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .help(entry.dir ? "Open" : "Save to Downloads")
    }
}

struct ClipboardView: View {
    let model: Model

    var body: some View {
        let shown = model.clips.filter(\.pinned) + model.clips.filter { !$0.pinned }
        Page("Clipboard") {
            Button("Clear") { model.clearClips() }.buttonStyle(PillStyle()).disabled(model.clips.allSatisfy(\.pinned))
        } content: {
            Rows(empty: shown.isEmpty ? "Text you copy from now on is listed here." : nil) {
                ForEach(shown, id: \.text) { clip in
                    HStack(spacing: 8) {
                        Button { model.copy(clip.text) } label: {
                            Text(clip.text.prefix(300)).font(.system(size: 12)).lineLimit(3)
                                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle()).help("Copy")
                        CircleButton(symbol: clip.pinned ? "pin.fill" : "pin", label: clip.pinned ? "Unpin" : "Pin") { model.pin(clip) }
                        CircleButton(symbol: "paperplane", label: "Send to phone") { model.sendClip(clip.text) }
                            .disabled(!model.state.connected)
                    }
                    .padding(8)
                }
            }
        }
    }
}

private struct Hint: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).foregroundStyle(Color.muted).padding(.horizontal, 24)
        Spacer()
    }
}
