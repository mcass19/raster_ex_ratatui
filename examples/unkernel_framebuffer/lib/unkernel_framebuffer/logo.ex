defmodule UnkernelFramebuffer.Logo do
  @moduledoc """
  The Nerves mark as two pen strokes, and the order in which a grid of dots is inked when a round pen follows them.

  The mark is two thick lines with round ends, each a 180° turn of the other: the dark one comes up the left side, across the top, and down the diagonal; the light one goes down the right side, across the bottom, and up the diagonal. Drawn that way, with a pen as wide as the line, the logo appears the way a hand would draw it.

  `plot/2` does the geometry once for a canvas: for every dot the pen will touch, how far along its stroke the pen is when it first does. A frame is then a prefix of a sorted list (`inked/2`), which is what keeps the animation cheap on a slow device.

  The canvas is an `ExRatatui.Widgets.Canvas` with braille markers, bounds `{0, cols - 1}` and `{0, rows - 1}` (`bounds/1`), so each dot of the plot is one braille dot. On a raster a lit braille dot fills its whole part of the cell, and the strokes come out solid.
  """

  # In the units of the 189×154 artwork: the centre lines of the two strokes
  # and half their width, fitted to the logo image.
  @width 189
  @height 154
  @radius 12.0
  @dark [{35.0, 141.5}, {12.0, 141.5}, {12.0, 12.5}, {45.0, 12.5}, {130.0, 75.0}]
  @light for {x, y} <- @dark, do: {@width - x, @height - y}

  # How much of the canvas the mark may take, on its tighter axis.
  @fill 0.86

  @typedoc "A dot of the canvas, in canvas coordinates (y up)."
  @type dot :: {float(), float()}

  @typedoc "A dot with the moment the pen reaches it (0.0 to 1.0 along its stroke) and its place on the shine's diagonal (0.0 top left to 1.0 bottom right)."
  @type inked :: {at :: float(), dot(), diagonal :: float()}

  @type t :: %__MODULE__{
          size: {non_neg_integer(), non_neg_integer()},
          dark: [inked()],
          light: [inked()]
        }

  defstruct size: {0, 0}, dark: [], light: []

  @doc """
  The colour of a stroke, as in the artwork.

  ## Examples

      iex> UnkernelFramebuffer.Logo.color(:dark)
      {:rgb, 50, 101, 127}

      iex> UnkernelFramebuffer.Logo.color(:light)
      {:rgb, 59, 167, 198}
  """
  @spec color(:dark | :light) :: ExRatatui.Style.color()
  def color(:dark), do: {:rgb, 50, 101, 127}
  def color(:light), do: {:rgb, 59, 167, 198}

  @doc """
  The canvas bounds for a grid of `{cols, rows}` dots, so that dot `{x, y}` is canvas point `{x, y}`.

  ## Examples

      iex> UnkernelFramebuffer.Logo.bounds({106, 92})
      {{0.0, 105.0}, {0.0, 91.0}}
  """
  @spec bounds({pos_integer(), pos_integer()}) :: {{float(), float()}, {float(), float()}}
  def bounds({cols, rows}), do: {{0.0, cols - 1.0}, {0.0, rows - 1.0}}

  @doc """
  Fits the mark in the middle of a grid of `{cols, rows}` dots, each `{dot_width, dot_height}` pixels, and returns its dots in the order the pens reach them.

  Dots are rarely square (a braille dot of a 12×16 cell is 6×4 pixels), so the fit is done in pixels and the mark keeps its proportions.

  ## Examples

  Both strokes take the same number of dots, since one is the other turned around the middle, and each starts at its pen's first position and ends at the tip of its diagonal.

      iex> plot = UnkernelFramebuffer.Logo.plot({106, 92}, {6, 4})
      iex> plot.size
      {106, 92}
      iex> length(plot.dark) == length(plot.light)
      true
      iex> {first, _dot, _diagonal} = hd(plot.dark)
      iex> {last, _dot, _diagonal} = List.last(plot.dark)
      iex> first == 0.0 and last > 0.95 and last <= 1.0
      true

  A grid too small to draw on has no dots.

      iex> UnkernelFramebuffer.Logo.plot({0, 0}, {6, 4})
      %UnkernelFramebuffer.Logo{size: {0, 0}, dark: [], light: []}
  """
  @spec plot({non_neg_integer(), non_neg_integer()}, {pos_integer(), pos_integer()}) :: t()
  def plot({cols, rows} = size, {dot_w, dot_h}) when cols > 0 and rows > 0 do
    {area_w, area_h} = {cols * dot_w, rows * dot_h}
    scale = @fill * min(area_w / @width, area_h / @height)
    origin = {(area_w - @width * scale) / 2, (area_h - @height * scale) / 2}

    dots =
      for row <- 0..(rows - 1), col <- 0..(cols - 1) do
        pixel = {(col + 0.5) * dot_w, (row + 0.5) * dot_h}
        {x, y} = pixel

        {{col * 1.0, (rows - 1 - row) * 1.0}, artwork(pixel, origin, scale),
         (x + y) / (area_w + area_h)}
      end

    %__MODULE__{size: size, dark: ink(dots, segments(@dark)), light: ink(dots, segments(@light))}
  end

  def plot(size, _dot), do: %__MODULE__{size: size}

  @doc """
  Splits a stroke's dots at `progress` (0.0 to 1.0): the ones the pen has passed, and the `head` it is on, the last `glow` of the way.

  ## Examples

      iex> stroke = [{0.0, {1.0, 1.0}, 0.1}, {0.4, {2.0, 1.0}, 0.2}, {0.5, {3.0, 1.0}, 0.3}, {0.9, {4.0, 1.0}, 0.4}]
      iex> UnkernelFramebuffer.Logo.inked(stroke, 0.5, 0.2)
      {[{1.0, 1.0}], [{2.0, 1.0}, {3.0, 1.0}]}

  A finished stroke has no head.

      iex> stroke = [{0.0, {1.0, 1.0}, 0.1}, {0.9, {4.0, 1.0}, 0.4}]
      iex> UnkernelFramebuffer.Logo.inked(stroke, 1.0, 0.2)
      {[{1.0, 1.0}, {4.0, 1.0}], []}
  """
  @spec inked([inked()], float(), float()) :: {body :: [dot()], head :: [dot()]}
  def inked(stroke, progress, _glow) when progress >= 1.0,
    do: {Enum.map(stroke, &elem(&1, 1)), []}

  def inked(stroke, progress, glow) do
    reached = Enum.take_while(stroke, fn {at, _dot, _diagonal} -> at <= progress end)
    {body, head} = Enum.split_with(reached, fn {at, _dot, _diagonal} -> at <= progress - glow end)
    {Enum.map(body, &elem(&1, 1)), Enum.map(head, &elem(&1, 1))}
  end

  @doc """
  The dots of a stroke under a band of light `width` wide that crosses the mark from the top left (`position` 0.0) to the bottom right (1.0).

  ## Examples

      iex> stroke = [{0.0, {1.0, 1.0}, 0.1}, {0.4, {2.0, 1.0}, 0.2}, {0.9, {4.0, 1.0}, 0.4}]
      iex> UnkernelFramebuffer.Logo.shine(stroke, 0.2, 0.05)
      [{2.0, 1.0}]
  """
  @spec shine([inked()], float(), float()) :: [dot()]
  def shine(stroke, position, width) do
    for {_at, dot, diagonal} <- stroke, abs(diagonal - position) <= width, do: dot
  end

  # A pixel of the canvas in the artwork's units.
  defp artwork({x, y}, {origin_x, origin_y}, scale),
    do: {(x - origin_x) / scale, (y - origin_y) / scale}

  # A stroke as segments: start, unit direction, length, and the distance
  # travelled before it, with the stroke's whole length.
  defp segments(points) do
    {segments, total} =
      points
      |> Enum.zip(tl(points))
      |> Enum.map_reduce(0.0, fn {{ax, ay} = from, {bx, by}}, travelled ->
        length = :math.sqrt((bx - ax) ** 2 + (by - ay) ** 2)
        {{from, {(bx - ax) / length, (by - ay) / length}, length, travelled}, travelled + length}
      end)

    {segments, total}
  end

  defp ink(dots, {segments, total}) do
    dots
    |> Enum.flat_map(fn {dot, point, diagonal} ->
      case reached(point, segments) do
        nil -> []
        travelled -> [{travelled / total, dot, diagonal}]
      end
    end)
    |> Enum.sort()
  end

  # How far the pen has travelled when its round tip first covers `point`,
  # or nil for a point it never covers.
  defp reached(point, segments) do
    segments
    |> Enum.flat_map(&entry(point, &1))
    |> Enum.min(fn -> nil end)
  end

  # The pen's centre is within @radius of the point for a stretch of the
  # segment's line, centred on the point's projection. The stretch counts if it
  # overlaps the segment, and starts no earlier than the segment does.
  defp entry({px, py}, {{ax, ay}, {ux, uy}, length, travelled}) do
    {dx, dy} = {px - ax, py - ay}
    along = dx * ux + dy * uy
    off = dx * dx + dy * dy - along * along

    with true <- off <= @radius * @radius,
         half = :math.sqrt(@radius * @radius - off),
         true <- along + half >= 0 and along - half <= length do
      [travelled + max(along - half, 0.0)]
    else
      false -> []
    end
  end
end
