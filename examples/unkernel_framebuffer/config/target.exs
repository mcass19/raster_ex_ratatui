import Config

# Nerves 2.0 orders the release's applications itself; there is no shoehorn.
config :nerves, application_sort: [init: [:nerves_runtime]]
config :nerves, :erlinit, update_clock: true

# The page's screen as a surface. This entry is what makes the application try
# the framebuffer at boot. The keys are RasterExRatatui.Framebuffer.Surface's:
#
#   * `scale:` - 2 turns the 640x480 screen into 53x30 cells of 12x16 pixels;
#     1 is 106x60 cells, small on the page
#   * `framebuffer_timeout:` - the page has the framebuffer from the start, and
#     `mix nerves.unkernel.run` (Node, no screen) never does, so a short wait
#   * `keyboard:` - true (default) reads the page's keyboard through evdev
#   * `touch:` - the page's pointer, an absolute tablet whose left button is
#     the finger: clicks and drags reach the dashboard as mouse events on cells.
#     The page sends the pointer to the tablet only while a program has it open
#   * `console:` - false: this kernel has no framebuffer console to detach
#   * `app_opts:` - for the dashboard: `frame_ms:` between two frames of the
#     Nerves tab's drawing (default 50)
config :unkernel_framebuffer, UnkernelFramebuffer.Surface,
  scale: 2,
  framebuffer_timeout: 5_000,
  touch: true,
  console: false
