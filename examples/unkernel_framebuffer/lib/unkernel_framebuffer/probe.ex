defmodule UnkernelFramebuffer.Probe do
  @moduledoc """
  What the device gives a framebuffer surface, read the way `RasterExRatatui.Framebuffer.Surface` reads it. For IEx on a device whose display nobody has described yet:

      UnkernelFramebuffer.Probe.print()
      UnkernelFramebuffer.Probe.bars()

  `print/1` answers whether a surface can start: the framebuffer's geometry in sysfs and the pixel format it maps to, the kernel consoles that may draw over it, and each evdev device with what the library would use it for. `bars/1` answers what sysfs cannot: whether bytes written to `/dev/fb0` show on the screen, and in which channel order.

  Every function takes `root:` (where `/sys` and `/dev` are) and `input:` (the module standing in for `InputEvent`), which the tests point at a fake tree and a stub.
  """

  alias RasterExRatatui.Framebuffer
  alias RasterExRatatui.Input.Devices

  @bands [red: {255, 0, 0}, green: {0, 255, 0}, blue: {0, 0, 255}, white: {255, 255, 255}]

  @type report :: %{
          framebuffer: {:ok, map()} | {:error, term()},
          consoles: [{String.t(), String.t()}],
          input: [map()]
        }

  @doc """
  Reads the framebuffer, the kernel consoles, and the input devices.

    * `:framebuffer` is `{:ok, info}` with the library's `:width`, `:height`, `:bits_per_pixel`, and `:stride` plus the `:format` module they map to (`:unsupported` for a depth the library cannot pack), or the `{:error, reason}` a surface would stop with
    * `:consoles` lists `/sys/class/vtconsole/*`: a `"frame buffer device"` there is what the surface's `console:` option detaches
    * `:input` has one map per evdev device: `:path`, `:name`, `:role` (`:keyboard`, `:touch` for a touch panel or an absolute pointer, or `nil` for a device neither `RasterExRatatui.Input.Devices.keyboard_path/1` nor `touch_path/1` picks), its `:buttons` (the `btn_*` codes), its absolute `:axes` with their ranges, and whether it is `:relative` (a mouse)
  """
  @spec report(keyword()) :: report()
  def report(opts \\ []) do
    %{
      framebuffer: framebuffer(opts),
      consoles: consoles(opts),
      input: Enum.map(input(opts).enumerate(), &device/1)
    }
  end

  @doc """
  Prints `report/1` as text.
  """
  @spec print(keyword()) :: :ok
  def print(opts \\ []), do: opts |> report() |> format() |> IO.puts()

  @doc """
  A `report/1` as lines of text.

  ## Examples

      iex> report = %{
      ...>   framebuffer: {:ok, %{width: 640, height: 480, bits_per_pixel: 32, stride: 2560, format: RasterExRatatui.PixelFormat.XRGB8888}},
      ...>   consoles: [{"vtcon0", "(S) dummy device"}],
      ...>   input: [%{path: "/dev/input/event0", name: "keys", role: :keyboard, buttons: [], axes: %{}, relative: false}]
      ...> }
      iex> report |> UnkernelFramebuffer.Probe.format() |> String.split("\\n")
      [
        "fb0      640x480, 32 bpp, stride 2560 -> RasterExRatatui.PixelFormat.XRGB8888",
        "console  vtcon0: (S) dummy device",
        "input    /dev/input/event0 \\"keys\\" -> keyboard"
      ]

      iex> UnkernelFramebuffer.Probe.format(%{framebuffer: {:error, :enoent}, consoles: [], input: []})
      "fb0      not usable: :enoent\\nconsole  none\\ninput    none"
  """
  @spec format(report()) :: String.t()
  def format(report) do
    [framebuffer_line(report.framebuffer)]
    |> Kernel.++(lines("console", report.consoles, fn {name, text} -> "#{name}: #{text}" end))
    |> Kernel.++(lines("input", report.input, &device_line/1))
    |> Enum.join("\n")
  end

  @doc """
  Fills the framebuffer with four horizontal bands, from the top: red, green, blue, white, written straight to `/dev/<name>` in the byte order the library uses for its depth.

  Bands in that order mean the device shows plain writes and agrees on the channel order. Red and blue swapped means the framebuffer is BGR where the library writes RGB; nothing on the screen means it needs more than a write (a flush, or the DRM device).

  A running surface repaints only the cells that change, so the bands stay under it in patches: stop it first (`GenServer.stop(UnkernelFramebuffer.Surface)`) or read the result before starting it.
  """
  @spec bars(keyword()) :: :ok | {:error, term()}
  def bars(opts \\ []) do
    name = Keyword.get(opts, :framebuffer, "fb0")

    with {:ok, fb} <- Framebuffer.open(name, Keyword.take(opts, [:root])),
         {:ok, frame} <- frame(fb.info) do
      result = Framebuffer.write(fb, {:frame, frame})
      Framebuffer.close(fb)
      result
    end
  end

  @doc """
  The frame `bars/1` writes for a framebuffer's geometry: `width * height` pixels with no row padding, or `{:error, :unsupported}` for a depth other than 16 or 32 bits.

  ## Examples

      iex> {:ok, frame} = UnkernelFramebuffer.Probe.frame(%{width: 2, height: 4, bits_per_pixel: 32})
      iex> for <<b, g, r, _x <- frame>>, do: {r, g, b}
      [{255, 0, 0}, {255, 0, 0}, {0, 255, 0}, {0, 255, 0}, {0, 0, 255}, {0, 0, 255}, {255, 255, 255}, {255, 255, 255}]

      iex> {:ok, frame} = UnkernelFramebuffer.Probe.frame(%{width: 1, height: 4, bits_per_pixel: 16})
      iex> for <<pixel::little-16 <- frame>>, do: pixel
      [0xF800, 0x07E0, 0x001F, 0xFFFF]

      iex> UnkernelFramebuffer.Probe.frame(%{width: 1, height: 4, bits_per_pixel: 24})
      {:error, :unsupported}
  """
  @spec frame(%{width: pos_integer(), height: pos_integer(), bits_per_pixel: pos_integer()}) ::
          {:ok, binary()} | {:error, :unsupported}
  def frame(%{bits_per_pixel: bpp}) when bpp not in [16, 32], do: {:error, :unsupported}

  def frame(%{width: width, height: height, bits_per_pixel: bpp}) do
    band = div(height, length(@bands))

    rows =
      for {{_name, rgb}, index} <- Enum.with_index(@bands) do
        # The last band takes the rows the division left over.
        rows = if index == length(@bands) - 1, do: height - band * index, else: band
        :binary.copy(:binary.copy(pixel(rgb, bpp), width), rows)
      end

    {:ok, IO.iodata_to_binary(rows)}
  end

  # XRGB8888 and RGB565 as a little-endian framebuffer holds them.
  defp pixel({r, g, b}, 32), do: <<b, g, r, 0>>

  defp pixel({r, g, b}, 16),
    do: <<Bitwise.bsl(div(r, 8), 11) + Bitwise.bsl(div(g, 4), 5) + div(b, 8)::little-16>>

  defp framebuffer(opts) do
    name = Keyword.get(opts, :framebuffer, "fb0")

    with {:ok, info} <- Framebuffer.info(name, Keyword.take(opts, [:root])) do
      format =
        case Framebuffer.format_for(info) do
          {:ok, format} -> format
          {:error, :unsupported} -> :unsupported
        end

      {:ok, Map.put(info, :format, format)}
    end
  end

  defp consoles(opts) do
    root = Keyword.get(opts, :root, "/")

    for path <- [root, "sys/class/vtconsole/*/name"] |> Path.join() |> Path.wildcard() do
      {path |> Path.dirname() |> Path.basename(), path |> File.read!() |> String.trim()}
    end
  end

  defp input(opts), do: Keyword.get(opts, :input, InputEvent)

  defp device({path, info} = device) do
    keys = Keyword.get(info.report_info, :ev_key, [])
    axes = Keyword.get(info.report_info, :ev_abs, [])

    role =
      cond do
        Devices.keyboard_path([device]) == path -> :keyboard
        Devices.touch_path([device]) == path -> :touch
        true -> nil
      end

    %{
      path: path,
      name: Map.get(info, :name, ""),
      role: role,
      # Codes input_event has no name for arrive as integers.
      buttons:
        for(code <- keys, is_atom(code), match?("btn_" <> _, Atom.to_string(code)), do: code),
      axes: Map.new(axes, fn {code, range} -> {code, {range[:min], range[:max]}} end),
      relative: Keyword.has_key?(info.report_info, :ev_rel)
    }
  end

  defp framebuffer_line({:ok, info}) do
    "fb0      #{info.width}x#{info.height}, #{info.bits_per_pixel} bpp, stride #{info.stride} -> #{inspect(info.format)}"
  end

  defp framebuffer_line({:error, reason}), do: "fb0      not usable: #{inspect(reason)}"

  defp lines(label, [], _line), do: [String.pad_trailing(label, 9) <> "none"]

  defp lines(label, items, line),
    do: Enum.map(items, &(String.pad_trailing(label, 9) <> line.(&1)))

  defp device_line(device) do
    details =
      [
        device.buttons != [] && "buttons #{Enum.join(device.buttons, " ")}",
        device.axes != %{} && "axes #{axes_text(device.axes)}",
        device.relative && "relative"
      ]
      |> Enum.filter(& &1)
      |> Enum.join(", ")

    role = device.role || "unused"
    suffix = if details == "", do: "", else: " (#{details})"
    "#{device.path} #{inspect(device.name)} -> #{role}#{suffix}"
  end

  defp axes_text(axes) do
    axes
    |> Enum.sort()
    |> Enum.map_join(" ", fn {code, {min, max}} -> "#{code} #{min}..#{max}" end)
  end
end
