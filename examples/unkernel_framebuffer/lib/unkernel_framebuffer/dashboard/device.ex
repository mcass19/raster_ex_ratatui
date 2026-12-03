defmodule UnkernelFramebuffer.Dashboard.Device do
  @moduledoc """
  The Device tab: what the panel is, a sparkline of the BEAM's work that moves once a second, and the last key and pointer event that arrived.

  Each part answers one question about a new device: the first pane shows what the surface read from sysfs, the sparkline that frames keep arriving, the input pane that evdev events reach the app.
  """

  alias ExRatatui.Event.Key
  alias ExRatatui.Event.Mouse
  alias ExRatatui.Layout
  alias ExRatatui.Layout.Rect
  alias ExRatatui.Style
  alias ExRatatui.Widgets.Block
  alias ExRatatui.Widgets.Paragraph
  alias ExRatatui.Widgets.Sparkline

  @history 200

  @type t :: %__MODULE__{
          ticks: non_neg_integer(),
          total: non_neg_integer(),
          load: [non_neg_integer()],
          key: Key.t() | nil,
          pointer: Mouse.t() | nil
        }

  defstruct ticks: 0, total: 0, load: [], key: nil, pointer: nil

  @doc """
  The tab's state at start: nothing seen yet, and the reductions counted from now.
  """
  @spec init() :: t()
  def init, do: %__MODULE__{total: reductions()}

  @doc """
  One second later: another sample of the reductions the BEAM did since the last one.
  """
  @spec tick(t()) :: t()
  def tick(%__MODULE__{} = device) do
    total = reductions()
    load = Enum.take([total - device.total | device.load], @history)
    %{device | ticks: device.ticks + 1, total: total, load: load}
  end

  @doc """
  The widgets of the tab in `body`, for the `surface:` map a `RasterExRatatui` surface gives the app (`nil` in a terminal).
  """
  @spec render(t(), Rect.t(), map() | nil) :: [{struct(), Rect.t()}]
  def render(%__MODULE__{} = device, %Rect{} = body, panel) do
    [header, load, input] =
      Layout.split(body, :vertical, [{:length, 5}, {:fill, 1}, {:length, 4}])

    [
      {%Paragraph{
         text: panel_text(panel) <> "\nup      #{device.ticks} s",
         block: pane(" panel ", :light_cyan)
       }, header},
      {%Sparkline{
         # Newest sample on the right, as many as the pane is wide.
         data: device.load |> Enum.take(max(load.width - 2, 0)) |> Enum.reverse(),
         style: %Style{fg: :light_green},
         block: pane(" reductions per second ", :dark_gray)
       }, load},
      {%Paragraph{
         text: "key      #{key_text(device.key)}\npointer  #{pointer_text(device.pointer)}",
         block: pane(" input ", :dark_gray)
       }, input}
    ]
  end

  @doc """
  The two lines describing the panel, from the `surface:` map of a surface, or a terminal (`nil`).

  ## Examples

      iex> panel = %{size: {640, 480}, format: RasterExRatatui.PixelFormat.XRGB8888, scale: 2, grid_size: {53, 30}, cell_size: {12, 16}}
      iex> UnkernelFramebuffer.Dashboard.Device.panel_text(panel)
      "panel   640x480 XRGB8888, scale 2\\ngrid    53x30 cells of 12x16"

      iex> UnkernelFramebuffer.Dashboard.Device.panel_text(nil)
      "panel   none\\ngrid    a terminal's"
  """
  @spec panel_text(map() | nil) :: String.t()
  def panel_text(nil), do: "panel   none\ngrid    a terminal's"

  def panel_text(panel) do
    {width, height} = panel.size
    {cols, rows} = panel.grid_size
    {cell_w, cell_h} = panel.cell_size
    format = panel.format |> Module.split() |> List.last()

    "panel   #{width}x#{height} #{format}, scale #{panel.scale}\n" <>
      "grid    #{cols}x#{rows} cells of #{cell_w}x#{cell_h}"
  end

  @doc """
  The last key as text.

  ## Examples

      iex> UnkernelFramebuffer.Dashboard.Device.key_text(%ExRatatui.Event.Key{code: "a", kind: "press", modifiers: ["ctrl"]})
      "a [ctrl]"

      iex> UnkernelFramebuffer.Dashboard.Device.key_text(%ExRatatui.Event.Key{code: "enter", kind: "press"})
      "enter"

      iex> UnkernelFramebuffer.Dashboard.Device.key_text(nil)
      "none yet"
  """
  @spec key_text(Key.t() | nil) :: String.t()
  def key_text(nil), do: "none yet"
  def key_text(%Key{code: code, modifiers: []}), do: code
  def key_text(%Key{code: code, modifiers: mods}), do: "#{code} [#{Enum.join(mods, " ")}]"

  @doc """
  The last pointer event as text: its kind and the cell it landed on.

  ## Examples

      iex> UnkernelFramebuffer.Dashboard.Device.pointer_text(%ExRatatui.Event.Mouse{kind: "down", button: "left", x: 12, y: 4})
      "down at 12,4"

      iex> UnkernelFramebuffer.Dashboard.Device.pointer_text(nil)
      "none yet"
  """
  @spec pointer_text(Mouse.t() | nil) :: String.t()
  def pointer_text(nil), do: "none yet"
  def pointer_text(%Mouse{kind: kind, x: x, y: y}), do: "#{kind} at #{x},#{y}"

  defp pane(title, color) do
    %Block{
      title: title,
      borders: [:all],
      border_type: :rounded,
      border_style: %Style{fg: color}
    }
  end

  defp reductions do
    {total, _since_last_call} = :erlang.statistics(:reductions)
    total
  end
end
