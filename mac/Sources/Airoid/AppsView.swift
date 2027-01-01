// The phone's apps. Each opens in a Mac window of its own, on a screen scrcpy makes for it.
import AiroidCore
import SwiftUI

struct AppsView: View {
    let model: Model
    @State private var search = ""

    var body: some View {
        let shown = model.state.apps.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
        Page("Apps") { SearchField(text: $search, prompt: "App name") } content: {
            if shown.isEmpty {
                Text(!model.state.connected ? "Connect your phone to see its apps."
                     : search.isEmpty ? "No apps yet. Check that Apps is switched on in Airoid on the phone." : "No match.")
                    .foregroundStyle(Color.muted).padding(.horizontal, 24)
                Spacer()
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 8)], spacing: 8) {
                        ForEach(shown) { app in tile(app) }
                    }
                    .padding(.horizontal, 16)
                }
                .scrollIndicators(.never)
                Text("Opening an app needs USB or wireless debugging.")
                    .font(.system(size: 11)).foregroundStyle(Color.muted).padding(.horizontal, 24).padding(.bottom, 8)
            }
        }
        .onAppear { model.loadApps() }
        .onChange(of: model.state.connected) { model.loadApps() }
    }

    private func tile(_ app: Server.PhoneApp) -> some View {
        Button { model.open(app) } label: {
            VStack(spacing: 6) {
                if let icon = app.icon, let image = NSImage(data: icon) {
                    Image(nsImage: image).resizable().frame(width: 44, height: 44)
                } else {
                    Image(systemName: "app.fill").font(.system(size: 36)).foregroundStyle(Color.raised).frame(width: 44, height: 44)
                }
                Text(app.name).font(.system(size: 11)).lineLimit(1)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 8).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .help("Open \(app.name) in its own window")
    }
}
