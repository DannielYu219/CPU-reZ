// Windows x64-style timing: multi 10s, 10ms gap, single 10s; live scores.
// Upstream pixel kernels and project-specific display units, not CPUID scores.
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <pthread.h>
#include <stdatomic.h>
#include <sys/qos.h>
#include <unistd.h>
#include <errno.h>
#include <limits.h>
#include <math.h>
#include "cpuz_bench_neon.h"
#include "References.h"

#if defined(__ARM_NEON)
#define RENDER cpuz_tile_rgba_neon
#define BACKEND 1
#define BACKEND_FLAG "--neon"
#else
#define RENDER cpuz_tile_rgba_scalar
#define BACKEND 3
#define BACKEND_FLAG "--scalar"
#endif

typedef struct { pthread_mutex_t m; pthread_cond_t c; int count, total, gen; } barrier_t;
static void barrier_init(barrier_t *b, int n) {
  if (pthread_mutex_init(&b->m, NULL) || pthread_cond_init(&b->c, NULL)) exit(2);
  b->count=0; b->total=n; b->gen=0;
}
static void barrier_wait(barrier_t *b) {
  pthread_mutex_lock(&b->m); int g=b->gen;
  if (++b->count==b->total) { b->count=0; b->gen++; pthread_cond_broadcast(&b->c); }
  else while (g==b->gen) pthread_cond_wait(&b->c,&b->m);
  pthread_mutex_unlock(&b->m);
}

typedef struct {
  float tab[4096]; uint8_t *buf;
  barrier_t start, done;
  pthread_mutex_t row[CPUZ_BENCH_H], score_lock;
  atomic_uint_fast64_t next, completed, ended;
  atomic_int finished;
  uint64_t started, deadline, live_ns, live_work;
  float live_score; int active, single, shutdown, one_map;
} pool_t;

typedef struct { pool_t *pool; int index; } worker_arg_t;

static void *worker(void *ptr) {
  worker_arg_t *arg=ptr; pool_t *p=arg->pool;
  pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE,0);
  const float scale=CPUZ_F_INV1024*CPUZ_F_40;
  for (;;) {
    barrier_wait(&p->start); if (p->shutdown) break;
    if (arg->index>=p->active) {
      atomic_fetch_add_explicit(&p->finished,1,memory_order_release);
      barrier_wait(&p->done); continue;
    }
    for (;;) {
      if (!p->one_map && cpuz_qpc_now_ns()>=p->deadline) break;
      uint64_t ticket=atomic_fetch_add_explicit(&p->next,1,memory_order_relaxed);
      if (p->one_map && ticket>=CPUZ_BENCH_H) break;
      int y=(int)(ticket%CPUZ_BENCH_H);
      // Protect a shared output row if a fast worker laps another worker.
      // This replaces Windows APC dispatch; it is not an identical scheduler.
      pthread_mutex_lock(&p->row[y]);
      RENDER(p->tab,p->buf+(size_t)y*CPUZ_BENCH_W*4,
        CPUZ_BENCH_W,1,CPUZ_BENCH_W*4,0,(float)y,scale);
      pthread_mutex_unlock(&p->row[y]);
      // Publish a coherent work/time/score snapshot per completed task.
      // The fixed x256 conversion retains this project's existing display units.
      pthread_mutex_lock(&p->score_lock);
      int64_t work=(int64_t)atomic_fetch_add_explicit(&p->completed,1,memory_order_relaxed)+1;
      uint64_t delta=cpuz_qpc_now_ns()-p->started;
      p->live_work=(uint64_t)work; p->live_ns=delta;
      if (delta) p->live_score=p->single
        ? cpuz_score_raw(cpuz_qpc_freq(),work*256,(int64_t)delta)
        : (float)((double)work*256.0*(double)cpuz_qpc_freq()/(double)delta/1000.0);
      pthread_mutex_unlock(&p->score_lock);
    }
    uint64_t end=cpuz_qpc_now_ns(), previous=atomic_load(&p->ended);
    while (previous<end && !atomic_compare_exchange_weak(&p->ended,&previous,end)) { }
    atomic_fetch_add_explicit(&p->finished,1,memory_order_release);
    barrier_wait(&p->done);
  }
  return NULL;
}

typedef struct { int64_t work; uint64_t ns; float raw; } measurement_t;
static measurement_t measure(pool_t *p,int n,int active,int duration,int pass,int cycle,const char *test) {
  memset(p->buf,0,CPUZ_BENCH_BUF_BYTES);
  atomic_store(&p->next,0); atomic_store(&p->completed,0); atomic_store(&p->finished,0); atomic_store(&p->ended,0);
  p->one_map=duration==0; p->active=active; p->single=!strcmp(test,"single");
  p->live_score=0; p->live_ns=0; p->live_work=0;
  printf("event=%s test=%s threads=%d pass=%d cycle=%d duration_ms=%d\n",
    duration?"phase":"warmup",test,active,pass,cycle,duration);
  uint64_t start=cpuz_qpc_now_ns();
  p->started=start; p->deadline=start+(uint64_t)duration*1000000;
  barrier_wait(&p->start);
  uint64_t next_update=start;
  while (atomic_load_explicit(&p->finished,memory_order_acquire)<n) {
    uint64_t now=cpuz_qpc_now_ns();
    if (duration && now>=next_update) {
      pthread_mutex_lock(&p->score_lock);
      float score=p->live_score; uint64_t work=p->live_work, score_ns=p->live_ns;
      pthread_mutex_unlock(&p->score_lock);
      printf("event=progress test=%s threads=%d pass=%d cycle=%d elapsed_ms=%llu duration_ms=%d work=%llu score_ns=%llu score=%.4f\n",
        test,active,pass,cycle,(unsigned long long)((now-start)/1000000),duration,
        (unsigned long long)work,(unsigned long long)score_ns,score);
      next_update=now+20000000;
    }
    usleep(1000);
  }
  uint64_t end=atomic_load(&p->ended);
  barrier_wait(&p->done);
  measurement_t m={(int64_t)atomic_load(&p->completed),end-start,0};
  if (duration) {
    m.raw=cpuz_score_by_ms(cpuz_qpc_freq(),m.work,(int64_t)m.ns,NULL);
    if (!isfinite(m.raw) || m.raw<=0) { fprintf(stderr,"Invalid measurement\n"); exit(2); }
  }
  return m;
}
static int integer(const char *s,int lo,int hi) {
  char *end; errno=0; long n=strtol(s,&end,10);
  if (errno || !*s || *end || n<lo || n>hi) { fprintf(stderr,"Invalid numeric argument: %s\n",s); exit(2); }
  return (int)n;
}
int main(int argc,char **argv) {
  setvbuf(stdout,NULL,_IONBF,0);
  int n=4,ref=CPUZ_REF_DEFAULT,backend=BACKEND,quick=0,stress=0,sequence=0,pos=0;
  for (int i=1;i<argc;i++) {
    if (!strcmp(argv[i],BACKEND_FLAG)) continue;
    else if (!strcmp(argv[i],"--quick")) quick=1;
    else if (!strcmp(argv[i],"--stress")) stress=1;
    else if (!strcmp(argv[i],"--sequence")) sequence=1;
    else if (pos==0) { n=integer(argv[i],1,1024); pos++; }
    else if (pos==1) { ref=integer(argv[i],0,rez_reference_count()-1); pos++; }
    else { fprintf(stderr,"Unknown argument: %s\n",argv[i]); return 2; }
  }
  if (stress && (quick || sequence)) { fprintf(stderr,"--stress cannot be used with --quick or --sequence\n"); return 2; }
  pool_t p={0};
  p.buf=malloc(CPUZ_BENCH_BUF_BYTES);
  pthread_t *threads=calloc((size_t)n,sizeof(*threads));
  worker_arg_t *args=calloc((size_t)n,sizeof(*args));
  if (!p.buf || !threads || !args) { fprintf(stderr,"Allocation failed\n"); return 2; }
  cpuz_sin_table_init(p.tab);
  barrier_init(&p.start,n+1); barrier_init(&p.done,n+1);
  if (pthread_mutex_init(&p.score_lock,NULL)) return 2;
  for (int y=0;y<CPUZ_BENCH_H;y++) if (pthread_mutex_init(&p.row[y],NULL)) return 2;
  for (int i=0;i<n;i++) {
    args[i]=(worker_arg_t){&p,i};
    int error=pthread_create(&threads[i],NULL,worker,&args[i]);
    // Exit releases partial pools still waiting at the start barrier.
    if (error) { fprintf(stderr,"Cannot create worker: %s\n",strerror(error)); return 2; }
  }
  printf("mode=%s backend=%d threads=%d phase_ms=%d row_chunk=1\n",
    stress?"stress":(quick?"diagnostic":"standard"),backend,n,stress?4000:(quick?250:10000));
  if (stress) (void)measure(&p,n,n,0,0,0,"stress");
  if (stress) {
    for (int cycle=1;;cycle++) {
      measurement_t m=measure(&p,n,n,CPUZ_STRESS_ITERS,1,cycle,"stress");
      printf("event=stress cycle=%d work=%lld ns=%llu raw=%.4f\n",cycle,
        (long long)m.work,(unsigned long long)m.ns,m.raw);
    }
  }
  for (int pass=0;pass<(sequence?2:1);pass++) {
    const char *test=sequence?(pass?"single":"multi"):(n==1?"single":"multi");
    int active=sequence && pass?1:n;
    measurement_t m=measure(&p,n,active,quick?250:CPUZ_BENCH_ITERS,pass+1,0,test);
    float headline=m.raw*256.0f;
    if (!isfinite(headline) || headline<=0 || (double)headline>INT_MAX) return 2;
    const cpuz_ref_t r=rez_reference(ref);
    float reference=!strcmp(test,"single")?r.single_ref:r.multi_ref;
    printf("pass%d: test=%s work=%lld ns=%llu raw=%.4f\n",pass,test,
      (long long)m.work,(unsigned long long)m.ns,m.raw);
    printf("event=result test=%s threads=%d pass=%d elapsed_ms=%llu duration_ms=%d work=%lld score=%.4f\n",
      test,active,pass+1,(unsigned long long)(m.ns/1000000),quick?250:CPUZ_BENCH_ITERS,(long long)m.work,headline);
    printf("backend=%d N=%d raw=%.4f headline=%.4f vs-ref=%d%% test=%s\n",backend,active,m.raw,headline,
      (int)(headline*100.0f/reference),test);
    if (sequence && !pass) usleep(CPUZ_SLEEP_MS*1000);
  }
  p.shutdown=1; barrier_wait(&p.start);
  for (int i=0;i<n;i++) pthread_join(threads[i],NULL);
  for (int y=0;y<CPUZ_BENCH_H;y++) pthread_mutex_destroy(&p.row[y]);
  pthread_mutex_destroy(&p.start.m); pthread_cond_destroy(&p.start.c);
  pthread_mutex_destroy(&p.done.m); pthread_cond_destroy(&p.done.c);
  pthread_mutex_destroy(&p.score_lock);
  free(p.buf); free(threads); free(args); return 0;
}
