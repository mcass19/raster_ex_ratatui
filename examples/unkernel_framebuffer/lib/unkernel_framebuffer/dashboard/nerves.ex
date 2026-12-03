defmodule UnkernelFramebuffer.Dashboard.Nerves do
  @moduledoc """
  The Nerves tab: the mark drawn by two pens on a braille canvas, its name spelled out under it, a band of light across it, a rest, and again.

  The animation is a function of time, not of frames: `scene/1` says what is on screen so many milliseconds after the start, and `tick/2` moves the clock. A device that renders slowly shows fewer frames of the same three seconds instead of a slower drawing, and a frame that changes nothing is not rendered.

  The geometry is `UnkernelFramebuffer.Logo`'s. `fit/3` keeps its plot for the canvas at hand, since working it out is the expensive part; `render/4` works one out on the spot when the canvas turns out to have another size (a terminal whose size was not known yet).
  """

  alias ExRatatui.Layout
  alias ExRatatui.Layout.Rect
  alias ExRatatui.Style
  alias ExRatatui.Widgets.Canvas
  alias ExRatatui.Widgets.Canvas.Points
  alias ExRatatui.Widgets.Paragraph
  alias UnkernelFramebuffer.Logo

  @letters ~w(N E R V E S)
  @draw_ms 3_200
  @letter_ms 140
  @caption_ms @letter_ms * length(@letters)
  @shine_ms 900
  @rest_ms 5_000
  @loop_ms @draw_ms + @caption_ms + @shine_ms + @rest_ms

  # The part of a stroke behind the pen that still glows, and half the width
  # of the band of light, as fractions of the stroke and of the diagonal.
  @glow 0.05
  @band 0.035
  @bright {:rgb, 225, 245, 255}

  @caption_height 3

  @type scene :: %{progress: float(), letters: 0..6, shine: float() | nil}

  @type t :: %__MODULE__{
          plot: Logo.t(),
          started: integer(),
          now: integer(),
          generation: non_neg_integer(),
          frame_ms: pos_integer()
        }

  defstruct plot: %Logo{}, started: 0, now: 0, generation: 0, frame_ms: 50

  @doc """
  The tab's state. `frame_ms:` in `opts` is the time between two frames while something moves (default 50).
  """
  @spec init(keyword()) :: t()
  def init(opts), do: %__MODULE__{frame_ms: Keyword.get(opts, :frame_ms, 50)}

  @doc """
  Works out the mark for the canvas of `body` (the rect the tab is drawn in, or `nil` while the size is unknown) with cells of `cell_size` pixels.
  """
  @spec fit(t(), Rect.t() | nil, {pos_integer(), pos_integer()}) :: t()
  def fit(%__MODULE__{} = nerves, nil, _cell_size), do: nerves

  def fit(%__MODULE__{} = nerves, %Rect{} = body, cell_size) do
    [canvas, _caption] = split(body)
    %{nerves | plot: Logo.plot(dots(canvas), dot_size(cell_size))}
  end

  @doc """
  Starts the drawing over at `now` (milliseconds on a monotonic clock). The generation changes with it, so frames scheduled for the drawing before are recognised and dropped.
  """
  @spec restart(t(), integer()) :: t()
  def restart(%__MODULE__{} = nerves, now),
    do: %{nerves | started: now, now: now, generation: nerves.generation + 1}

  @doc """
  Moves the clock to `now`. `:render` when the picture changed, `:rest` when it did not. After the rest the drawing starts over.

  ## Examples

      iex> alias UnkernelFramebuffer.Dashboard.Nerves
      iex> nerves = Nerves.restart(Nerves.init([]), 1_000)
      iex> {:render, nerves} = Nerves.tick(nerves, 1_050)
      iex> {:render, nerves} = Nerves.tick(nerves, 6_000)
      iex> {:rest, nerves} = Nerves.tick(nerves, 9_000)
      iex> {:render, nerves} = Nerves.tick(nerves, 11_000)
      iex> {nerves.started, nerves.generation}
      {11_000, 1}
  """
  @spec tick(t(), integer()) :: {:render | :rest, t()}
  def tick(%__MODULE__{started: started} = nerves, now) when now - started >= @loop_ms,
    do: {:render, %{nerves | started: now, now: now}}

  def tick(%__MODULE__{} = nerves, now) do
    changed? = scene(now - nerves.started) != scene(nerves.now - nerves.started)
    {if(changed?, do: :render, else: :rest), %{nerves | now: now}}
  end

  @doc """
  What is on screen `elapsed` milliseconds after the start: how far the pens are (eased, so they start and stop gently), how many letters of the name, and where the band of light is, if it is out.

  ## Examples

      iex> alias UnkernelFramebuffer.Dashboard.Nerves
      iex> Nerves.scene(0)
      %{progress: 0.0, letters: 0, shine: nil}
      iex> Nerves.scene(1_600)
      %{progress: 0.5, letters: 0, shine: nil}
      iex> Nerves.scene(3_200 + 420)
      %{progress: 1.0, letters: 3, shine: nil}
      iex> Nerves.scene(3_200 + 840 + 450)
      %{progress: 1.0, letters: 6, shine: 0.5}
      iex> Nerves.scene(8_000)
      %{progress: 1.0, letters: 6, shine: nil}
  """
  @spec scene(integer()) :: scene()
  def scene(elapsed) do
    captioned = elapsed - @draw_ms
    shining = captioned - @caption_ms

    %{
      progress: ease(min(max(elapsed, 0) / @draw_ms, 1.0)),
      letters: captioned |> div(@letter_ms) |> max(0) |> min(length(@letters)),
      shine: if(shining >= 0 and shining < @shine_ms, do: shining / @shine_ms)
    }
  end

  @doc """
  The widgets of the tab in `body`: the canvas, and under it the name and a line saying what it is drawn on (`panel` is the `surface:` map of a surface, or `nil` in a terminal).
  """
  @spec render(t(), Rect.t(), {pos_integer(), pos_integer()}, map() | nil) ::
          [{struct(), Rect.t()}]
  def render(%__MODULE__{} = nerves, %Rect{} = body, cell_size, panel) do
    [canvas, caption] = split(body)
    [_gap, name, subtitle] = Layout.split(caption, :vertical, List.duplicate({:length, 1}, 3))
    scene = scene(nerves.now - nerves.started)

    canvas(nerves.plot, canvas, cell_size, scene) ++
      [
        {%Paragraph{
           text: @letters |> Enum.take(scene.letters) |> Enum.join("  "),
           alignment: :center,
           style: %Style{fg: :white, modifiers: [:bold]}
         }, name},
        {%Paragraph{text: subtitle(panel), alignment: :center, style: %Style{fg: :dark_gray}},
         subtitle}
      ]
  end

  defp canvas(_plot, %Rect{width: width, height: height}, _cell_size, _scene)
       when width == 0 or height == 0,
       do: []

  defp canvas(plot, rect, cell_size, scene) do
    dots = dots(rect)
    plot = if plot.size == dots, do: plot, else: Logo.plot(dots, dot_size(cell_size))
    {x_bounds, y_bounds} = Logo.bounds(dots)

    {dark, dark_head} = Logo.inked(plot.dark, scene.progress, @glow)
    {light, light_head} = Logo.inked(plot.light, scene.progress, @glow)

    shine =
      if scene.shine do
        # The band enters and leaves outside the mark.
        position = scene.shine * (1 + 2 * @band) - @band
        Logo.shine(plot.dark, position, @band) ++ Logo.shine(plot.light, position, @band)
      else
        []
      end

    # Later shapes win a cell's colour: the strokes, then what glows on them.
    shapes = [
      %Points{coords: dark, color: Logo.color(:dark)},
      %Points{coords: light, color: Logo.color(:light)},
      %Points{coords: dark_head ++ light_head ++ shine, color: @bright}
    ]

    [{%Canvas{x_bounds: x_bounds, y_bounds: y_bounds, marker: :braille, shapes: shapes}, rect}]
  end

  defp split(%Rect{} = body),
    do: Layout.split(body, :vertical, [{:fill, 1}, {:length, @caption_height}])

  # A braille cell is two dots wide and four high.
  defp dots(%Rect{width: width, height: height}), do: {width * 2, height * 4}
  defp dot_size({cell_w, cell_h}), do: {max(div(cell_w, 2), 1), max(div(cell_h, 4), 1)}

  defp subtitle(%{size: {width, height}}), do: "drawn on #{width}x#{height} pixels of /dev/fb0"
  defp subtitle(nil), do: "drawn in a terminal"

  # Smoothstep.
  defp ease(t), do: t * t * (3 - 2 * t)
end
