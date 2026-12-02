#ifndef MYPET_BRIDGE_H
#define MYPET_BRIDGE_H
#ifdef __cplusplus
extern "C" {
#endif
/* moves: 시작 국면부터의 UCI 수를 공백으로 구분. 한 스레드(직렬 큐)에서만 호출할 것. */
void sf_init(void);
/* "상태|체크(0/1)|백차례(0/1)|보드64(a8..h1)|합법수" 상태: play, mate, stalemate, draw */
const char* sf_state(const char* moves);
const char* sf_bestmove(const char* moves, int skill, int ms);
#ifdef __cplusplus
}
#endif
#endif
