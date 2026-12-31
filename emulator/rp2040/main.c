/*
 * Minimal pico-sdk firmware: opens the PicoRuby (mruby) VM with the noroshi
 * gems and runs one method of app.rb. The console is UART0 (GP0/GP1); the
 * first line read from it is "<method> [heap-limit-bytes]". The link to the
 * other board is UART1 (GP4/GP5), GP15 (LED) out and GP14 (sensor) in.
 */
#include <pico/stdlib.h>
#include <hardware/uart.h>
#include <hardware/gpio.h>
#include <hardware/sync.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <mruby.h>
#include <mruby/compile.h>
#include <mruby/irep.h>
#include <mruby/string.h>
#include <mruby/error.h>
#include "picorb_heap.h"
#include "estalloc_mruby.h"
#include "app.c"
#ifdef FW_COMPILER
#include <mruby/proc.h>
#include <mruby_compiler.h>
#include <mrc_utils.h>

/* Compiles and runs a string on the device, so that the compiler is linked
 * and its use of heap and stack is measured. */
static void
eval_on_device(mrb_state *mrb)
{
  static const char code[] =
    "bits = HDLC::Encoder.new.encode('hello'); "
    "HW.puts \"EVAL bits=#{bits.bytesize} #{HDLC::Decoder.new.decode(bits).inspect}\"";
  mrc_ccontext *cc = mrc_ccontext_new(mrb);
  const uint8_t *source = (const uint8_t *)code;
  mrc_irep *irep = mrc_load_string_cxt(cc, &source, strlen(code));
  if (irep == NULL) {
    printf("FAIL compile\n");
  }
  else {
    mrc_resolve_intern(cc, irep);
    struct RProc *proc = mrb_proc_new(mrb, (mrb_irep *)irep);
    proc->e.target_class = mrb->object_class;
    mrb_top_run(mrb, proc, mrb_top_self(mrb), 0);
  }
  mrc_ccontext_free(cc);
}
#endif

#define PIN_LED 15
#define PIN_SENSOR 14

extern char end, __StackLimit, __StackBottom, __StackTop, __scratch_x_start__;

/* The newlib heap: a 4 KB strip at the top of main RAM, as R2P2 has. */
#define NEWLIB_RESERVE 4096
static char *newlib_end;
void *
_sbrk(int incr)
{
  char *limit = &__StackLimit;
  if (newlib_end == NULL) newlib_end = limit - NEWLIB_RESERVE;
  char *prev = newlib_end;
  if (prev + incr > limit || prev + incr < limit - NEWLIB_RESERVE) return (void *)-1;
  newlib_end += incr;
  return prev;
}

/* mruby's allocator on estalloc, counting the bytes that are live. */
static size_t live, peak, allocs, failed;
void *
mrb_basic_alloc_func(void *ptr, size_t size)
{
  size_t old = ptr ? picorb_heap_usable_size(ptr) : 0;
  if (size == 0) {
    picorb_heap_free(ptr);
    live -= old;
    return NULL;
  }
  void *p = picorb_heap_realloc(ptr, size);
  if (p) {
    live = live - old + picorb_heap_usable_size(p);
    if (live > peak) peak = live;
    allocs++;
  }
  else failed++;
  return p;
}

/* As picoruby-machine's alloc.c does. */
mrb_state *
mrb_open_with_custom_alloc(void *mem, size_t bytes)
{
  if (picorb_heap_init(mem, bytes) != 0) return NULL;
  return mrb_open();
}

bool mrb_ro_data_p(const char *p) { extern char __etext; return p < &__etext; }

/* The task HAL that mruby-task wants. Nothing here schedules tasks. */
void mrb_hal_task_init(mrb_state *mrb) { (void)mrb; }
void mrb_hal_task_final(mrb_state *mrb) { (void)mrb; }
void mrb_task_enable_irq(void) {}
void mrb_task_disable_irq(void) {}
void mrb_hal_task_idle_cpu(mrb_state *mrb) { (void)mrb; }
void mrb_hal_task_sleep_us(mrb_state *mrb, mrb_int us) { (void)mrb; sleep_us(us); }

/* Edges of the sensor pin, with their times. */
#define EDGES 1024
static volatile uint32_t edge_time[EDGES];
static volatile uint8_t edge_level[EDGES];
static volatile uint32_t edge_head, edge_tail, edge_count, edge_lost;
static uint32_t last_time;
static int last_level;

static void
on_edge(uint gpio, uint32_t events)
{
  (void)gpio; (void)events;
  uint32_t n = (edge_head + 1) % EDGES;
  if (n == edge_tail) { edge_lost++; return; }
  edge_time[edge_head] = time_us_32();
  edge_level[edge_head] = gpio_get(PIN_SENSOR);
  edge_head = n;
  edge_count++;
}

static mrb_value
hw_listen(mrb_state *mrb, mrb_value self)
{
  last_time = time_us_32();
  last_level = gpio_get(PIN_SENSOR);
  gpio_set_irq_enabled_with_callback(PIN_SENSOR, GPIO_IRQ_EDGE_RISE | GPIO_IRQ_EDGE_FALL, true, on_edge);
  return mrb_nil_value();
}

static void
add_word(mrb_state *mrb, mrb_value s, uint32_t time, int level)
{
  if (time == 0) return;
  uint32_t v = level ? time : (uint32_t)-(int32_t)time;
  char b[4] = { (char)v, (char)(v >> 8), (char)(v >> 16), (char)(v >> 24) };
  mrb_str_cat(mrb, s, b, 4);
}

/* The times since the last call, as blinks: + for on, - for off. */
static mrb_value
hw_blinks(mrb_state *mrb, mrb_value self)
{
  mrb_value s = mrb_str_new(mrb, "", 0);
  uint32_t irq = save_and_disable_interrupts();
  uint32_t head = edge_head;
  uint32_t now = time_us_32();
  restore_interrupts(irq);
  while (edge_tail != head) {
    uint32_t t = edge_time[edge_tail];
    add_word(mrb, s, t - last_time, last_level);
    last_time = t;
    last_level = edge_level[edge_tail];
    edge_tail = (edge_tail + 1) % EDGES;
  }
  add_word(mrb, s, now - last_time, last_level);
  last_time = now;
  return s;
}

static mrb_value
hw_edges(mrb_state *mrb, mrb_value self)
{
  return mrb_int_value(mrb, edge_count);
}

/* Shows blinks on the LED pin, each change timed from the start. */
static mrb_value
hw_show(mrb_state *mrb, mrb_value self)
{
  const char *p;
  mrb_int len;
  mrb_get_args(mrb, "s", &p, &len);
  uint64_t at = time_us_64();
  for (mrb_int i = 0; i + 4 <= len; i += 4) {
    int32_t v;
    memcpy(&v, p + i, 4);
    gpio_put(PIN_LED, v > 0);
    at += v < 0 ? -v : v;
    busy_wait_until(from_us_since_boot(at));
  }
  gpio_put(PIN_LED, 0);
  return mrb_nil_value();
}

static mrb_value
hw_puts(mrb_state *mrb, mrb_value self)
{
  const char *p;
  mrb_int len;
  mrb_get_args(mrb, "s", &p, &len);
  printf("%.*s\n", (int)len, p);
  fflush(stdout);
  return mrb_nil_value();
}

static mrb_value
hw_uart_write(mrb_state *mrb, mrb_value self)
{
  const char *p;
  mrb_int len;
  mrb_get_args(mrb, "s", &p, &len);
  uart_write_blocking(uart1, (const uint8_t *)p, len);
  return mrb_nil_value();
}

/* Bytes of the link received so far, kept by an interrupt. */
static volatile uint8_t rx[2048];
static volatile uint32_t rx_head, rx_tail, rx_lost;
static void
on_rx(void)
{
  while (uart_is_readable(uart1)) {
    uint8_t c = uart_getc(uart1);
    uint32_t n = (rx_head + 1) % sizeof(rx);
    if (n == rx_tail) { rx_lost++; continue; }
    rx[rx_head] = c;
    rx_head = n;
  }
}

static mrb_value
hw_uart_read(mrb_state *mrb, mrb_value self)
{
  mrb_value s = mrb_str_new(mrb, "", 0);
  while (rx_tail != rx_head) {
    char c = rx[rx_tail];
    mrb_str_cat(mrb, s, &c, 1);
    rx_tail = (rx_tail + 1) % sizeof(rx);
  }
  return s;
}

static mrb_value
hw_ticks_us(mrb_state *mrb, mrb_value self)
{
  return mrb_int_value(mrb, (mrb_int)time_us_32());
}

static mrb_value
hw_sleep_ms(mrb_state *mrb, mrb_value self)
{
  mrb_int ms;
  mrb_get_args(mrb, "i", &ms);
  busy_wait_ms(ms);
  return mrb_nil_value();
}

/* Stack use, found by painting both scratch banks below the current frame.
 * The core 0 stack is SCRATCH_Y (4 KB); SCRATCH_X below it is unused here. */
#define PAINT 0xa5a5a5a5u
static void __attribute__((noinline))
paint_stack(void)
{
  uint32_t *sp;
  __asm volatile("mov %0, sp" : "=r"(sp));
  for (uint32_t *p = (uint32_t *)0x20040000; p < sp - 16; p++) *p = PAINT;
}

static unsigned
stack_used(void)
{
  uint32_t *p = (uint32_t *)0x20040000;
  while (*p == PAINT) p++;
  return (unsigned)((char *)&__StackTop - (char *)p);
}

static void
report(const char *at)
{
  ESTALLOC_STAT st;
  picorb_heap_stat(&st);
  printf("MEM %s: live=%u peak=%u est_total=%u est_used=%u est_free=%u est_max_free=%u allocs=%u failed=%u stack=%u\n",
         at, (unsigned)live, (unsigned)peak, (unsigned)st.total, (unsigned)st.used, (unsigned)st.free,
         (unsigned)st.max_free, (unsigned)allocs, (unsigned)failed, stack_used());
  fflush(stdout);
}

int
main(void)
{
  stdio_init_all();
  uart_init(uart1, 115200);
  gpio_set_function(4, GPIO_FUNC_UART);
  gpio_set_function(5, GPIO_FUNC_UART);
  irq_set_exclusive_handler(UART1_IRQ, on_rx);
  irq_set_enabled(UART1_IRQ, true);
  uart_set_irq_enables(uart1, true, false);
  gpio_init(PIN_LED);
  gpio_set_dir(PIN_LED, GPIO_OUT);
  gpio_init(PIN_SENSOR);
  gpio_set_dir(PIN_SENSOR, GPIO_IN);
  gpio_pull_down(PIN_SENSOR);

  uintptr_t lo = ((uintptr_t)&end + 7u) & ~(uintptr_t)7u;
  uintptr_t hi = ((uintptr_t)&__StackLimit - NEWLIB_RESERVE) & ~(uintptr_t)7u;
  printf("BOOT end=%p heap_available=%u\n", &end, (unsigned)(hi - lo));
  fflush(stdout);

  char line[64];
  unsigned n = 0;
  for (;;) {
    int c = getchar();
    if (c == '\n') break;
    if (c >= 0 && n < sizeof(line) - 1) line[n++] = c;
  }
  line[n] = 0;
  char *space = strchr(line, ' ');
  size_t size = hi - lo;
  if (space) {
    *space = 0;
    size_t limit = strtoul(space + 1, NULL, 10);
    if (limit && limit < size) size = limit & ~7u;
  }
  printf("RUN %s heap=%u\n", line, (unsigned)size);
  paint_stack();

  mrb_state *mrb = mrb_open_with_custom_alloc((void *)lo, size);
  if (mrb == NULL || mrb->exc) {
    printf("FAIL mrb_open (%s) live=%u peak=%u failed=%u\n", mrb ? "exception" : "NULL",
           (unsigned)live, (unsigned)peak, (unsigned)failed);
    printf("DONE\n");
    for (;;) __wfi();
  }
  mrb_full_gc(mrb);
  report("after mrb_open+full_gc");

  struct RClass *hw = mrb_define_module(mrb, "HW");
  mrb_define_module_function(mrb, hw, "puts", hw_puts, MRB_ARGS_REQ(1));
  mrb_define_module_function(mrb, hw, "uart_write", hw_uart_write, MRB_ARGS_REQ(1));
  mrb_define_module_function(mrb, hw, "uart_read", hw_uart_read, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, hw, "listen", hw_listen, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, hw, "blinks", hw_blinks, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, hw, "edges", hw_edges, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, hw, "show", hw_show, MRB_ARGS_REQ(1));
  mrb_define_module_function(mrb, hw, "ticks_us", hw_ticks_us, MRB_ARGS_NONE());
  mrb_define_module_function(mrb, hw, "sleep_ms", hw_sleep_ms, MRB_ARGS_REQ(1));

  mrb_load_irep(mrb, app);
  report("after app load");
  if (!mrb->exc) {
    uint32_t t = time_us_32();
#ifdef FW_COMPILER
    if (strcmp(line, "eval") == 0) eval_on_device(mrb);
    else
#endif
    mrb_funcall(mrb, mrb_top_self(mrb), line, 0);
    printf("TIME %s us=%u\n", line, (unsigned)(time_us_32() - t));
  }
  if (mrb->exc) {
    mrb_value s = mrb_funcall(mrb, mrb_obj_value(mrb->exc), "inspect", 0);
    mrb->exc = NULL;
    printf("EXCEPTION %.*s\n", (int)RSTRING_LEN(s), RSTRING_PTR(s));
  }
  report("end");
  printf("rx_lost=%u edge_lost=%u\nDONE\n", (unsigned)rx_lost, (unsigned)edge_lost);
  for (;;) __wfi();
}
