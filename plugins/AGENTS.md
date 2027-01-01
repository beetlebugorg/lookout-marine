# The plugins that come with Lookout

Each directory is a plugin, and `common/` is what more than one of them needs.
The laylines and the module `lookout` are in `ztk/plugins/`. `ztk/plugins/README.md` is the map.

## What must stay true

- **An identity a fixture invents uses MID 899**, which is unallocated, so no
  real vessel can hold it; an aid uses 99 then 899 then four digits. An
  identity quoted from a published reference keeps its real value and carries
  a comment naming the source. See `plugins/nmea0183/fixtures.zig`.
- **Nothing wakes without something to do.** A plugin is called when data
  arrives, and at the exact moment one of its values stops counting. When
  nothing can expire, nothing is armed.

## The trap that keeps returning

`zig build` does not build the plugins. `sh ztk/plugins/build.sh` does, and the
wasm in `ztk/app/guests/` goes into the same commit. Stale wasm has sent this
project chasing a phantom bug more than once.
