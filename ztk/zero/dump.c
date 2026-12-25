// Writes one view of a baked chart as a list of shapes for a canvas:
//   dump TREE LON LAT ZOOM W H SCHEME OUT
// Each line: KIND COLOR ALPHA A B {path}
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "tile57.h"
static FILE *f; static long n[4], pts;
static void path(const tile57_rings *r, int close) {
  fputc('{', f);
  for (uint32_t k = 0; k < r->ring_count; k++) {
    uint32_t a = r->ring_starts[k], b = k + 1 < r->ring_count ? r->ring_starts[k+1] : r->n;
    if (b < a + 2) continue;
    for (uint32_t i = a; i < b; i++) { fprintf(f, "%s%.1f %.1f", i == a ? "M" : i == a + 1 ? "L" : " ", r->pts[i].x, r->pts[i].y); pts++; }
    if (close) fputc('Z', f);
  }
  fputs("}\n", f);
}
static void fill(void *c, const tile57_rings *r, tile57_color k, int eo) { n[0]++; fprintf(f, "f #%06x %.3f %d 0 ", k >> 8, (k & 255) / 255.0, eo); path(r, 1); }
static void stroke(void *c, const tile57_rings *r, float w, float on, float off, tile57_color k) { n[1]++; if (on > 0) fprintf(f, "s #%06x %.3f %.2f {%.0f %.0f} ", k >> 8, (k & 255) / 255.0, w, on < 1 ? 1 : on, off < 1 ? 1 : off); else fprintf(f, "s #%06x %.3f %.2f {} ", k >> 8, (k & 255) / 255.0, w); path(r, 0); }
static void pattern(void *c, const tile57_rings *r, uint32_t w, uint32_t h, const uint8_t *p) { n[2]++; }
static void glyphs(void *c, const tile57_rings *r, tile57_color k, tile57_color halo, float hw) {
  n[3]++; fprintf(f, "t #%06x %.3f %.2f #%06x ", k >> 8, (k & 255) / 255.0, (halo & 255) ? hw : 0.0, halo >> 8); path(r, 1); }
int main(int argc, char **argv) {
  tile57_error e = {0}; tile57_compose *c = 0; uint32_t cells = 0; tile57_mariner m;
  if (tile57_compose_tree(argv[1], &c, &cells, &e)) { fprintf(stderr, "no tree\n"); return 1; }
  tile57_mariner_defaults(&m); m.scheme = atoi(argv[7]);
  f = fopen(argv[8], "w");
  tile57_canvas_cb cb = {0, fill, stroke, pattern, glyphs};
  int rc = tile57_compose_canvas(c, atof(argv[2]), atof(argv[3]), atof(argv[4]), atoi(argv[5]), atoi(argv[6]), &m, &cb, &e);
  fclose(f);
  printf("rc=%d charts=%u fills=%ld lines=%ld patterns=%ld words=%ld points=%ld\n", rc, cells, n[0], n[1], n[2], n[3], pts);
  if (argc > 9) { uint8_t *o; size_t l; if (!tile57_compose_png(c, atof(argv[2]), atof(argv[3]), atof(argv[4]), atoi(argv[5]), atoi(argv[6]), &m, &o, &l, &e)) { FILE *p = fopen(argv[9], "wb"); fwrite(o, 1, l, p); fclose(p); } }
  return rc;
}
