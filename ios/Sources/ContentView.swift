import AVFoundation
import SwiftUI

struct ContentView: View {
    @StateObject private var ble = PetBLE()
    @State private var mood = "n"
    @State private var bubble = "안녕!"
    @State private var input = ""
    @State private var oledText = ""
    @State private var apiKey = KeyStore.load()
    @State private var history: [[String: String]] = []
    @State private var busy = false
    @State private var speech = AVSpeechSynthesizer()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 12) {
                        Text(mood == "h" ? "^ ᴗ ^" : mood == "s" ? "- _ -  Zz" : "● _ ●")
                            .font(.system(size: 56, design: .monospaced))
                        Text(bubble).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    HStack {
                        Button("웃음") { setMood("h") }
                        Spacer()
                        Button("보통") { setMood("n") }
                        Spacer()
                        Button("잠") { setMood("s") }
                    }
                    .buttonStyle(.bordered)
                }
                Section("대화") {
                    TextField("펫에게 말하기", text: $input).onSubmit(chat)
                    Button(busy ? "생각 중..." : "말하기", action: chat).disabled(busy || input.isEmpty)
                }
                Section("OLED에 직접 보내기 (영문 21자)") {
                    TextField("hello", text: $oledText)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Button("전송") {
                        ble.send(Reply.ascii(oledText))
                        oledText = ""
                    }
                    .disabled(!ble.connected || Reply.ascii(oledText).isEmpty)
                }
                Section("블루투스") {
                    Text(ble.status)
                    Button("스캔", action: ble.scan)
                    if ble.connected {
                        Button("연결 해제", role: .destructive, action: ble.disconnect)
                    }
                    ForEach(ble.devices, id: \.identifier) { d in
                        Button(d.name ?? "?") { ble.connect(d) }
                    }
                }
                Section("Claude API 키 (이 기기에만 저장)") {
                    SecureField("sk-ant-...", text: $apiKey)
                        .onChange(of: apiKey) { KeyStore.save($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
                }
            }
            .navigationTitle("MyPet")
        }
    }

    private func setMood(_ m: String) {
        mood = m
        ble.send(m)
    }

    private func chat() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { bubble = "아래에 API 키를 먼저 넣어줘"; return }
        input = ""
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                let messages = history + [["role": "user", "content": text]]
                let reply = Reply(raw: try await Claude.ask(messages, key: key))
                history = Array((messages + [["role": "assistant",
                    "content": "\(reply.mood)|\(reply.oled)|\(reply.korean)"]]).suffix(10))
                bubble = reply.korean
                setMood(reply.mood)
                let utterance = AVSpeechUtterance(string: reply.korean)
                utterance.voice = AVSpeechSynthesisVoice(language: "ko-KR")
                speech.speak(utterance)
                try await Task.sleep(nanoseconds: 400_000_000)
                ble.send(reply.oled)
            } catch {
                bubble = error.localizedDescription
            }
        }
    }
}
