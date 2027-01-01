import Foundation
import Testing
@testable import AiroidCore

@Test func historyKeepsPinsAndTheLatest() {
    var clips = [Server.Clip(text: "kept", pinned: true)]
    for i in 1...60 { clips = Server.history(clips, adding: "\(i)") }
    clips = Server.history(clips, adding: "59")
    #expect(clips.first?.text == "59")
    #expect(clips.count == 51)
    #expect(clips.contains { $0.text == "kept" && $0.pinned })
    #expect(!clips.contains { $0.text == "1" })
}

@Test func playingIsReadOnlyWhenThereIsSomething() {
    #expect(Server.Media([:]) == nil)
    let media = Server.Media(["title": "Song", "playing": "1", "art": "aGk="])
    #expect(media?.playing == true && media?.art == Data("hi".utf8) && media?.artist == "")
}

@Test func whatThePhoneListsIsReadInParts() {
    var browse = Server.Browse()
    browse.take(photos: ["first": "1", "more": "1", "list": #"[{"id":"7","name":"a.jpg"}]"#])
    browse.take(photos: ["list": #"[{"id":"6","name":"b.jpg"}]"#])
    #expect(browse.photos.map(\.id) == ["7", "6"])
    #expect(!browse.morePhotos)
    browse.take(folder: ["path": "DCIM", "list": #"[{"name":"Camera","dir":true,"size":0}]"#])
    #expect(browse.entries.map(\.name) == ["Camera"])
    browse.take(folder: ["denied": "1"])
    #expect(browse.filesAllowed == false && browse.entries.isEmpty)
}
