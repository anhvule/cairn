// The control: one ordinary web request, to show that netlog sees it.
import Foundation

@main
struct Control {
    static func main() async throws {
        // Ephemeral: a cached page would need no network, and the control would log nothing.
        let (data, _) = try await URLSession(configuration: .ephemeral).data(from: URL(string: "https://example.com")!)
        print("control fetched \(data.count) bytes")
    }
}
