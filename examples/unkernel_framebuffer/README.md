# Unkernel framebuffer

An ExRatatui app on a Nerves device that is a browser tab: the Nerves mark drawing itself on a canvas, and a second tab about the device. [nerves_system_unkernel](https://github.com/SteffenDE/nerves_system_unkernel) boots Nerves firmware on Linux compiled to WebAssembly, under an aarch64 emulator; its page gives the device a 640×480 `/dev/fb0` and evdev input, the two things `RasterExRatatui.Framebuffer.Surface` needs.

**Status: runs in a browser.** The dashboard comes up on the Screen panel about a second after IEx, on a 640×480, 32-bit framebuffer that takes plain writes in the library's XRGB8888 byte order, and the page's keyboard reaches it through evdev. The same app also runs in the page's console. The pointer is read (the page's tablet, as touch) but does nothing with the system's v0.2.0: its page sends every position as the bottom-right corner, which is in the margin beside the grid. The page on the system's `main` sends the real position, and with that change applied to the page clicks and drags reach the dashboard; the next release should carry it.

## What is here

| File | What |
| --- | --- |
| `mix.exs` | A Nerves 2.0 project with one target, `:unkernel`; the system is a GitHub dependency at a release tag, and brings the `mix nerves.unkernel.*` tasks |
| `config/target.exs` | The surface's options: `scale: 2` (53×30 cells), a short `framebuffer_timeout:`, `touch: true` for the page's pointer |
| `lib/unkernel_framebuffer/surface.ex` | The whole surface: one `use RasterExRatatui.Framebuffer.Surface` |
| `lib/unkernel_framebuffer/dashboard.ex` | The app: a tab bar that takes keys and clicks, and two tabs |
| `lib/unkernel_framebuffer/dashboard/nerves.ex` | The Nerves tab: the mark drawn by two pens on a braille canvas, as a function of time |
| `lib/unkernel_framebuffer/logo.ex` | The mark as two pen strokes, and the order in which a canvas's dots are inked |
| `lib/unkernel_framebuffer/dashboard/device.ex` | The Device tab: the panel as the surface read it, a sparkline that moves once a second, the last key and pointer event |
| `lib/unkernel_framebuffer/probe.ex` | `print/0` and `bars/0`, for IEx on the device |
| `lib/unkernel_framebuffer/application.ex` | Tries the surface once after boot, from a task, so a missing framebuffer is a log line and not a reboot |
| `rel/vm.args.eex` | The Nerves default with `-mode interactive`, which boots faster under emulation |
| `site.exs` | Packs the firmware and the system's boot page into a static site, for GitHub Pages |

## Needs

- Erlang/OTP 29 and Elixir 1.19 or later, with the `nerves_bootstrap` archive (`mix archive.install hex nerves_bootstrap`). `mix firmware` stops with a message when the host's OTP release is not the system's.
- `fwup`.
- `mkfs.erofs` with zstd, from erofs-utils. Debian trixie's (1.8.6) has it and Ubuntu 24.04's (1.7) does not; `mkfs.erofs --help` lists the compressors. The system's repository has a Docker wrapper for hosts without one, `ci/mkfs.erofs`.
- Node.js 24 or later, for the tasks that boot the firmware (`mise use node@24` in this directory).
- A browser with JSPI: Chrome or Edge 137+, Firefox 153+, Safari 27+.

`EX_RATATUI_BUILD` must be unset, as everywhere outside the ex_ratatui checkout: with it the NIF builds from source for the host.

## Build and run

```sh
export MIX_TARGET=unkernel
mix deps.get                 # also downloads the prebuilt system, about 180 MB, once
mix firmware
mix nerves.unkernel.serve    # prints a URL, http://127.0.0.1:8080/ by default
```

Open the URL with `?screen=large` added. The page shows the device's console (IEx on `hvc0`) and, while a program uses the display, a Screen panel. Keys go to the screen when it has the focus, and to the console otherwise.

`mix nerves.unkernel.run` boots the same firmware in the terminal instead, on Node, with no screen: the surface logs that there is no framebuffer and IEx comes up. `Ctrl-]` quits.

## On the device

The console shows the surface starting, a second or so after the IEx prompt:

```
RasterExRatatui.Framebuffer.Surface: fb0 %{width: 640, height: 480, bits_per_pixel: 32, stride: 2560} as RasterExRatatui.PixelFormat.XRGB8888 at scale 2, console unbind: :skipped
RasterExRatatui.Input.Devices: reading the keyboard at /dev/input/event0
RasterExRatatui.Input.Devices: reading the touch panel at /dev/input/event2
```

A click on the Screen panel gives it the focus: keys then go to the app instead of the console. `tab`, `1`, and `2` switch tabs, `space` draws the mark again, `q` quits (and the surface starts the app again). With a page that sends the pointer's position (see the status above), a click on a tab's title switches to it, a click on the Nerves tab replays the drawing, and the Device tab's input pane shows clicks and drags as `down`, `drag`, and `up` on a cell.

The drawing is paced by the clock, not by frames: on a slow host it shows fewer frames of the same three seconds. `app_opts: [frame_ms: 100]` on the surface asks for fewer still.

What the page gives the device, from the kernel's `kwinput` driver:

| Device | What | Read as |
| --- | --- | --- |
| `/dev/input/event0` | keyboard, every key code | the keyboard |
| `/dev/input/event1` | relative mouse | nothing |
| `/dev/input/event2` | absolute tablet, `abs_x`/`abs_y` over 0..32767 with a mouse's buttons, like QEMU's usb-tablet | the touch panel (`touch: true`): the left button is the finger |

The page sends the pointer to the tablet only while a program has it open, and to the mouse otherwise, so without `touch: true` the pointer does nothing. The kernel has no framebuffer console, hence `console: false`.

`UnkernelFramebuffer.Probe` reads all of this from the device, for the day the page changes:

```elixir
UnkernelFramebuffer.Probe.print()                 # the framebuffer, the consoles, each input device and its role
GenServer.stop(UnkernelFramebuffer.Surface)
UnkernelFramebuffer.Probe.bars()                  # red, green, blue, white bands, straight to /dev/fb0
UnkernelFramebuffer.start_surface()               # the dashboard again; takes the surface's options
UnkernelFramebuffer.start_surface(scale: 1)       # 106×60 cells, after stopping the one running
```

## The console instead of the screen

The same app runs with no raster at all, in the page's console:

```elixir
UnkernelFramebuffer.run()
```

This is ex_ratatui's local transport on `hvc0`, drawn by the page's terminal, with the terminal's keys.

## As a static site

The device needs no server: the firmware packs into two static files that the boot page reads, so a page on GitHub Pages boots it in the visitor's tab. The `Site` workflow of this repository publishes this example at <https://mcass19.github.io/raster_ex_ratatui/>.

```sh
MIX_TARGET=unkernel mix firmware
elixir site.exs                  # writes _site/
```

`_site/` holds the packed firmware (about 25 MiB, the blocks a boot reads first), the system's boot page as `run.html` with its modules, the unkernel web SDK, and an `index.html` that goes straight to `run.html?extents=firmware/unkernel_framebuffer&screen=large`. Any static server that answers Range requests serves it; a browser wants `localhost` or https.

`--host-tools DIR` takes the boot page and the packing tools from the `priv/host` of a nerves_system_unkernel checkout instead of the dependency's. The workflow uses it to publish with a page that sends the pointer's position, which v0.2.0's does not (see the status above); the kernel and the SDK are the same.

## On the host

```sh
MIX_TARGET=host mix test
MIX_TARGET=host iex -S mix    # then UnkernelFramebuffer.run()
```

The tests run the surface against a fake sysfs and `/dev/fb0` under a temporary directory, 640×480 at 32 bits, and the probe against that and a stub of `InputEvent`.

## What to expect

Everything in the device runs under CPU emulation: the system's own notes put a Phoenix LiveView at about 27 seconds from page load to connected. The Nerves tab repaints only the cells its pens are on, twenty times a second at most, and nothing while the mark rests. The Showcase of `rpi_framebuffer` (a spinning `Viewport3D`, photos) would be the next thing to try, and the slow one.

The mark is the [Nerves Project](https://nerves-project.org)'s logo, traced from the artwork in its repository and used to say what the device runs. This is a community demo; Nerves and the Nerves logo are trademarks of the Nerves Project Authors. The boot log says the same.
