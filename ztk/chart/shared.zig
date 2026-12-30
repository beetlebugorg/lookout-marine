//! The textures that the core draws into and that ztk shows, with no copy
//! (`lookout_texture` of the core, `Texture` in `text/external.zig` of ztk).
//! With Metal, the core and ztk both draw with the default device, so a
//! texture of one is a texture of the other. With Vulkan on Linux each has a
//! device of its own, and ztk imports the memory of the image.
//!
//! The ring has three textures: one that ztk shows, one on its way to the
//! render thread, and one that the core draws. The core gets a texture only
//! when ztk has given it back (`Texture.idle`). The call of the core returns
//! when the GPU has drawn, so ztk gets no half drawn frame.

const std = @import("std");
const builtin = @import("builtin");
const ztk = @import("ztk");
const c = @import("core.zig");

/// The systems where the core makes such a texture. The renderer of ztk can
/// still refuse it, as the CPU renderer of X11 does (`Ring.refused`).
pub const available = builtin.os.tag.isDarwin() or builtin.os.tag == .linux;

/// One texture as ztk has it. Its own memory: ztk can have the reference
/// longer than the ring and the core live.
const Shown = struct {
    tex: ztk.external.Texture,
    handle: c.TextureHandle,

    fn free(t: *ztk.external.Texture) void {
        const s: *Shown = @fieldParentPtr("tex", t);
        c.lookout_texture_handle_free(&s.handle);
        std.heap.c_allocator.destroy(s);
    }
};

const Slot = struct { core: *c.Texture, shown: *Shown };

pub const Ring = struct {
    slots: [3]Slot,
    w: u32,
    h: u32,

    /// Three textures of the current size of the core, or null when it
    /// cannot share one with ztk.
    pub fn create(h: *c.Handle) ?Ring {
        var r: Ring = .{ .slots = undefined, .w = 0, .h = 0 };
        for (&r.slots, 0..) |*s, i| {
            s.* = newSlot(h) orelse {
                for (r.slots[0..i]) |o| freeSlot(h, o);
                return null;
            };
        }
        r.w = r.slots[0].shown.handle.width;
        r.h = r.slots[0].shown.handle.height;
        return r;
    }

    /// Call it before `lookout_close`. A texture that ztk still shows lives
    /// until ztk gives it back.
    pub fn destroy(r: *Ring, h: *c.Handle) void {
        for (r.slots) |s| freeSlot(h, s);
        r.* = undefined;
    }

    /// True when the renderer of ztk could not show a texture. The program
    /// must copy then.
    pub fn refused(r: *const Ring) bool {
        for (&r.slots) |*s| if (s.shown.tex.refused.load(.acquire)) return true;
        return false;
    }

    pub const Drew = union(enum) {
        frame: *ztk.external.Texture,
        no_frame,
        /// It would be the last one again (`lookout_set_keeps_picture`).
        same,
        /// ztk still has each texture.
        busy,
        failed,
    };

    /// Draws a frame of the core. It returns when the GPU has drawn it.
    pub fn draw(r: *Ring, h: *c.Handle) Drew {
        const s = for (&r.slots) |*s| {
            if (s.shown.tex.idle()) break s;
        } else return .busy;
        return switch (c.lookout_render_texture(h, s.core)) {
            1 => .{ .frame = &s.shown.tex },
            0 => .no_frame,
            2 => .same,
            else => .failed,
        };
    }
};

fn newSlot(h: *c.Handle) ?Slot {
    const t = c.lookout_texture_create(h) orelse return null;
    const s = std.heap.c_allocator.create(Shown) catch {
        c.lookout_texture_destroy(h, t);
        return null;
    };
    const ok = c.lookout_texture_get_handle(h, t, &s.handle) == 1;
    if (ok) if (handleOf(&s.handle)) |o| {
        s.tex = .init(s.handle.width, s.handle.height, o, Shown.free);
        return .{ .core = t, .shown = s };
    };
    if (ok) c.lookout_texture_handle_free(&s.handle);
    std.heap.c_allocator.destroy(s);
    c.lookout_texture_destroy(h, t);
    return null;
}

/// The handle of the core as ztk takes it.
fn handleOf(h: *const c.TextureHandle) ?ztk.external.Texture.Handle {
    return switch (h.kind) {
        1 => .{ .metal = h.metal orelse return null },
        2 => .{ .vulkan = .{ .fd = h.fd, .size = h.size, .memory_type = h.memory_type, .dedicated = h.dedicated != 0, .device = h.device, .driver = h.driver } },
        else => null,
    };
}

fn freeSlot(h: *c.Handle, s: Slot) void {
    s.shown.tex.release();
    c.lookout_texture_destroy(h, s.core);
}
