import Foundation

@MainActor
final class ChessGame: ObservableObject {
    @Published var board = [Character](repeating: ".", count: 64)   // a8..h1
    @Published var selected: String?
    @Published var thinking = false
    @Published var status = ""
    @Published var promotion: [String] = []
    @Published var playerWhite = true
    @Published var skill = 3.0

    private(set) var legal: [String] = []
    private var moves: [String] = []
    private var over = false
    private var whiteToMove = true
    private var generation = 0
    private weak var pet: PetModel?
    // Stockfish는 항상 이 직렬 큐에서만 호출
    private let engine = DispatchQueue(label: "stockfish", qos: .userInitiated)

    func attach(_ pet: PetModel) {
        self.pet = pet
        if moves.isEmpty && legal.isEmpty { newGame() } else { sendBoard() }
    }

    func newGame() {
        generation += 1
        moves = []
        selected = nil
        thinking = false
        refresh()
    }

    func undo() {
        guard !moves.isEmpty else { return }
        generation += 1
        thinking = false
        // 내 차례가 되도록 되돌림
        moves.removeLast()
        if (moves.count % 2 == 0) != playerWhite && !moves.isEmpty { moves.removeLast() }
        selected = nil
        refresh()
    }

    static func square(_ index: Int) -> String {
        "\(Array("abcdefgh")[index % 8])\(8 - index / 8)"
    }

    func tap(_ index: Int) {
        guard !over, !thinking, whiteToMove == playerWhite else { return }
        let sq = Self.square(index)
        if let from = selected {
            let matches = legal.filter { $0.hasPrefix(from + sq) }
            if matches.count == 1 { play(matches[0]); return }
            if matches.count > 1 { promotion = matches; return }
        }
        selected = legal.contains { $0.hasPrefix(sq) } ? sq : nil
    }

    func play(_ move: String) {
        promotion = []
        selected = nil
        let before = pieceCount
        moves.append(move)
        refresh(captured: { before }, byPlayer: true)
    }

    private var pieceCount: Int { board.filter { $0 != "." }.count }

    private func refresh(captured previous: (() -> Int)? = nil, byPlayer: Bool = false) {
        let line = moves.joined(separator: " ")
        let gen = generation
        let before = previous?()
        thinking = true
        engine.async {
            let raw = String(cString: sf_state(line))
            Task { @MainActor in
                guard gen == self.generation else { return }
                self.apply(raw, before: before, byPlayer: byPlayer)
            }
        }
    }

    private func apply(_ raw: String, before: Int?, byPlayer: Bool) {
        let parts = raw.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 5 else { return }
        let state = parts[0], check = parts[1] == "1"
        whiteToMove = parts[2] == "1"
        board = Array(parts[3])
        legal = parts[4].split(separator: " ").map(String.init)
        over = state != "play"
        thinking = false

        let captured = before.map { pieceCount < $0 } ?? false
        let playerTurn = whiteToMove == playerWhite
        var oled = "", line: String?, mood = "n"
        switch state {
        case "mate":
            status = playerTurn ? "체크메이트! 펫 승리" : "체크메이트! 내가 이김"
            oled = playerTurn ? "I WIN!" : "YOU WIN"
            line = playerTurn ? "내가 이겼다!" : "졌다... 잘하네"
            mood = playerTurn ? "h" : "s"
        case "stalemate", "draw":
            status = "무승부"
            oled = "DRAW"
            line = "비겼네!"
        default:
            status = (playerTurn ? "내 차례" : "펫이 생각 중...") + (check ? " (체크)" : "")
            if check { oled = "CHECK!" }
            if check { line = byPlayer ? "앗, 체크!" : "체크야!"; mood = byPlayer ? "n" : "h" }
            else if captured { line = byPlayer ? "내 말...!" : "잡았다!"; mood = byPlayer ? "s" : "h" }
        }
        if let line { pet?.say(line, mood: mood) }
        else if before != nil { pet?.setMood("n") }
        sendBoard()
        if !oled.isEmpty { pet?.ble.send(oled) }
        if !over && !playerTurn { think() }
    }

    private func think() {
        thinking = true
        let line = moves.joined(separator: " ")
        let level = Int32(skill)
        let gen = generation
        engine.async {
            let move = String(cString: sf_bestmove(line, level, 700))
            Task { @MainActor in
                guard gen == self.generation, !move.isEmpty else { return }
                let before = self.pieceCount
                self.moves.append(move)
                self.refresh(captured: { before }, byPlayer: false)
            }
        }
    }

    func sendBoard() {
        guard board.count == 64 else { return }
        // 흑을 잡으면 판을 뒤집어 표시
        pet?.ble.send("!C" + String(playerWhite ? board : board.reversed()))
    }
}
