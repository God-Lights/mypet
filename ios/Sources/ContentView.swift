import SwiftUI

struct ContentView: View {
    @StateObject private var pet = PetModel()
    @StateObject private var chess = ChessGame()
    @State private var tab = 0
    private let clock = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        TabView(selection: $tab) {
            PetView(pet: pet)
                .tabItem { Label("펫", systemImage: "pawprint") }.tag(0)
            TimerView(pet: pet)
                .tabItem { Label("공부", systemImage: "timer") }.tag(1)
            ChessView(pet: pet, game: chess)
                .tabItem { Label("체스", systemImage: "checkerboard.rectangle") }.tag(2)
            SettingsView(pet: pet, ble: pet.ble)
                .tabItem { Label("설정", systemImage: "gear") }.tag(3)
        }
        .onChange(of: tab) { value in
            pet.inChess = value == 2
            if value == 2 { chess.attach(pet) } else { pet.ble.send("!X") }
        }
        .onReceive(clock) { _ in pet.tick() }
    }
}

struct Face: View {
    let mood: String
    var body: some View {
        Text(mood == "h" ? "^ ᴗ ^" : mood == "s" ? "- _ -  Zz" : "● _ ●")
            .font(.system(size: 56, design: .monospaced))
    }
}

struct PetView: View {
    @ObservedObject var pet: PetModel
    @State private var input = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 12) {
                        Face(mood: pet.mood)
                        Text(pet.bubble).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                }
                Section("돌봄") {
                    ProgressView("포만감", value: pet.fullness, total: 100)
                    ProgressView("기분", value: pet.happiness, total: 100)
                    ProgressView("체력", value: pet.energy, total: 100)
                    HStack {
                        Button("밥", action: pet.feed)
                        Spacer()
                        Button("놀기", action: pet.play)
                        Spacer()
                        Button(pet.sleeping ? "깨우기" : "재우기", action: pet.toggleSleep)
                    }
                    .buttonStyle(.bordered)
                }
                Section("대화") {
                    TextField("펫에게 말하기", text: $input).onSubmit(send)
                    Button(pet.busy ? "생각 중..." : "말하기", action: send)
                        .disabled(pet.busy || input.isEmpty)
                    Button("입력한 말 그대로 말풍선에") {
                        pet.say(input, mood: pet.restingMood)
                        input = ""
                    }
                    .disabled(input.isEmpty)
                }
            }
            .navigationTitle("MyPet")
        }
    }

    private func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !pet.busy else { return }
        input = ""
        pet.chat(text)
    }
}

struct TimerView: View {
    @ObservedObject var pet: PetModel
    @State private var minutes = 25

    var body: some View {
        NavigationStack {
            VStack(spacing: 28) {
                Face(mood: pet.mood)
                Text(pet.bubble)
                if let end = pet.timerEnd {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let left = max(0, Int(end.timeIntervalSince(context.date).rounded(.up)))
                        Text(String(format: "%02d:%02d", left / 60, left % 60))
                            .font(.system(size: 80, weight: .semibold, design: .monospaced))
                    }
                    Button("그만하기", role: .destructive, action: pet.cancelTimer)
                } else {
                    Stepper("\(minutes)분", value: $minutes, in: 5...90, step: 5)
                        .frame(maxWidth: 260)
                    Button("시작") { pet.startTimer(minutes: minutes) }
                        .buttonStyle(.borderedProminent)
                }
                Text("누적 \(pet.studiedMinutes)분").foregroundStyle(.secondary)
            }
            .padding()
            .navigationTitle("공부 타이머")
        }
    }
}

struct ChessView: View {
    @ObservedObject var pet: PetModel
    @ObservedObject var game: ChessGame

    private let symbols: [Character: String] = [
        "k": "♚", "q": "♛", "r": "♜", "b": "♝", "n": "♞", "p": "♟︎"
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Text(game.status).font(.headline)
                Text(pet.bubble).foregroundStyle(.secondary)
                GeometryReader { geo in
                    let side = min(geo.size.width, geo.size.height) / 8
                    VStack(spacing: 0) {
                        ForEach(0..<8, id: \.self) { row in
                            HStack(spacing: 0) {
                                ForEach(0..<8, id: \.self) { col in
                                    let n = row * 8 + col
                                    cell(game.playerWhite ? n : 63 - n, dark: (row + col) % 2 == 1, side: side)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                HStack {
                    Button("새 게임", action: game.newGame)
                    Button("무르기", action: game.undo)
                    Picker("색", selection: $game.playerWhite) {
                        Text("백").tag(true)
                        Text("흑").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 100)
                    .onChange(of: game.playerWhite) { _ in game.newGame() }
                }
                .buttonStyle(.bordered)
                HStack {
                    Text("난이도 \(Int(game.skill))")
                    Slider(value: $game.skill, in: 0...20, step: 1)
                }
            }
            .padding()
            .navigationTitle("체스")
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("승진", isPresented: Binding(
                get: { !game.promotion.isEmpty },
                set: { if !$0 { game.promotion = [] } })) {
                ForEach(game.promotion, id: \.self) { move in
                    Button(["q": "퀸", "r": "룩", "b": "비숍", "n": "나이트"][String(move.suffix(1))] ?? move) {
                        game.play(move)
                    }
                }
            }
        }
    }

    private func cell(_ index: Int, dark: Bool, side: CGFloat) -> some View {
        let piece = game.board.count == 64 ? game.board[index] : "."
        let square = ChessGame.square(index)
        let target = game.selected.map { from in game.legal.contains { $0.hasPrefix(from + square) } } ?? false
        return ZStack {
            Rectangle().fill(game.selected == square ? Color.yellow
                             : dark ? Color(red: 0.46, green: 0.59, blue: 0.34)
                             : Color(red: 0.93, green: 0.93, blue: 0.82))
            if piece != "." {
                Text(symbols[Character(piece.lowercased())] ?? "")
                    .font(.system(size: side * 0.75))
                    .foregroundStyle(piece.isUppercase ? Color.white : Color.black)
                    .shadow(color: piece.isUppercase ? .black : .clear, radius: 1)
            }
            if target {
                Circle().fill(Color.black.opacity(0.3)).frame(width: side * 0.3, height: side * 0.3)
            }
        }
        .frame(width: side, height: side)
        .onTapGesture { game.tap(index) }
    }
}

struct SettingsView: View {
    @ObservedObject var pet: PetModel
    @ObservedObject var ble: PetBLE

    var body: some View {
        NavigationStack {
            Form {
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
                    SecureField("sk-ant-...", text: $pet.apiKey)
                        .onChange(of: pet.apiKey) { KeyStore.save($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
                }
                Section("정보") {
                    Text("체스 엔진: Stockfish 11 (GPLv3). 앱 소스는 GPLv3로 공개.")
                    Link("소스 코드", destination: URL(string: "https://github.com/God-Lights/mypet")!)
                }
            }
            .navigationTitle("설정")
        }
    }
}
