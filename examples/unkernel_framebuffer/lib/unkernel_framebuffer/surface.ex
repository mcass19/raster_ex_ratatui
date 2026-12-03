defmodule UnkernelFramebuffer.Surface do
  @moduledoc """
  The page's screen: `/dev/fb0` for pixels, the page's keyboard for input, the size and depth read from sysfs at start.

  `config :unkernel_framebuffer, UnkernelFramebuffer.Surface` in `config/target.exs` holds the options, all of `RasterExRatatui.Framebuffer.Surface`'s. `UnkernelFramebuffer.start_surface/1` starts it.
  """

  use RasterExRatatui.Framebuffer.Surface, app: UnkernelFramebuffer.Dashboard
end
