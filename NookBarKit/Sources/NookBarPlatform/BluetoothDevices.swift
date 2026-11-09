import Foundation
import IOBluetooth
import NookBarCore

/// Bluetooth devices connecting and disconnecting (RULE-05, D6 of slice 9), by address, with their names. The rules
/// start this source only while Bluetooth is allowed, so that no IOBluetooth call can raise its prompt (INV6); macOS
/// delivers the notifications on the main run loop.
@MainActor
public final class BluetoothDevices: BluetoothWatching {
    private let relay = BluetoothRelay()
    private var connections: IOBluetoothUserNotification?
    private var disconnections: [String: IOBluetoothUserNotification] = [:]
    private var handler: (@MainActor (BluetoothEvent) -> Void)?

    public init() {}

    public func start(_ handler: @escaping @MainActor (BluetoothEvent) -> Void) -> Set<String> {
        self.handler = handler
        let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        let connectedDevices = paired.filter { $0.isConnected() }
        let connected = Set(connectedDevices.compactMap(\.addressString))
        relay.onConnect = { [weak self] device in
            MainActor.assumeIsolated { self?.connected(device) }
        }
        relay.onDisconnect = { [weak self] device in
            MainActor.assumeIsolated { self?.disconnected(device) }
        }
        if connections == nil {
            connections = IOBluetoothDevice.register(
                forConnectNotifications: relay, selector: #selector(BluetoothRelay.connected(_:device:)))
        }
        // A device connected at the start is part of the baseline; its disconnect must still reach the rules, so that
        // its next connection fires (review F3).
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
        relay.onConnect = nil
        relay.onDisconnect = nil
        handler = nil
    }

    private func connected(_ device: IOBluetoothDevice) {
        guard let address = device.addressString else { return }
        watchDisconnect(of: device)
        handler?(.connected(id: address, name: device.name ?? device.nameOrAddress ?? ""))
    }

    /// One disconnect notification per device, by address.
    private func watchDisconnect(of device: IOBluetoothDevice) {
        guard let address = device.addressString, disconnections[address] == nil else { return }
        disconnections[address] = device.register(
            forDisconnectNotification: relay, selector: #selector(BluetoothRelay.disconnected(_:device:)))
    }

    private func disconnected(_ device: IOBluetoothDevice) {
        guard let address = device.addressString else { return }
        disconnections.removeValue(forKey: address)?.unregister()
        handler?(.disconnected(id: address))
    }
}

/// IOBluetooth's target for its selectors.
private final class BluetoothRelay: NSObject, @unchecked Sendable {
    var onConnect: ((IOBluetoothDevice) -> Void)?
    var onDisconnect: ((IOBluetoothDevice) -> Void)?

    @objc func connected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        onConnect?(device)
    }

    @objc func disconnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        onDisconnect?(device)
    }
}
