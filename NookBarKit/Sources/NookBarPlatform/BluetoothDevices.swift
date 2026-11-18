import Foundation
import IOBluetooth
import NookBarCore

/// Bluetooth devices connecting and disconnecting (RULE-05, D6 of slice 9, SPEC-FURL-2026-11-18-003 R1), by address,
/// with their names cached from `start()` and `connected` so `bluetoothDisconnected(nameContains:)` matches devices
/// that were already connected when the source started.
@MainActor
public final class BluetoothDevices: BluetoothWatching {
    private let relay = BluetoothRelay()
    private var connections: IOBluetoothUserNotification?
    private var disconnections: [String: IOBluetoothUserNotification] = [:]
    private var names: [String: String] = [:]
    private var handler: (@MainActor (BluetoothEvent) -> Void)?

    public init() {
        relay.onConnect = { [weak self] address, name in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.connected(address: address, name: name) }
            }
        }
        relay.onDisconnect = { [weak self] address, name in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.disconnected(address: address, fallbackName: name) }
            }
        }
    }

    public func start(_ handler: @escaping @MainActor (BluetoothEvent) -> Void) -> Set<String> {
        self.handler = handler
        let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        let connectedDevices = paired.filter { $0.isConnected() }
        var connected: Set<String> = []
        names = [:]
        for device in connectedDevices {
            guard let address = device.addressString else { continue }
            connected.insert(address)
            names[address] = device.name ?? device.nameOrAddress ?? ""
        }
        if connections == nil {
            connections = IOBluetoothDevice.register(
                forConnectNotifications: relay, selector: #selector(BluetoothRelay.connected(_:device:)))
        }
        for device in connectedDevices {
            watchDisconnect(of: device)
        }
        return connected
    }

    public func stop() {
        connections?.unregister()
        connections = nil
        for notification in disconnections.values {
            notification.unregister()
        }
        disconnections = [:]
        names = [:]
        handler = nil
    }

    private func connected(address: String, name: String?) {
        guard handler != nil else { return }
        let resolvedName = name ?? ""
        names[address] = resolvedName
        if let device = IOBluetoothDevice(addressString: address) {
            watchDisconnect(of: device)
        }
        handler?(.connected(id: address, name: resolvedName))
    }

    /// One disconnect notification per device, by address.
    private func watchDisconnect(of device: IOBluetoothDevice) {
        guard let address = device.addressString, disconnections[address] == nil else { return }
        disconnections[address] = device.register(
            forDisconnectNotification: relay, selector: #selector(BluetoothRelay.disconnected(_:device:)))
    }

    private func disconnected(address: String, fallbackName: String?) {
        guard handler != nil else { return }
        disconnections.removeValue(forKey: address)?.unregister()
        let cached = names.removeValue(forKey: address) ?? fallbackName
        handler?(.disconnected(id: address, name: cached))
    }
}

/// IOBluetooth's target for its selectors, set once at init so off-main callbacks never race main-actor state.
private final class BluetoothRelay: NSObject, @unchecked Sendable {
    var onConnect: (@Sendable (String, String?) -> Void)?
    var onDisconnect: (@Sendable (String, String?) -> Void)?

    @objc func connected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        guard let address = device.addressString else { return }
        onConnect?(address, device.name ?? device.nameOrAddress)
    }

    @objc func disconnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        guard let address = device.addressString else { return }
        onDisconnect?(address, device.name ?? device.nameOrAddress)
    }
}
