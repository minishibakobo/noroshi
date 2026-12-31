#include <string.h>
#include "mruby.h"
#include "mruby/array.h"
#include "mruby/class.h"
#include "mruby/data.h"
#include "mruby/presym.h"
#include "mruby/string.h"
#include "../lib/quirc/quirc.h"

typedef struct {
  struct quirc *quirc;
  int width;
  int height;
  /* here, as it has 4 KB and a stack may be small */
  struct quirc_code code;
} finder;

static void
finder_free(mrb_state *mrb, void *data)
{
  finder *f = (finder *)data;
  if (!f) return;
  if (f->quirc) quirc_destroy(f->quirc);
  mrb_free(mrb, f);
}

static const struct mrb_data_type finder_type = { "QRImage::Finder", finder_free };

/* open(width, height): takes the memory. Finder#initialize has checked the two. */
static mrb_value
finder_open(mrb_state *mrb, mrb_value self)
{
  mrb_int width, height;
  mrb_get_args(mrb, "ii", &width, &height);

  finder *f = (finder *)DATA_PTR(self);
  if (f) {
    mrb_data_init(self, NULL, &finder_type);
    finder_free(mrb, f);
  }
  f = (finder *)mrb_calloc(mrb, 1, sizeof(finder));
  mrb_data_init(self, f, &finder_type);
  f->width = (int)width;
  f->height = (int)height;
  f->quirc = quirc_new();
  if (!f->quirc || quirc_resize(f->quirc, f->width, f->height) < 0) {
    mrb_raise(mrb, E_RUNTIME_ERROR, "no memory for a picture of this size");
  }
  return mrb_nil_value();
}

static mrb_value
finder_find(mrb_state *mrb, mrb_value self)
{
  mrb_value picture;
  mrb_get_args(mrb, "S", &picture);

  finder *f = (finder *)mrb_data_get_ptr(mrb, self, &finder_type);
  if (!f) mrb_raise(mrb, E_ARGUMENT_ERROR, "uninitialized QRImage::Finder");
  size_t size = (size_t)f->width * (size_t)f->height;
  if ((size_t)RSTRING_LEN(picture) != size) {
    mrb_raise(mrb, E_ARGUMENT_ERROR, "picture must have width * height bytes");
  }
  memcpy(quirc_begin(f->quirc, NULL, NULL), RSTRING_PTR(picture), size);
  quirc_end(f->quirc);

  mrb_value codes = mrb_ary_new(mrb);
  int count = quirc_count(f->quirc);
  for (int i = 0; i < count; i++) {
    quirc_extract(f->quirc, i, &f->code);
    int side = f->code.size;
    if (side < 21 || side > QUIRC_MAX_GRID_SIZE) continue;

    int arena = mrb_gc_arena_save(mrb);
    mrb_value dots = mrb_str_new(mrb, NULL, (mrb_int)side * side);
    char *to = RSTRING_PTR(dots);
    for (int at = 0; at < side * side; at++) {
      to[at] = (f->code.cell_bitmap[at >> 3] >> (at & 7)) & 1;
    }
    mrb_ary_push(mrb, codes, dots);
    mrb_gc_arena_restore(mrb, arena);
  }
  return codes;
}

void
mrb_picoruby_qr_image_gem_init(mrb_state *mrb)
{
  struct RClass *module = mrb_define_module_id(mrb, MRB_SYM(QRImage));
  struct RClass *klass = mrb_define_class_under_id(mrb, module, MRB_SYM(Finder), mrb->object_class);
  MRB_SET_INSTANCE_TT(klass, MRB_TT_DATA);
  mrb_define_private_method_id(mrb, klass, MRB_SYM(open), finder_open, MRB_ARGS_REQ(2));
  mrb_define_method_id(mrb, klass, MRB_SYM(find), finder_find, MRB_ARGS_REQ(1));
}

void
mrb_picoruby_qr_image_gem_final(mrb_state *mrb)
{
}
