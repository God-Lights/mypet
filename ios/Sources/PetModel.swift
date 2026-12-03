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
    @Published var sleeping: Bool
    // 공부 타이머
    @Published var timerEnd: Date?
    @Published var studiedMinutes: Int

    private var history: [[String: String]] = []
    private let speech = AVSpeechSynthesizer()
    private let store = UserDefaults.standard
    private var timerMinutes: Int
    private var bubbleTask: Task<Void, Never>?
    var inChess = false

    init() {
        let d = UserDefaults.standard
        sleeping = d.bool(forKey: "sleeping")
        timerEnd = d.object(forKey: "timerEnd") as? Date
        timerMinutes = d.integer(forKey: "timerMinutes")
        studiedMinutes = d.integer(forKey: "studiedMinutes")
        ble.onConnect = { [weak self] in
            Task { @MainActor in self?.sync() }
        }
        tick()
    }

    /// 타이머 확인. 1초마다 호출
    func tick() {
        if let end = timerEnd, Date() >= end { finishTimer() }
    }

    // MARK: 돌봄

    func feed() {
        sleeping ? say("쿨쿨... 자는 중", mood: "s") : say("냠냠 맛있어!", mood: "h")
    }

    func play() {
        sleeping ? say("쿨쿨... 자는 중", mood: "s") : say("신난다!", mood: "h")
    }

    func toggleSleep() {
        sleeping.toggle()
        say(sleeping ? "잘 자..." : "잘 잤다!", mood: sleeping ? "s" : "h")
        save()
    }

    var restingMood: String { sleeping ? "s" : "n" }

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
        Task {
            defer { busy = false }
            do {
                let messages = history + [["role": "user", "content": text]]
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
        save()
        ble.send("!T0")
        say("수고했어! 최고야", mood: "h")
    }

    // MARK: 내부

    private func sync() {
        ble.send(restingMood)
        mood = restingMood
        let left = timerEnd.map { Int($0.timeIntervalSinceNow) } ?? 0
        ble.send("!T\(max(0, left))")
        if !inChess { ble.send("!X") }
    }

    private func save() {
        store.set(sleeping, forKey: "sleeping")
        store.set(timerEnd, forKey: "timerEnd")
        store.set(timerMinutes, forKey: "timerMinutes")
        store.set(studiedMinutes, forKey: "studiedMinutes")
    }
}
