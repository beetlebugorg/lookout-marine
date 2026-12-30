//! The symbol of the chart that a point of the screen is on.
//!
//! It reads the picture that is on the screen, so the answer is what a person sees: the
//! size, the turn, and the order of the symbols are those of the renderer.

const std = @import("std");
const ct = @import("charttable");
const scene = ct.scene;
const camera = ct.camera;

/// What of a style layer counts as a symbol: one sign at one place. Depths are signs for
/// the renderer too, and so are the parts of a line.
fn single(layer: *const ct.style.Layer) bool {
    if (layer.kind != .symbol) return false;
    if (layer.source_layer) |s| if (std.mem.eql(u8, s, "soundings")) return false;
    const placed = layer.resolved("symbol-placement") orelse return true;
    return switch (placed) {
        .constant => |v| switch (v) {
            .string => |s| std.mem.eql(u8, s, "point"),
            else => true,
        },
        .expression => false,
    };
}

/// The true place of the top symbol under the point (x, y) of the screen, or null.
pub fn under(m: *const ct.map_object.Map, x: f32, y: f32) ?camera.Vec2 {
    const built = if (m.built) |*b| b else return null;
    const style = if (m.style) |*s| s else return null;
    if (!m.has_coverage) return null;
    var top: ?Found = null;
    for (built.ranges) |r| {
        if (r.prim != .quads or r.kind != .symbol or r.atlas != .sprite) continue;
        if (r.paint_key >= style.layers.len or !single(&style.layers[r.paint_key])) continue;
        // The ranges are in the order of the drawing, so a later one is on top.
        if (inRange(built.quads[r.first..][0..r.count], m, x, y)) |f| top = f;
    }
    const f = top orelse return null;
    return .{ .x = @mod(m.cov_origin.x + f.x, 1.0), .y = m.cov_origin.y + f.y };
}

const Found = struct { x: f64, y: f64 };

fn inRange(quads: []const scene.Quad, m: *const ct.map_object.Map, x: f32, y: f32) ?Found {
    const cam = m.cam;
    const zoom = scene.zq(cam.zoom);
    const o = m.cov_origin;
    // A step of the scene on the screen. The map is flat, so two points give all others.
    const at0 = cam.worldToScreen(o);
    const unit = 1.0 / cam.worldToPx();
    const atx = cam.worldToScreen(.{ .x = o.x + unit, .y = o.y });
    const aty = cam.worldToScreen(.{ .x = o.x, .y = o.y + unit });
    const rot = cam.rotSinCos();
    const size: f64 = m.size_scale;
    var top: ?Found = null;
    var i: usize = 0;
    while (i + 6 <= quads.len) : (i += 6) {
        const q = quads[i];
        if (zoom < q.zmin or zoom > q.zmax) continue;
        const px = @as(f64, q.x) / unit;
        const py = @as(f64, q.y) / unit;
        // From the place of the symbol to the pointer
        var dx = x - (at0.x + px * (atx.x - at0.x) + py * (aty.x - at0.x));
        var dy = y - (at0.y + px * (atx.y - at0.y) + py * (aty.y - at0.y));
        if (@abs(dx) > farthest or @abs(dy) > farthest) continue;
        dx /= size;
        dy /= size;
        if (q.flags & 1 != 0) {
            // The symbol turns with the chart, so the way to it turns back.
            const s: f64 = rot[0];
            const c: f64 = rot[1];
            const bx = dx * c + dy * s;
            dy = dy * c - dx * s;
            dx = bx;
        }
        if (inside(quads[i..][0..3], dx, dy) or inside(quads[i + 3 ..][0..3], dx, dy)) top = .{ .x = q.x, .y = q.y };
    }
    return top;
}

/// No symbol reaches farther from its place than this, in points.
const farthest = 400;

fn inside(t: *const [3]scene.Quad, x: f64, y: f64) bool {
    var plus = false;
    var minus = false;
    for (0..3) |i| {
        const a = t[i];
        const b = t[(i + 1) % 3];
        const side = (@as(f64, b.ox) - a.ox) * (y - a.oy) - (@as(f64, b.oy) - a.oy) * (x - a.ox);
        if (side > 0) plus = true;
        if (side < 0) minus = true;
    }
    return !(plus and minus) and (plus or minus);
}

test inside {
    const at = struct {
        fn at(x: f32, y: f32) scene.Quad {
            var q = std.mem.zeroes(scene.Quad);
            q.ox = x;
            q.oy = y;
            return q;
        }
    }.at;
    const t = [3]scene.Quad{ at(-10, -20), at(10, -20), at(10, 0) };
    try std.testing.expect(inside(&t, 5, -15));
    try std.testing.expect(!inside(&t, -5, -5));
    try std.testing.expect(!inside(&t, 11, -10));
    // A triangle with no area is under no point.
    const none = [3]scene.Quad{ at(0, 0), at(0, 0), at(0, 0) };
    try std.testing.expect(!inside(&none, 0, 0));
}
