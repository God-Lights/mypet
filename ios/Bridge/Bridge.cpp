#include <sstream>
#include <string>

#include "Bridge.h"
#include "bitboard.h"
#include "endgame.h"
#include "movegen.h"
#include "position.h"
#include "search.h"
#include "thread.h"
#include "tt.h"
#include "uci.h"

namespace PSQT { void init(); }

namespace {

const char* StartFEN = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1";

void setup(Position& pos, StateListPtr& states, const char* moves) {
  states = StateListPtr(new std::deque<StateInfo>(1));
  pos.set(StartFEN, false, &states->back(), Threads.main());
  std::istringstream in(moves);
  std::string token;
  while (in >> token) {
    Move m = UCI::to_move(pos, token);
    if (m == MOVE_NONE) break;
    states->emplace_back();
    pos.do_move(m, states->back());
  }
}

}

void sf_init(void) {
  static bool done = false;
  if (done) return;
  done = true;
  UCI::init(Options);
  PSQT::init();
  Bitboards::init();
  Position::init();
  Bitbases::init();
  Endgames::init();
  Threads.set(1);
  Search::clear();
}

const char* sf_state(const char* moves) {
  static std::string out;
  sf_init();
  Position pos;
  StateListPtr states;
  setup(pos, states, moves);

  std::string legal;
  for (const auto& m : MoveList<LEGAL>(pos))
    legal += (legal.empty() ? "" : " ") + UCI::move(m, false);

  bool check = bool(pos.checkers());
  bool bare = !pos.pieces(PAWN) && !pos.pieces(ROOK, QUEEN)
              && popcount(pos.pieces(KNIGHT, BISHOP)) <= 1;
  const char* status = legal.empty() ? (check ? "mate" : "stalemate")
                     : (bare || pos.is_draw(0)) ? "draw" : "play";

  const std::string pieces = " PNBRQK  pnbrqk";
  std::string board;
  for (int r = 7; r >= 0; --r)
    for (int f = 0; f < 8; ++f) {
      Piece p = pos.piece_on(make_square(File(f), Rank(r)));
      board += p == NO_PIECE ? '.' : pieces[p];
    }

  out = std::string(status) + "|" + (check ? "1" : "0") + "|"
      + (pos.side_to_move() == WHITE ? "1" : "0") + "|" + board + "|" + legal;
  return out.c_str();
}

const char* sf_bestmove(const char* moves, int skill, int ms) {
  static std::string out;
  sf_init();
  Position pos;
  StateListPtr states;
  setup(pos, states, moves);
  out.clear();
  if (!MoveList<LEGAL>(pos).size()) return out.c_str();

  Options["Skill Level"] = std::to_string(skill);
  Search::LimitsType limits;
  limits.startTime = now();
  limits.movetime = ms;
  Threads.start_thinking(pos, states, limits, false);
  Threads.main()->wait_for_search_finished();
  out = UCI::move(Threads.main()->rootMoves[0].pv[0], false);
  return out.c_str();
}
