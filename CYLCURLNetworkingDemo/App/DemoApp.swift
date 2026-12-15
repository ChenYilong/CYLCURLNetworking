import CYLCURLNetworking
import SwiftUI

@main
struct DemoApp: App {
    var body: some Scene {
        WindowGroup { RequestView() }
    }
}

/// One request through `AF`, optionally to a chosen IP address. The fields can be preset with the launch arguments
/// `-url <URL>` and `-resolve <host:port:address>`.
struct RequestView: View {
    @State private var url = UserDefaults.standard.string(forKey: "url")
        ?? "https://www.apple.com/library/test/success.html"
    @State private var resolve = UserDefaults.standard.string(forKey: "resolve") ?? ""
    @State private var output = ""
    @State private var isLoading = false

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Request")) {
                    TextField("URL", text: $url)
                    TextField("resolve: host:port:IP (optional)", text: $resolve)
                    Button(isLoading ? "Loading…" : "Send", action: send).disabled(isLoading)
                }
                Section(header: Text("Response")) {
                    Text(output).font(.system(.footnote, design: .monospaced))
                }
            }
            .autocapitalization(.none)
            .disableAutocorrection(true)
            .navigationTitle("CYLCURLNetworking")
        }
        .navigationViewStyle(.stack)
        .onAppear(perform: send)
    }

    private func send() {
        isLoading = true
        // The `resolve` header picks the address; TLS and the certificate still use the URL's host name.
        let headers: HTTPHeaders? = resolve.isEmpty ? nil : ["resolve": resolve]
        AF.request(url, headers: headers).validate().responseString { response in
            isLoading = false
            switch response.result {
            case let .success(body):
                output = "HTTP \(response.response?.statusCode ?? 0)\n\(body.prefix(2000))"
            case let .failure(error):
                output = error.localizedDescription
            }
            print("CYLDEMO \(output.replacingOccurrences(of: "\n", with: " ").prefix(200))")
        }
    }
}
