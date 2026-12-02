import AVFoundation
import SwiftUI
import UserNotifications

@MainActor
final class PetModel: ObservableObject {
    let ble = PetBLE()

    @Published var mood = "n"
    @Published var bubble = "안녕!"
    @Published var apiKey = KeyStore.load()
    @Published var busy = false
    // 돌봄 수치 0...100
    @Published var fullness: Double
    @Published var happiness: Double
    @Published var energy: Double
    @Published var sleeping: Bool
    // 공부 타이머
    @Published var timerEnd: Date?
    @Published var studiedMinutes: Int

    private var history: [[String: String]] = []
    private let speech = AVSpeechSynthesizer()
    private let store = UserDefaults.standard
    private var lastUpdate: Date
    private var timerMinutes: Int
    private var bubbleTask: Task<Void, Never>?
    private var lastGauge = ""
    var inChess = false

    init() {
        let d = UserDefaults.standard
        fullness = d.object(forKey: "fullness") as? Double ?? 80
        happiness = d.object(forKey: "happiness") as? Double ?? 80
        energy = d.object(forKey: "energy") as? Double ?? 80
        sleeping = d.bool(forKey: "sleeping")
        timerEnd = d.object(forKey: "timerEnd") as? Date
        timerMinutes = d.integer(forKey: "timerMinutes")
        studiedMinutes = d.integer(forKey: "studiedMinutes")
        lastUpdate = d.object(forKey: "lastUpdate") as? Date ?? Date()
        ble.onConnect = { [weak self] in
            Task { @MainActor in self?.sync() }
        }
        tick()
    }

    /// 시간 경과 반영. 1초마다 호출
    func tick() {
        let now = Date()
        let hours = max(0, now.timeIntervalSince(lastUpdate)) / 3600
        lastUpdate = now
        fullness = clamp(fullness - hours * 8)
        happiness = clamp(happiness - hours * (fullness < 30 ? 10 : 5))
        energy = clamp(energy + hours * (sleeping ? 30 : -6))
        if let end = timerEnd, now >= end { finishTimer() }
        sendGauges()
        save()
    }

    // MARK: 돌봄

    func feed() {
        guard !sleeping else { say("쿨쿨... 자는 중", mood: "s"); return }
        guard fullness < 95 else { say("배불러!", mood: "n"); return }
        fullness = clamp(fullness + 25)
        say("냠냠 맛있어!", mood: "h")
        sendGauges()
        save()
    }

    func play() {
        guard !sleeping else { say("쿨쿨... 자는 중", mood: "s"); return }
        guard energy >= 15 else { say("피곤해...", mood: "s"); return }
        happiness = clamp(happiness + 20)
        energy = clamp(energy - 12)
        fullness = clamp(fullness - 5)
        say("신난다!", mood: "h")
        sendGauges()
        save()
    }

    func toggleSleep() {
        sleeping.toggle()
        say(sleeping ? "잘 자..." : "잘 잤다!", mood: sleeping ? "s" : "h")
        save()
    }

    var restingMood: String {
        if sleeping { return "s" }
        if fullness < 30 || happiness < 30 || energy < 20 { return "n" }
        return happiness > 70 ? "h" : "n"
    }

    // MARK: 말하기

    func setMood(_ m: String) {
        mood = m
        ble.send(m)
    }

    func say(_ text: String, mood m: String, speak: Bool = true) {
        bubble = text
        setMood(m)
        if speak {
            speech.stopSpeaking(at: .immediate)
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = AVSpeechSynthesisVoice(language: "ko-KR")
            speech.speak(utterance)
        }
        bubbleTask?.cancel()
        // 체스 화면에서는 OLED에 한글 말풍선 자리가 없음
        guard !inChess, ble.connected else { return }
        bubbleTask = Task {
            for (i, page) in OLED.pages(text).enumerated() {
                if i > 0 { try? await Task.sleep(nanoseconds: 3_000_000_000) }
                if Task.isCancelled { return }
                OLED.commands(page).forEach(ble.send)
            }
        }
    }

    func chat(_ text: String) {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { bubble = "설정에서 API 키를 넣어줘"; return }
        busy = true
        let state = "(포만감 \(Int(fullness)), 기분 \(Int(happiness)), 체력 \(Int(energy))) "
        Task {
            defer { busy = false }
            do {
                let messages = history + [["role": "user", "content": state + text]]
                let reply = Reply(raw: try await Claude.ask(messages, key: key))
                history = Array((messages + [["role": "assistant",
                    "content": "\(reply.mood)|\(reply.korean)"]]).suffix(10))
                say(reply.korean, mood: reply.mood)
            } catch {
                bubble = error.localizedDescription
            }
        }
    }

    // MARK: 공부 타이머

    func startTimer(minutes: Int) {
        let end = Date().addingTimeInterval(Double(minutes * 60))
        timerEnd = end
        timerMinutes = minutes
        UIApplication.shared.isIdleTimerDisabled = true
        ble.send("!T\(minutes * 60)")
        say("같이 집중하자!", mood: "n")

        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { ok, _ in
            guard ok else { return }
            let content = UNMutableNotificationContent()
            content.title = "MyPet"
            content.body = "\(minutes)분 공부 끝! 수고했어"
            content.sound = .default
            let left = max(1, end.timeIntervalSinceNow)
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: left, repeats: false)
            center.add(UNNotificationRequest(identifier: "study", content: content, trigger: trigger))
        }
        save()
    }

    func cancelTimer() {
        timerEnd = nil
        UIApplication.shared.isIdleTimerDisabled = false
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["study"])
        ble.send("!T0")
        say("다음엔 끝까지!", mood: "n")
        save()
    }

    private func finishTimer() {
        timerEnd = nil
        UIApplication.shared.isIdleTimerDisabled = false
        studiedMinutes += timerMinutes
        happiness = clamp(happiness + 15)
        ble.send("!T0")
        say("수고했어! 최고야", mood: "h")
    }

    // MARK: 내부

    private func sync() {
        lastGauge = ""
        sendGauges()
        ble.send(restingMood)
        mood = restingMood
        let left = timerEnd.map { Int($0.timeIntervalSinceNow) } ?? 0
        ble.send("!T\(max(0, left))")
        if !inChess { ble.send("!X") }
    }

    private func sendGauges() {
        let g = "!G" + [fullness, happiness, energy].map { String(min(9, Int($0) / 10)) }.joined()
        guard ble.connected, g != lastGauge else { return }
        lastGauge = g
        ble.send(g)
    }

    private func clamp(_ v: Double) -> Double { min(100, max(0, v)) }

    private func save() {
        store.set(fullness, forKey: "fullness")
        store.set(happiness, forKey: "happiness")
        store.set(energy, forKey: "energy")
        store.set(sleeping, forKey: "sleeping")
        store.set(timerEnd, forKey: "timerEnd")
        store.set(timerMinutes, forKey: "timerMinutes")
        store.set(studiedMinutes, forKey: "studiedMinutes")
        store.set(lastUpdate, forKey: "lastUpdate")
    }
}
