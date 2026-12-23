import Combine
import CoreBluetooth
import Foundation

@MainActor
final class BluetoothSync: NSObject, ObservableObject {
    enum Role { case sender, receiver }

    struct Peer: Identifiable {
        let id: UUID
        let name: String
    }

    @Published private(set) var peers: [Peer] = []
    @Published private(set) var prompt = false
    @Published private(set) var code: String?
    @Published private(set) var status: String?
    @Published private(set) var running = false
    @Published private(set) var connecting = false
    @Published private(set) var fraction: Double?

    var receive: ((URL) -> Void)?
    private let role: Role
    private var central: CBCentralManager?
    private var host: CBPeripheralManager?
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var remote: CBPeripheral?
    private var phone: CBCentral?
    private var control: CBCharacteristic?
    private var response: CBMutableCharacteristic?
    private var serviceAdded = false
    private var psm: CBL2CAPPSM?
    private var approved = false
    private var setupResponse: Data?
    private var stream: BluetoothArchive?
    private var archive: URL?
    private var archiveSize = 0
    private var timeout: Task<Void, Never>?
    private var savedCount: Int?
    private var acknowledging = false
    private static let serviceID = CBUUID(string: "86DE45B9-3BE4-4C37-9E53-738F4833A5E4")
    private static let controlID = CBUUID(string: "86DE45B9-3BE4-4C37-9E53-738F4833A5E5")
    private static let responseID = CBUUID(string: "86DE45B9-3BE4-4C37-9E53-738F4833A5E6")

    init(role: Role) { self.role = role }

    func start(archive: URL? = nil) {
        stop()
        self.archive = archive
        running = true
        switch role {
        case .sender:
            guard let archive,
                  let size = try? archive.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  size > 0, size <= BluetoothArchive.maximumSize else {
                stop(status: LibraryError.invalidArchive.localizedDescription)
                return
            }
            archiveSize = size
            status = "Starting Bluetooth…"
            host = CBPeripheralManager(delegate: self, queue: nil)
        case .receiver:
            status = "Starting Bluetooth…"
            central = CBCentralManager(delegate: self, queue: nil)
        }
    }

    func connect(to peer: Peer) {
        guard let central, let selected = peripherals[peer.id], remote == nil else { return }
        remote = selected
        code = String(Int.random(in: 100_000...999_999))
        connecting = true
        status = "Connecting to \(peer.name)…"
        central.stopScan()
        central.connect(selected)
        wait(seconds: 90)
    }

    func approve(code: String) {
        guard prompt, let phone, let psm else { return }
        guard self.code == code else {
            status = "Code doesn’t match. Try again."
            return
        }
        approved = true
        prompt = false
        self.code = nil
        status = "Connecting to your iPhone…"
        setupResponse = Data([UInt8(psm >> 8), UInt8(psm & 0xff)])
        sendSetup(to: phone)
        wait(seconds: 90)
    }

    func finishReceiving(_ result: Result<Int, Error>) {
        guard let remote, let control else { return }
        acknowledging = true
        switch result {
        case .success(let count):
            savedCount = count
            status = "Saved \(count) favorite links on this iPhone."
            remote.writeValue(Data([1]), for: control, type: .withResponse)
            wait(seconds: 15)
        case .failure(let error):
            status = error.localizedDescription
            remote.writeValue(Data([2]), for: control, type: .withResponse)
            wait(seconds: 15)
        }
    }

    func stop(status: String? = nil) {
        timeout?.cancel()
        stream?.cancel()
        stream = nil
        central?.stopScan()
        if let remote { central?.cancelPeripheralConnection(remote) }
        host?.stopAdvertising()
        if let psm { host?.unpublishL2CAPChannel(psm) }
        host?.removeAllServices()
        central = nil
        host = nil
        remote = nil
        phone = nil
        control = nil
        response = nil
        serviceAdded = false
        psm = nil
        approved = false
        setupResponse = nil
        savedCount = nil
        acknowledging = false
        peers = []
        peripherals = [:]
        code = nil
        prompt = false
        fraction = nil
        running = false
        connecting = false
        self.status = status
        if let archive {
            try? FileManager.default.removeItem(at: archive)
            self.archive = nil
        }
    }

    private func wait(seconds: UInt64) {
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: seconds * 1_000_000_000) }
            catch { return }
            guard let self else { return }
            stop(status: savedCount.map { "Saved \($0) favorite links on this iPhone." }
                 ?? "Bluetooth timed out. Start sync again on both devices.")
        }
    }

    private func stateMessage(_ state: CBManagerState) {
        switch state {
        case .unauthorized: stop(status: "Allow Bluetooth for GifRelay in Settings, then try again.")
        case .poweredOff: stop(status: "Turn on Bluetooth, then try again.")
        case .unsupported: stop(status: "Bluetooth sync is unavailable on this device.")
        case .resetting, .unknown: status = "Waiting for Bluetooth…"
        case .poweredOn: break
        @unknown default: break
        }
    }

    private func sendSetup(to phone: CBCentral) {
        guard let setupResponse, let response,
              host?.updateValue(setupResponse, for: response, onSubscribedCentrals: [phone]) == true else { return }
        self.setupResponse = nil
    }

    private func startAdvertising() {
        guard psm != nil, serviceAdded, host?.isAdvertising == false else { return }
        let computer = Host.currentRelayName
        host?.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [Self.serviceID],
                                CBAdvertisementDataLocalNameKey: computer])
        status = "Waiting for your iPhone."
    }

    private func fail(_ error: Error?) {
        stop(status: error?.localizedDescription ?? "Bluetooth disconnected. Start sync again to retry.")
    }
}

extension BluetoothSync: @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard self.central === central else { return }
        guard central.state == .poweredOn else { stateMessage(central.state); return }
        central.scanForPeripherals(withServices: [Self.serviceID])
        status = "Looking for your Mac over Bluetooth…"
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard self.central === central, peripherals[peripheral.identifier] == nil else { return }
        peripherals[peripheral.identifier] = peripheral
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name ?? "Mac"
        peers.append(Peer(id: peripheral.identifier, name: name))
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard self.central === central, remote === peripheral else { return }
        peripheral.delegate = self
        peripheral.discoverServices([Self.serviceID])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard self.central === central, remote === peripheral else { return }
        fail(error)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard self.central === central, remote === peripheral else { return }
        if acknowledging { stop(status: status) }
        else { fail(error) }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard remote === peripheral else { return }
        guard error == nil, let service = peripheral.services?.first(where: { $0.uuid == Self.serviceID }) else {
            fail(error); return
        }
        peripheral.discoverCharacteristics([Self.responseID, Self.controlID], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard remote === peripheral else { return }
        guard error == nil,
              let control = service.characteristics?.first(where: { $0.uuid == Self.controlID }),
              let signal = service.characteristics?.first(where: { $0.uuid == Self.responseID }) else {
            fail(error); return
        }
        self.control = control
        peripheral.setNotifyValue(true, for: signal)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard remote === peripheral, characteristic.uuid == Self.responseID else { return }
        guard error == nil, characteristic.isNotifying, let code, let control else { fail(error); return }
        peripheral.writeValue(Data(code.utf8), for: control, type: .withResponse)
        status = "Enter the code on your Mac."
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard remote === peripheral, characteristic.uuid == Self.responseID, stream == nil, code != nil else { return }
        guard error == nil, let value = characteristic.value, value.count == 2 else { fail(error); return }
        code = nil
        peripheral.openL2CAPChannel(value.reduce(0) { ($0 << 8) | CBL2CAPPSM($1) })
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard remote === peripheral else { return }
        if acknowledging {
            stop(status: status)
        } else if let error { fail(error) }
    }

    func peripheral(_ peripheral: CBPeripheral, didOpen channel: CBL2CAPChannel?, error: Error?) {
        guard remote === peripheral, stream == nil else { return }
        guard let channel, error == nil else { fail(error); return }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        do {
            let transfer = try BluetoothArchive(receiveAt: file, channel: channel)
            stream = transfer
            transfer.progress = { [weak self] in self?.fraction = $0; self?.wait(seconds: 90) }
            transfer.completed = { [weak self] result in
                guard let self else { return }
                switch result {
                case .success:
                    status = "Saving favorite links…"
                    wait(seconds: 180)
                    receive?(file)
                case .failure(let error): fail(error)
                }
            }
            status = "Receiving favorite links…"
            transfer.start()
        } catch {
            fail(error)
        }
    }
}

extension BluetoothSync: @preconcurrency CBPeripheralManagerDelegate {
    func peripheralManagerDidUpdateState(_ host: CBPeripheralManager) {
        guard self.host === host else { return }
        guard host.state == .poweredOn else { stateMessage(host.state); return }
        guard response == nil else { return }
        let control = CBMutableCharacteristic(type: Self.controlID, properties: [.write],
                                              value: nil, permissions: [.writeEncryptionRequired])
        let response = CBMutableCharacteristic(type: Self.responseID, properties: [.notifyEncryptionRequired, .notify],
                                               value: nil, permissions: [])
        self.response = response
        let service = CBMutableService(type: Self.serviceID, primary: true)
        service.characteristics = [control, response]
        host.add(service)
    }

    func peripheralManager(_ host: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        guard self.host === host, service.uuid == Self.serviceID else { return }
        guard error == nil else { fail(error); return }
        serviceAdded = true
        host.publishL2CAPChannel(withEncryption: true)
    }

    func peripheralManager(_ host: CBPeripheralManager, didPublishL2CAPChannel PSM: CBL2CAPPSM, error: Error?) {
        guard self.host === host else { return }
        guard error == nil else { fail(error); return }
        psm = PSM
        startAdvertising()
    }

    func peripheralManagerDidStartAdvertising(_ host: CBPeripheralManager, error: Error?) {
        guard self.host === host, let error else { return }
        fail(error)
    }

    func peripheralManager(_ host: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        guard self.host === host, let request = requests.first else { return }
        guard requests.count == 1, request.characteristic.uuid == Self.controlID,
              request.offset == 0, let value = request.value else {
            host.respond(to: request, withResult: .invalidAttributeValueLength)
            return
        }
        if let phone {
            guard phone.identifier == request.central.identifier else {
                host.respond(to: request, withResult: .insufficientAuthorization)
                return
            }
            guard approved, value == Data([1]) || value == Data([2]) else {
                host.respond(to: request, withResult: .requestNotSupported)
                return
            }
            host.respond(to: request, withResult: .success)
            let result = value == Data([1]) ? "Favorite links saved on your iPhone." : "Your iPhone couldn’t save the favorite links."
            stop(status: result)
            return
        }
        guard value.count == 6, value.allSatisfy({ (48...57).contains($0) }),
              let pin = String(data: value, encoding: .utf8),
              response?.subscribedCentrals?.contains(where: { $0.identifier == request.central.identifier }) == true else {
            host.respond(to: request, withResult: .insufficientAuthorization)
            return
        }
        phone = request.central
        code = pin
        prompt = true
        connecting = true
        host.respond(to: request, withResult: .success)
        host.stopAdvertising()
        status = "Enter the code shown on your iPhone."
        wait(seconds: 90)
    }

    func peripheralManagerIsReady(toUpdateSubscribers host: CBPeripheralManager) {
        guard self.host === host, let phone else { return }
        sendSetup(to: phone)
    }

    func peripheralManager(_ host: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
        guard self.host === host, phone?.identifier == central.identifier else { return }
        if !approved { stop(status: "Your iPhone disconnected.") }
    }

    func peripheralManager(_ host: CBPeripheralManager, didOpen channel: CBL2CAPChannel?, error: Error?) {
        guard self.host === host, approved, stream == nil, let phone, let archive else {
            channel?.inputStream.close()
            channel?.outputStream.close()
            return
        }
        guard let channel, error == nil else { fail(error); return }
        guard channel.peer.identifier == phone.identifier else {
            channel.inputStream.close()
            channel.outputStream.close()
            return
        }
        do {
            let transfer = try BluetoothArchive(send: archive, size: archiveSize, channel: channel)
            stream = transfer
            transfer.progress = { [weak self] in self?.fraction = $0; self?.wait(seconds: 90) }
            transfer.completed = { [weak self] result in
                guard let self else { return }
                switch result {
                case .success:
                    status = "Waiting for your iPhone to save the favorite links…"
                    wait(seconds: 180)
                case .failure(let error): fail(error)
                }
            }
            status = "Sending favorite links…"
            transfer.start()
        } catch { fail(error) }
    }
}

#if os(macOS)
private extension Host {
    static var currentRelayName: String { current().localizedName ?? "Mac" }
}
#else
private enum Host {
    static var currentRelayName: String { "Mac" }
}
#endif
