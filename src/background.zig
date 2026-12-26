//! Puts the calling thread behind the window: the work on it still takes
//! each core that is free, and the picture and the hand go first. On Linux
//! the threads that it starts inherit this. On macOS and Windows they do
//! not, and tile57 hands the rank on to its workers (`src/rank.zig` there).

const builtin = @import("builtin");

const c = struct {
    extern "c" fn setpriority(which: c_int, who: c_uint, prio: c_int) c_int;
    extern "c" fn pthread_set_qos_class_self_np(class: c_uint, relative: c_int) c_int;
    extern "kernel32" fn GetCurrentThread() callconv(.winapi) *anyopaque;
    extern "kernel32" fn SetThreadPriority(thread: *anyopaque, priority: c_int) callconv(.winapi) c_int;
};

pub fn enter() void {
    const tag = builtin.os.tag;
    // The number 0 is this thread alone.
    if (comptime tag == .linux) _ = c.setpriority(0, 0, 10);
    // The last place in QOS_CLASS_DEFAULT. QOS_CLASS_UTILITY goes to the slow
    // cores: on an M1 it prepared a quarter of the charts in the same time, and
    // the window was no quicker for it.
    if (comptime tag.isDarwin()) _ = c.pthread_set_qos_class_self_np(0x15, -15);
    // THREAD_PRIORITY_BELOW_NORMAL
    if (comptime tag == .windows) _ = c.SetThreadPriority(c.GetCurrentThread(), -1);
}
