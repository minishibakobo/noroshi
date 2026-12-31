/* Two threads that call compiled kernels at the same time: threads apart|together|locked
   apart     fsk from one set and ish from another, each with a runtime of its own
   together  both kernels from one set, which is not allowed: the answers go wrong or it crashes
   locked    both from one set, a mutex around each call and the copy of its answer
   Exits with 0 if every answer was the one that a single thread gets. rake threads builds it. */
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "spinel_mrbgem/kernels_native.h"
#include "spinel_mrbgem/kernels_native2.h"

typedef struct { char *bytes; size_t size; } bytes;
typedef int one(const char *, size_t, const char *, size_t, const char **, size_t *);

static pthread_mutex_t mutex = PTHREAD_MUTEX_INITIALIZER;
static int locked;
static pthread_barrier_t start;

/* Calls a kernel and copies its answer, which holds until the next call into its set. */
static bytes call(one *kernel, const char *a, size_t n, const char *b, size_t m) {
  const char *out = NULL;
  size_t size = 0;
  bytes copy = {NULL, 0};
  if (locked) pthread_mutex_lock(&mutex);
  if (kernel(a, n, b, m, &out, &size) == 0 && out) {
    copy.bytes = malloc(size + 1);
    memcpy(copy.bytes, out, size);
    copy.size = size;
  }
  if (locked) pthread_mutex_unlock(&mutex);
  return copy;
}

typedef struct { one *kernel; bytes a, b, expected; int rounds; long wrong; } work;

static void *run(void *argument) {
  work *w = argument;
  pthread_barrier_wait(&start);
  for (int i = 0; i < w->rounds; i++) {
    bytes got = call(w->kernel, w->a.bytes, w->a.size, w->b.bytes, w->b.size);
    if (got.size != w->expected.size || memcmp(got.bytes, w->expected.bytes, got.size)) w->wrong++;
    free(got.bytes);
  }
  return NULL;
}

static bytes keep(const char *from, size_t size) {
  bytes copy = {malloc(size + 1), size};
  memcpy(copy.bytes, from, size);
  return copy;
}

int main(int count, char **names) {
  const char *way = count > 1 ? names[1] : "apart";
  int apart = strcmp(way, "apart") == 0;
  int rounds = count > 2 ? atoi(names[2]) : 300;
  const char *out;
  size_t size;
  kernels_native_init();
  kernels_native2_init();

  /* a second of sound, and lines of 3000 bytes */
  char bits[100], data[3000];
  uint32_t seed = 7;
  for (int i = 0; i < 100; i++) bits[i] = (seed = seed * 1103515245 + 12345) >> 16 & 1;
  for (int i = 0; i < 3000; i++) data[i] = (seed = seed * 1103515245 + 12345) >> 16;
  if (kernels_native_FSKKernel_init(8000, 100, 1200, 2200, 35, &out, &size)) return 2;
  bytes state = keep(out, size);
  if (kernels_native_FSKKernel_modulate(bits, 100, 8000, 100, 1200, 2200, 12000, &out, &size)) return 2;
  bytes sound = keep(out, size);
  one *ish = apart ? kernels_native2_IshKernel_encode : kernels_native_IshKernel_encode;
  work works[2] = {{kernels_native_FSKKernel_step, state, sound, {0}, rounds, 0},
                   {ish, keep(data, 3000), keep("a.bin", 5), {0}, rounds, 0}};
  for (int i = 0; i < 2; i++)
    works[i].expected = call(works[i].kernel, works[i].a.bytes, works[i].a.size, works[i].b.bytes, works[i].b.size);
  if (!works[0].expected.size || !works[1].expected.size) return 2;

  locked = strcmp(way, "locked") == 0;
  pthread_t threads[2];
  pthread_barrier_init(&start, NULL, 2);
  for (int i = 0; i < 2; i++) pthread_create(&threads[i], NULL, run, &works[i]);
  for (int i = 0; i < 2; i++) pthread_join(threads[i], NULL);
  printf("%-9s %d calls each at the same time: fsk %ld wrong, ish %ld wrong\n", way, rounds, works[0].wrong, works[1].wrong);
  return works[0].wrong || works[1].wrong;
}
