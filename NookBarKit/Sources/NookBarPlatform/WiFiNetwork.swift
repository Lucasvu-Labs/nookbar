import CoreWLAN
import Foundation
import NookBarCore

/// The Wi-Fi network's name (RULE-04, D6 of slice 9): CoreWLAN's events for a changed network or link, each followed by
/// a read of the name. macOS gives the name only to an app it lets use Location, so the rules start this source only
/// while Location is granted; CoreWLAN asks for nothing itself.
@MainActor
public final class WiFiNetwork: WiFiWatching {
    private var client: CWWiFiClient?
    private let relay = WiFiRelay()
    private var handler: (@MainActor (String?) -> Void)?

    public init() {
        // Set once and kept, so that CoreWLAN's queue never reads it while the main thread writes it (review F6);
        // `changed` does nothing while no handler is set.
        relay.onChange = { [weak self] in
            // CoreWLAN calls its delegate on a queue of its own.
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.changed() }
            }
        }
    }

    public func start(_ handler: @escaping @MainActor (String?) -> Void) -> String? {
        self.handler = handler
        let client = self.client ?? CWWiFiClient.shared()
        self.client = client
        client.delegate = relay
        try? client.startMonitoringEvent(with: .ssidDidChange)
        try? client.startMonitoringEvent(with: .linkDidChange)
        return client.interface()?.ssid()
    }

    public func stop() {
        try? client?.stopMonitoringAllEvents()
        client?.delegate = nil
        handler = nil
    }

    /// Current Wi-Fi SSID without raising any system prompt; callers check Location grant first (`SPEC-003` R3).
    public func currentSSID() -> String? {
        (client ?? CWWiFiClient.shared()).interface()?.ssid()
    }

    private func changed() {
        handler?(client?.interface()?.ssid())
    }
}

/// CoreWLAN's delegate, which only says that something changed.
private final class WiFiRelay: NSObject, CWEventDelegate, @unchecked Sendable {
    /// Written once, before CoreWLAN can call.
    var onChange: (@Sendable () -> Void)?

    func ssidDidChangeForWiFiInterface(withName interfaceName: String) {
        onChange?()
    }

    func linkDidChangeForWiFiInterface(withName interfaceName: String) {
        onChange?()
    }
}
