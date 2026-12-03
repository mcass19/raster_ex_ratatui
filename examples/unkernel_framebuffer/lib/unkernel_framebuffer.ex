defmodule UnkernelFramebuffer do
  @moduledoc """
  An ExRatatui app (`UnkernelFramebuffer.Dashboard`) on the screen of a Nerves device that is a browser tab: [nerves_system_unkernel](https://github.com/SteffenDE/nerves_system_unkernel) boots the firmware on Linux compiled to WebAssembly, and its page gives the device a 640×480 `/dev/fb0` and an evdev keyboard, which is all `RasterExRatatui.Framebuffer.Surface` asks for.

  At boot the application tries the framebuffer once (`start_surface/1`) and logs what it found; the device reaches IEx either way. From IEx on the device:

      UnkernelFramebuffer.Probe.print()     # what the device has
      UnkernelFramebuffer.Probe.bars()      # raw colour bands on /dev/fb0
      UnkernelFramebuffer.start_surface()   # the dashboard on the screen
      UnkernelFramebuffer.run()             # the dashboard in the console instead

  On a laptop only the last one applies: `iex -S mix`, then `UnkernelFramebuffer.run()`.
  """

  require Logger

  @doc """
  Whose work this is, for the boot log and the README: the example draws the Nerves logo, which is the Nerves project's.

  ## Examples

      iex> UnkernelFramebuffer.notice()
      "A community demo. Nerves and the Nerves logo are trademarks of the Nerves Project Authors."
  """
  @spec notice() :: String.t()
  def notice do
    "A community demo. Nerves and the Nerves logo are trademarks of the Nerves Project Authors."
  end

  @doc """
  Starts `UnkernelFramebuffer.Surface` under the application's `UnkernelFramebuffer.Panels` supervisor, with the options of `config/target.exs` and `opts` over them.

  The surface is a `:temporary` child: when the framebuffer is missing or the surface dies, the reason is returned or logged and the device stays up, so the cause can be looked at from IEx and the surface started again. `GenServer.stop(UnkernelFramebuffer.Surface)` takes it down.
  """
  @spec start_surface(keyword()) :: DynamicSupervisor.on_start_child()
  def start_surface(opts \\ []) do
    opts =
      :unkernel_framebuffer
      |> Application.get_env(UnkernelFramebuffer.Surface, [])
      |> Keyword.merge(opts)
      |> Keyword.put_new(:name, UnkernelFramebuffer.Surface)

    spec = Supervisor.child_spec({UnkernelFramebuffer.Surface, opts}, restart: :temporary)

    with {:error, reason} = error <-
           DynamicSupervisor.start_child(UnkernelFramebuffer.Panels, spec) do
      Logger.warning(
        "UnkernelFramebuffer: no surface (#{inspect(reason)}). UnkernelFramebuffer.Probe.print() shows what the device has."
      )

      error
    end
  end

  @doc """
  Runs the dashboard in the current terminal and returns when it stops (`q`).

  `opts` go to `UnkernelFramebuffer.Dashboard.start_link/1`: the runtime's options (`:name`, `:test_mode`).
  """
  @spec run(keyword()) :: :ok
  def run(opts \\ []) do
    {:ok, pid} = UnkernelFramebuffer.Dashboard.start_link(opts)
    ref = Process.monitor(pid)

    receive do
      {:DOWN, ^ref, :process, ^pid, _reason} -> :ok
    end
  end
end
