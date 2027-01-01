import Foundation
import Network

/// TLS WebSocket server the phone connects to, advertised as `_openlinkmac._tcp`.
public final class Server: @unchecked Sendable {  // all state lives on `queue`
    public struct State: Sendable {
        public var connected = false
        public var pairingCode: String?  // what the QR code holds, while waiting to pair
        public var phoneName = "Phone"   // the model, as the connected phone calls itself; adb knows it by this
        public var label = ""            // the name its owner sees
        public var battery: Int?
        public var charging = false
        public var title: String { label.isEmpty ? phoneName : label }
        public var port: UInt16 = 0
        public var error: String?
        public var call: Call?           // what the popup shows
        public var contacts: [Contact] = []
        public var recents: [Recent] = []  // newest first
        public var transfers: [Transfer] = []  // newest first
        public var dialProblem: String?
        public var conversations: [Conversation] = []  // the phone's texts, latest first
        public var textsAllowed: Bool?  // nil until the phone has answered
        public var canText = false  // the phone will send texts typed here
        public var quiet = false    // the phone is on Do Not Disturb
        public var ringing = false  // the Mac asked the phone to ring, and it still is
        public var browse = Browse()  // the Photos and Phone files add-ons
        public var media: Media?
        public var mediaDenied = false
        public var apps: [PhoneApp] = []  // what the phone can open, by name
        public init() {}
    }

    public struct Call: Sendable, Equatable {
        public var name: String
        public var number: String
        public var answered: Date?       // nil while ringing
        public var outgoing = false      // dialled from this Mac
    }

    private let queue = DispatchQueue(label: "airoid.server")
    private let identity: Identity
    private let onChange: @Sendable (State) -> Void
    private let onClipboard: @Sendable (String, Bool) -> Void  // text the phone's user sent over; true: a password
    private let onImage: @Sendable (URL) -> Void         // a picture copied on the phone
    private let onLink: @Sendable (URL) -> Void          // "Open on Mac"
    private var pairing: Pairing
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private var phone: NWConnection?
    private var phoneName = "Phone"
    private var error: String?
    private var call: Call?
    private var answeredHere = false
    private var contacts: [Contact] = []
    private var rows: [(name: String, number: String)] = []  // the phone's list, as sent
    private var names: [String: String] = [:]  // by `numberKey`
    private var recents: [Recent] = []
    private var current: Recent?  // the call to add to `recents` once it ends
    private let recentsFile: URL
    private let downloads: URL
    private lazy var files = FileShare(folder: downloads, queue: queue, send: { [weak self] message, done in
        guard let self, let phone = self.phone else { return false }
        self.send(message, on: phone, done: done)
        return true
    }, changed: { [weak self] in self?.publish() }, clipped: { [weak self] in self?.onImage($0) })
    private var dialProblem: String?
    private var texts: [Sms] = []
    private var textsAllowed: Bool?
    private var apps: [PhoneApp] = []
    private var canText = false
    private var browse = Browse()
    private var media: Media?
    private var mediaDenied = false
    private var phoneQuiet = false
    private var ringing = false
    private var dialling: UUID?  // a dial the phone has not confirmed yet
    private let addressFile: URL  // the phone's last IP address
    private var waiting: DispatchSourceTimer?
    private var advertise = true

    public struct Note: Sendable, Identifiable {
        public var id: String { key.isEmpty ? app + title + text : key }
        public var app: String, title: String, text: String
        public var key: String  // what the phone calls it, to reply or clear
        public var canReply: Bool
        public init(app: String, title: String, text: String, key: String, canReply: Bool) {
            (self.app, self.title, self.text, self.key, self.canReply) = (app, title, text, key, canReply)
        }
    }

    public struct PhoneApp: Sendable, Identifiable, Decodable {
        public var id: String, name: String  // the id is Android's package name
        public var icon: Data?               // PNG
    }

    private let onNotification: @Sendable (Note) -> Void
    private var label = ""
    private var battery: Int?
    private var charging = false
    private let power: @Sendable () -> [String: String]?
    private let onVideo: @Sendable (Data?) -> Void  // the phone's screen; nil when it stops
    private var sentPower: [String: String]?  // what this phone was last told

    public init(folder: URL, downloads: URL = .downloadsDirectory,
                power: @escaping @Sendable () -> [String: String]? = { macPower() },
                onClipboard: @escaping @Sendable (String, Bool) -> Void = { _, _ in },
                onImage: @escaping @Sendable (URL) -> Void = { _ in },
                onLink: @escaping @Sendable (URL) -> Void = { _ in },
                onNotification: @escaping @Sendable (Note) -> Void = { _ in },
                onVideo: @escaping @Sendable (Data?) -> Void = { _ in },
                onChange: @escaping @Sendable (State) -> Void) throws {
        self.power = power
        self.onVideo = onVideo
        self.onClipboard = onClipboard
        self.onImage = onImage
        self.onLink = onLink
        self.onNotification = onNotification
        self.downloads = downloads
        identity = try Identity.loadOrCreate(in: folder)
        pairing = Pairing(folder: folder)
        addressFile = folder.appending(path: "phone-address.txt")
        recentsFile = folder.appending(path: "recents.json")
        recents = (try? JSONDecoder().decode([Recent].self, from: Data(contentsOf: recentsFile))) ?? []
        self.onChange = onChange
    }

    /// A fixed `port` lets the phone come back after a restart without finding the Mac again.
    public func start(advertise: Bool = true, port: UInt16 = 0) throws {
        self.advertise = advertise
        let tls = NWProtocolTLS.Options()
        let options = tls.securityProtocolOptions
        sec_protocol_options_set_min_tls_protocol_version(options, .TLSv12)
        sec_protocol_options_set_local_identity(options, sec_identity_create(identity.identity)!)
        sec_protocol_options_set_peer_authentication_required(options, true)
        // Any certificate passes the handshake, which proves the phone holds its key.
        // Whether that key is welcome is decided by `Pairing` once it says hello.
        sec_protocol_options_set_verify_block(options, { _, _, done in done(true) }, queue)

        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 15
        let parameters = NWParameters(tls: tls, tcp: tcp)
        let socket = NWProtocolWebSocket.Options()
        socket.autoReplyPing = true
        socket.maximumMessageSize = 2 * 1024 * 1024  // a whole picture of the phone's screen
        parameters.defaultProtocolStack.applicationProtocols.insert(socket, at: 0)

        parameters.allowLocalEndpointReuse = true
        let listener = try NWListener(using: parameters, on: port == 0 ? .any : NWEndpoint.Port(rawValue: port)!)
        if advertise { listener.service = NWListener.Service(type: "_openlinkmac._tcp") }
        listener.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            if case .failed(let error) = state {
                // Another program has the port: any other will do, the phone finds it by name.
                if port != 0 {
                    self.listener?.cancel()
                    if (try? self.start(advertise: advertise)) != nil { return }
                }
                self.error = error.localizedDescription
            }
            self.publish()
        }
        listener.newConnectionHandler = { [weak self] in self?.accept($0) }
        self.listener = listener
        listener.start(queue: queue)

        if waiting != nil { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 1, repeating: 3)
        timer.setEventHandler { [weak self] in
            self?.nudge()
            self?.sendPower()
        }
        timer.resume()
        waiting = timer
    }

    /// Announces the Mac again and calls out to the phone.
    public func search() {
        queue.async {
            if self.advertise, let listener = self.listener {
                listener.service = nil
                listener.service = NWListener.Service(type: "_openlinkmac._tcp")
            }
            self.nudge()
        }
    }

    /// Some Wi-Fi networks lose the phone's broadcasts, so it cannot find the Mac until the Mac
    /// has sent it something. One byte to a port nothing listens on is enough.
    private func nudge() {
        guard phone == nil, let host = try? String(contentsOf: addressFile, encoding: .utf8) else { return }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: 9, using: .udp)
        connection.start(queue: queue)
        connection.send(content: Data([0]), completion: .contentProcessed { _ in connection.cancel() })
    }

    /// Tells the phone the Mac's charge when it connects, and again when it changes.
    private func sendPower() {
        guard let phone, let now = power(), now != sentPower else { return }
        sentPower = now
        send(now, on: phone)
    }

    public func stop() {
        queue.sync {
            waiting?.cancel()
            listener?.cancel()
            connections.values.forEach { $0.cancel() }
        }
    }

    public func pairNewPhone() {
        queue.async {
            self.pairing.forget()
            (self.recents, self.current, self.call, self.dialling) = ([], nil, nil, nil)
            self.answeredHere = false
            self.saveRecents()
            self.rows = []
            self.texts = []
            self.textsAllowed = nil
            self.apps = []
            self.canText = false
            self.browse = Browse()
            self.media = nil
            self.mediaDenied = false
            self.phoneQuiet = false
            self.setContacts()
            try? FileManager.default.removeItem(at: self.addressFile)
            self.phone?.cancel()
            self.publish()
        }
    }

    public func answer() {
        queue.async {
            guard self.call != nil, let phone = self.phone else { return }
            self.answeredHere = true
            self.send(["type": "answer"], on: phone)
        }
    }

    /// Has the phone place a call; its sound comes to the Mac.
    public func dial(_ number: String, name: String = "") {
        queue.async {
            guard self.call == nil, !number.isEmpty, let phone = self.phone else { return }
            if let problem = Self.numberProblem(number) {
                self.dialProblem = problem
                return self.publish()
            }
            let id = UUID()
            self.dialling = id
            self.dialProblem = nil
            self.answeredHere = true
            self.call = Call(name: name, number: number, outgoing: true)
            self.current = Recent(name: name, number: number, kind: .outgoing)
            self.send(["type": "dial", "number": number], on: phone)
            self.publish()
            // A dial the phone never confirms must not claim the sound of a later call.
            self.queue.asyncAfter(deadline: .now() + 15) {
                if self.dialling == id { self.dialFailed() }
            }
        }
    }

    /// Whether the phone should mute its own microphone, because the Mac's is in use.
    public func mutePhone(_ on: Bool) {
        queue.async {
            if let phone = self.phone { self.send(["type": "mute", "on": on ? "1" : "0"], on: phone) }
        }
    }

    /// Presses a key during a call, for menus that ask for one.
    public func tone(_ digit: String) {
        queue.async {
            if let phone = self.phone { self.send(["type": "dtmf", "digit": digit], on: phone) }
        }
    }

    /// Answers a phone notification, with what was typed on the Mac.
    public func reply(to key: String, text: String) {
        queue.async {
            if let phone = self.phone { self.send(["type": "notification-reply", "key": key, "text": text], on: phone) }
            else { self.onNotification(Note(app: "Airoid", title: "Reply not sent", text: text, key: "", canReply: false)) }
        }
    }

    public func dismiss(_ key: String) {
        queue.async {
            if let phone = self.phone { self.send(["type": "notification-clear", "key": key], on: phone) }
        }
    }

    /// `quiet`: sent by the automatic sync, so the phone does not announce it.
    /// `sensitive`: a password, which the phone must not show or keep in its keyboard's history.
    public func sendClipboard(_ text: String, quiet: Bool = false, sensitive: Bool = false) {
        var message = ["type": "clipboard", "text": text]
        if quiet { message["quiet"] = "1" }
        if sensitive { message["sensitive"] = "1" }
        ask(message)
    }

    /// Offers to open a web address on the phone.
    public func openOnPhone(_ url: URL) { ask(["type": "open", "url": url.absoluteString]) }
    public func requestPhotos(offset: Int = 0) { ask(["type": "photos", "offset": String(offset)]) }
    public func fetchPhoto(_ id: String) { ask(["type": "photo-get", "id": id]) }
    public func requestFolder(_ path: String) { ask(["type": "dir", "path": path]) }
    public func fetchFile(_ path: String) { ask(["type": "file-get", "path": path]) }

    /// `action`: nothing to only look, "toggle", "next" or "previous".
    public func media(_ action: String = "") { ask(["type": "media", "do": action]) }
    public func setQuiet(_ on: Bool) { ask(["type": "set-dnd", "on": on ? "1" : "0"]) }
    /// Makes the phone ring out loud, to find it, or stops that.
    public func ring(_ on: Bool) {
        queue.async {
            guard let phone = self.phone else { return }
            self.ringing = on
            self.send(["type": "ring", "on": on ? "1" : "0"], on: phone)
            self.publish()
        }
    }
    public func hold(_ on: Bool) { ask(["type": "hold", "on": on ? "1" : "0"]) }

    private func ask(_ message: [String: String]) {
        queue.async {
            if let phone = self.phone { self.send(message, on: phone) }
        }
    }

    public func clearRecents() {
        queue.async {
            self.recents = []
            self.saveRecents()
            self.publish()
        }
    }

    private func finishCall() {
        guard var done = current else { return }
        current = nil
        if done.name.isEmpty { done.name = name(of: done.number) }
        recents = Array(([done] + recents).prefix(200))
        saveRecents()
    }

    private func saveRecents() {
        try? JSONEncoder().encode(recents).write(to: recentsFile, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: recentsFile.path)
    }

    private func name(of number: String) -> String { names[Self.numberKey(number)] ?? "" }

    /// Sends files to the phone's Downloads.
    /// `use`: what the phone does with it besides saving: "clip" or "wall".
    public func send(files urls: [URL], use: String = "") {
        queue.async { self.files.send(urls, use: use) }
    }

    public func clearTransfers() {
        queue.async { self.files.clear() }
    }

    /// Asks the phone to show its screen here, or to stop.
    public func mirrorScreen(_ on: Bool) {
        queue.async {
            if let phone = self.phone { self.send(["type": on ? "mirror-start" : "mirror-stop"], on: phone) }
        }
    }

    public func requestApps() {
        queue.async {
            if let phone = self.phone { self.send(["type": "apps"], on: phone) }
        }
    }

    public func requestMessages() {
        queue.async {
            if let phone = self.phone { self.send(["type": "sms"], on: phone) }
        }
    }

    /// Has the phone send a text. The phone checks the number and that its owner allows it.
    public func sendText(_ text: String, to number: String) {
        queue.async {
            if let phone = self.phone { self.send(["type": "sms-send", "to": number, "text": text], on: phone) }
        }
    }

    public func requestContacts() {
        queue.async {
            if let phone = self.phone { self.send(["type": "contacts"], on: phone) }
        }
    }

    private func dialFailed() {
        dialling = nil
        answeredHere = false
        call = nil
        current = nil
        dialProblem = "The phone could not place the call. Open Airoid on it and allow calls."
        publish()
    }

    /// Declines a ringing call or hangs up.
    public func end() {
        queue.async {
            if let phone = self.phone { self.send(["type": "end"], on: phone) }
        }
    }

    private func handle(_ message: [String: String]) {
        if message["type"] == "contacts" { return add(contacts: message) }
        if message["type"] == "mirror-end" { return onVideo(nil) }
        if message["type"] == "sms" { return add(texts: message) }
        if message["type"] == "apps" { return add(apps: message) }
        if message["type"] == "photos" { browse.take(photos: message); return publish() }
        if message["type"] == "dir" { browse.take(folder: message); return publish() }
        if message["type"] == "media" {
            let (new, denied) = (Media(message), message["denied"] != nil)
            // Asked for every couple of seconds: only a change is news.
            if new != media || denied != mediaDenied {
                (media, mediaDenied) = (new, denied)
                publish()
            }
            return
        }
        if message["type"] == "ring" {  // it stopped there, or could not start
            ringing = message["on"] == "1"
            return publish()
        }
        if message["type"] == "open" {
            // Only web addresses: the phone must not be able to open anything else here.
            if let url = URL(string: message["url"] ?? ""), ["http", "https"].contains(url.scheme) { onLink(url) }
            return
        }
        if message["type"] == "clipboard" {
            if let text = message["text"], !text.isEmpty { onClipboard(text, message["sensitive"] == "1") }
            return
        }
        if message["type"] == "notification" {
            let title = message["title"] ?? "", text = message["text"] ?? ""
            if !title.isEmpty || !text.isEmpty {
                onNotification(Note(app: message["app"] ?? "", title: title, text: text,
                                    key: message["key"] ?? "", canReply: message["reply"] == "1"))
            }
            return
        }
        if message["type"] == "phone" {
            label = String((message["label"] ?? "").prefix(60))
            battery = message["battery"].flatMap(Int.init).map { min(max($0, 0), 100) }
            charging = message["charging"] == "1"
            phoneQuiet = message["dnd"] == "1"
            return publish()
        }
        if message["type"] == "chunk" || message["type"]?.hasPrefix("file") == true { return files.handle(message) }
        guard message["type"] == "call" else { return }
        if dialling != nil {
            if message["state"] == "idle", message["failed"] != nil { return dialFailed() }
            // The "idle" left over from the last call says nothing about this dial.
            if message["state"] == "idle" { return }
            dialling = nil
        }
        let new = Call(name: String((message["name"] ?? "").prefix(100)),
                       number: String((message["number"] ?? "").prefix(40)))
        switch message["state"] {
        case "ringing":
            // Call waiting: the banner, the sound and the mute stay with the call in progress.
            if call?.answered != nil { return }
            if call == nil { answeredHere = false }  // left over if the phone dropped off during a call
            call = new
            // The number can arrive in a second report.
            if current == nil { current = Recent(name: new.name, number: new.number, kind: .missed) }
            if !new.number.isEmpty { current?.name = new.name; current?.number = new.number }
        case "active" where answeredHere:  // a call answered on the phone stays on the phone
            var active = call ?? new
            active.answered = active.answered ?? Date()
            call = active
            if current?.kind == .missed { current?.kind = .incoming }
        case "active":
            call = nil
            if current?.kind == .missed { current?.kind = .incoming }
        default:
            finishCall()
            call = nil
            answeredHere = false
        }
        publish()
    }

    /// The list comes in parts, one "name<tab>number" a line.
    private func add(contacts message: [String: String]) {
        if message["first"] != nil { rows = [] }
        for line in (message["list"] ?? "").split(separator: "\n") where rows.count < 20_000 {
            let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
            if parts.count == 2 { rows.append((parts[0], parts[1])) }
        }
        setContacts()
        publish()
    }

    /// Comes in parts, like the contacts; "denied" means the phone's user has not allowed it.
    private func add(texts message: [String: String]) {
        textsAllowed = message["denied"] == nil
        if message["first"] != nil || message["denied"] != nil { canText = message["send"] == "1" }
        if message["first"] != nil || message["denied"] != nil { texts = [] }
        let part = (try? JSONDecoder().decode([Sms].self, from: Data((message["list"] ?? "[]").utf8))) ?? []
        texts += part.prefix(max(0, 500 - texts.count))
        publish()
    }

    /// Comes in parts too. The name of each goes on a command line, so only package names get through.
    private func add(apps message: [String: String]) {
        if message["first"] != nil { apps = [] }
        let part = (try? JSONDecoder().decode([PhoneApp].self, from: Data((message["list"] ?? "[]").utf8))) ?? []
        apps += part.filter { $0.id.wholeMatch(of: /[A-Za-z][A-Za-z0-9_.]*/) != nil }.prefix(max(0, 1000 - apps.count))
        publish()
    }

    private func setContacts() {
        contacts = Self.people(rows)
        names = [:]
        for person in contacts {
            for number in person.numbers where names[Self.numberKey(number)] == nil {
                names[Self.numberKey(number)] = person.name
            }
        }
    }

    private func accept(_ connection: NWConnection) {
        // Anyone on the network can connect: without a limit they could use up every file descriptor.
        guard connections.count < 8 else { return connection.cancel() }
        let id = ObjectIdentifier(connection)
        connections[id] = connection
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self, let connection else { return }
            switch state {
            case .ready: self.hello(from: connection)
            case .failed, .waiting: connection.cancel()
            case .cancelled:
                self.connections[id] = nil
                if self.phone === connection { self.phone = nil; self.call = nil; self.ringing = false; self.onVideo(nil); self.finishCall(); self.files.disconnected(); self.publish() }
            default: break
            }
        }
        connection.start(queue: queue)
        // A connection that never says hello does not get to stay.
        queue.asyncAfter(deadline: .now() + 10) { [weak self, weak connection] in
            if let connection, self?.phone !== connection { connection.cancel() }
        }
    }

    private func hello(from connection: NWConnection) {
        connection.receiveMessage { [weak self] data, _, _, _ in
            guard let self else { return }
            guard let data, let message = try? JSONDecoder().decode([String: String].self, from: data),
                  message["type"] == "hello", let fingerprint = Self.peerFingerprint(connection),
                  (try? self.pairing.admit(fingerprint: fingerprint, token: message["token"])) == true
            else { return connection.cancel() }
            self.phone?.cancel()
            self.texts = []
            self.textsAllowed = nil
            self.apps = []
            self.canText = false
            self.browse = Browse()
            self.media = nil
            self.mediaDenied = false
            self.phoneQuiet = false
            self.files.disconnected()  // half a file does not carry over to a new connection
            self.phone = connection
            // Over USB the phone appears as this Mac itself: that must not replace the address it had on Wi-Fi.
            if case .hostPort(let host, _) = connection.currentPath?.remoteEndpoint,
               !("\(host)".hasPrefix("127.") && FileManager.default.fileExists(atPath: self.addressFile.path)) {
                try? "\(host)".write(to: self.addressFile, atomically: true, encoding: .utf8)
            }
            self.phoneName = String((message["name"] ?? "Phone").prefix(60))
            self.label = ""  // until this phone says
            self.battery = nil
            self.send(["type": "ok", "name": Host.current().localizedName ?? "Mac"], on: connection)
            self.sentPower = nil
            self.sendPower()
            self.listen(on: connection)
            self.send(["type": "contacts"], on: connection)  // names for numbers, before the first call
            self.publish()
        }
    }

    private func listen(on connection: NWConnection) {
        connection.receiveMessage { [weak self] data, context, _, error in
            let socket = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
            if error != nil || socket?.opcode == .close || (data == nil && context == nil) { return connection.cancel() }
            if let data, self?.phone === connection, socket?.opcode == .binary {
                self?.onVideo(data)
            } else if let data, self?.phone === connection,
               let message = try? JSONDecoder().decode([String: String].self, from: data) { self?.handle(message) }
            self?.listen(on: connection)
        }
    }

    private func send(_ message: [String: String], on connection: NWConnection,
                      done: (@Sendable (Bool) -> Void)? = nil) {
        let context = NWConnection.ContentContext(identifier: "json", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)])
        connection.send(content: try? JSONEncoder().encode(message), contentContext: context,
                        completion: done.map { done in .contentProcessed { done($0 == nil) } } ?? .idempotent)
    }

    private func publish() {
        var state = State()
        state.connected = phone != nil
        state.phoneName = phoneName
        state.label = label
        state.battery = battery
        state.charging = charging
        state.port = listener?.port?.rawValue ?? 0
        // With the address in the code, pairing does not depend on the phone finding the Mac by name.
        let address = Self.address().map { "&host=\($0)&port=\(state.port)" } ?? ""
        state.pairingCode = pairing.token.map { "airoid://pair?fp=\(identity.fingerprint)&token=\($0)\(address)" }
        state.error = error
        state.call = call
        // A number dialled or received without a name gets the contact's.
        if let call, call.name.isEmpty { state.call?.name = name(of: call.number) }
        state.contacts = contacts
        state.transfers = files.transfers
        state.recents = recents.map { recent in
            var recent = recent
            if recent.name.isEmpty { recent.name = name(of: recent.number) }
            return recent
        }
        state.dialProblem = dialProblem
        state.conversations = Self.conversations(texts, name: name(of:))
        state.textsAllowed = textsAllowed
        state.apps = apps
        state.canText = canText
        state.browse = browse
        state.media = media
        state.mediaDenied = mediaDenied
        state.quiet = phoneQuiet
        state.ringing = ringing
        onChange(state)
    }

    /// This Mac's IPv4 address on Wi-Fi or Ethernet.
    private static func address() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        for interface in sequence(first: list, next: { $0?.pointee.ifa_next }).compactMap({ $0?.pointee }) {
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard String(cString: interface.ifa_name).hasPrefix("en"), let socket = interface.ifa_addr,
                  socket.pointee.sa_family == UInt8(AF_INET),
                  getnameinfo(socket, socklen_t(socket.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0
            else { continue }
            let text = String(decoding: host.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            if !text.hasPrefix("169.254.") { return text }
        }
        return nil
    }

    private static func peerFingerprint(_ connection: NWConnection) -> String? {
        guard let tls = connection.metadata(definition: NWProtocolTLS.definition) as? NWProtocolTLS.Metadata else { return nil }
        var fingerprint: String?
        _ = sec_protocol_metadata_access_peer_certificate_chain(tls.securityProtocolMetadata) { certificate in
            if fingerprint == nil { fingerprint = Identity.fingerprint(of: sec_certificate_copy_ref(certificate).takeRetainedValue()) }
        }
        return fingerprint
    }
}
