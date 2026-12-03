defmodule UnkernelFramebuffer.SurfaceTest do
  use ExUnit.Case, async: false

  alias RasterExRatatui.Raster
  alias UnkernelFramebuffer.Surface

  @moduletag :tmp_dir
  @moduletag :capture_log

  # A fake of the page's screen as the README describes it, 640x480, at 32 bits
  # per pixel: the sysfs files the library reads and an empty file for /dev/fb0.
  setup %{tmp_dir: root} do
    graphics = Path.join(root, "sys/class/graphics/fb0")
    Enum.each([graphics, Path.join(root, "dev")], &File.mkdir_p!/1)
    File.write!(Path.join(graphics, "virtual_size"), "640,480\n")
    File.write!(Path.join(graphics, "bits_per_pixel"), "32\n")
    File.write!(Path.join(graphics, "stride"), "2560\n")
    File.write!(Path.join(root, "dev/fb0"), "")
    %{root: root}
  end

  defp written(root), do: File.stat!(Path.join(root, "dev/fb0")).size

  defp eventually(check, attempts \\ 100) do
    cond do
      check.() -> true
      attempts == 0 -> false
      true -> Process.sleep(20) && eventually(check, attempts - 1)
    end
  end

  test "puts the dashboard on the screen at the configured scale", %{root: root} do
    surface = start_supervised!({Surface, root: root, keyboard: false, scale: 2})
    raster = RasterExRatatui.Surface.raster(surface)

    assert Raster.size(raster) == {640, 480}
    assert Raster.grid_size(raster) == {53, 30}
    assert raster.format == RasterExRatatui.PixelFormat.XRGB8888
    assert eventually(fn -> written(root) == 2560 * 480 end)
  end

  test "the Nerves tab's frames keep coming, and a key switches to the Device tab", %{root: root} do
    surface =
      start_supervised!(
        {Surface, root: root, keyboard: false, scale: 2, app_opts: [frame_ms: 10]}
      )

    server = RasterExRatatui.Surface.server(surface)
    renders = fn -> ExRatatui.Runtime.snapshot(server).render_count end

    before = renders.()
    assert eventually(fn -> renders.() >= before + 5 end)

    RasterExRatatui.Surface.send_event(surface, %ExRatatui.Event.Key{code: "2", kind: "press"})
    assert eventually(fn -> renders.() > before + 5 end)

    # Only the once-a-second sample renders now.
    settled = renders.()
    Process.sleep(150)
    assert renders.() - settled <= 1
  end

  test "start_surface/1 runs it under the application's supervisor", %{root: root} do
    assert {:ok, surface} = UnkernelFramebuffer.start_surface(root: root, keyboard: false)
    assert Process.whereis(Surface) == surface
    assert eventually(fn -> written(root) == 2560 * 480 end)

    assert [{:undefined, ^surface, :worker, [Surface]}] =
             DynamicSupervisor.which_children(UnkernelFramebuffer.Panels)

    assert :ok = GenServer.stop(surface)
    assert DynamicSupervisor.which_children(UnkernelFramebuffer.Panels) == []
  end

  test "a missing framebuffer is an error and a log line, not a crash", %{root: root} do
    missing = Path.join(root, "nowhere")

    assert {:error, {:framebuffer, _reason}} =
             UnkernelFramebuffer.start_surface(root: missing, framebuffer_timeout: 0)

    assert DynamicSupervisor.which_children(UnkernelFramebuffer.Panels) == []
    assert Process.alive?(Process.whereis(UnkernelFramebuffer.Panels))
  end
end
