#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
typedef struct PassageSession PassageSession;
typedef struct { uint64_t sent, received; int64_t age, rtt; } PassageStats;
int32_t passage_inspect(const uint8_t *, size_t, uint8_t *, size_t);
PassageSession *passage_create(const uint8_t *, size_t, const uint8_t *, size_t);
enum { PG_CONNECT=0, PG_TIMER=1, PG_PACKET=2, PG_UDP=3 };
enum { PG_IDLE=0, PG_NETWORK=1, PG_V4=2, PG_V6=3, PG_EXPIRED=4 };
int32_t passage_step(PassageSession *, int32_t, const uint8_t *, size_t, uint8_t *, size_t, int32_t *);
bool passage_stats(const PassageSession *, PassageStats *);
void passage_free(PassageSession *);
