import CoreBluetooth

final class PetBLE: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published var devices: [CBPeripheral] = []
    @Published var connected = false
    @Published var status = "연결 안 됨"

    private let serviceID = CBUUID(string: "FFE0")
    private let charID = CBUUID(string: "FFE1")
    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var characteristic: CBCharacteristic?
    // 한 줄 보내고 OK를 받은 뒤 다음 줄 전송
    private var queue: [String] = []
    private var inFlight: String?
    private var retried = false
    private var rx = ""
    private var timeout: DispatchWorkItem?
    var onConnect: (() -> Void)?

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: nil)
    }

    func scan() {
        guard central.state == .poweredOn else { status = "블루투스를 켜고 권한을 허용하세요"; return }
        devices = []
        status = "스캔 중..."
        // AT-09는 광고에 서비스 UUID가 없을 수 있어 전체 스캔
        central.scanForPeripherals(withServices: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self, self.central.isScanning else { return }
            self.central.stopScan()
            self.status = "스캔 완료 (\(self.devices.count)개)"
        }
    }

    func connect(_ p: CBPeripheral) {
        central.stopScan()
        disconnect()
        peripheral = p
        p.delegate = self
        status = "연결 중..."
        central.connect(p)
    }

    func disconnect() {
        if let p = peripheral { central.cancelPeripheralConnection(p) }
        peripheral = nil
        reset()
        status = "연결 안 됨"
    }

    func send(_ line: String) {
        guard connected else { return }
        queue.append(line)
        pump()
    }

    private func pump() {
        guard inFlight == nil, !queue.isEmpty else { return }
        inFlight = queue.removeFirst()
        retried = false
        write()
    }

    private func write() {
        guard let p = peripheral, let c = characteristic, let line = inFlight,
              let data = (line + "\n").data(using: .ascii) else { return }
        for i in stride(from: 0, to: data.count, by: 20) {
            p.writeValue(data.subdata(in: i..<min(i + 20, data.count)), for: c, type: .withoutResponse)
        }
        timeout?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.finish(ok: false) }
        timeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    private func finish(ok: Bool) {
        guard inFlight != nil else { return }
        timeout?.cancel()
        if !ok && !retried {
            retried = true
            write()
            return
        }
        inFlight = nil
        pump()
    }

    private func reset() {
        timeout?.cancel()
        queue = []
        inFlight = nil
        rx = ""
        characteristic = nil
        connected = false
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard p === peripheral, let data = c.value else { return }
        rx += String(decoding: data, as: UTF8.self)
        while let end = rx.firstIndex(where: { $0.isNewline }) {
            let line = rx[..<end].trimmingCharacters(in: .whitespacesAndNewlines)
            rx = String(rx[rx.index(after: end)...])
            if line == "OK" { finish(ok: true) }
            if line == "ER" { finish(ok: false) }
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state != .poweredOn {
            peripheral = nil
            reset()
            status = "블루투스 사용 불가"
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        if p.name != nil && !devices.contains(where: { $0.identifier == p.identifier }) {
            devices.append(p)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        p.discoverServices([serviceID])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        if p === peripheral { status = "연결 실패" }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        guard p === peripheral else { return }
        peripheral = nil
        reset()
        status = "연결 끊김"
    }

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard let s = p.services?.first(where: { $0.uuid == serviceID }) else {
            status = "FFE0 서비스가 없음"
            return
        }
        p.discoverCharacteristics([charID], for: s)
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let c = service.characteristics?.first(where: { $0.uuid == charID }) else {
            status = "FFE1 특성이 없음"
            return
        }
        characteristic = c
        p.setNotifyValue(true, for: c)
        connected = true
        status = "연결됨: \(p.name ?? "?")"
        onConnect?()
    }
}
