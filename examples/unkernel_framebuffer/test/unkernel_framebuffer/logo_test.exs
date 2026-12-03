defmodule UnkernelFramebuffer.LogoTest do
  use ExUnit.Case, async: true

  alias UnkernelFramebuffer.Logo

  doctest Logo

  # The Nerves tab's canvas on the 640x480 screen at scale 2: 53x23 cells of
  # braille, each dot 6x4 pixels.
  @dots {106, 92}
  @dot {6, 4}

  setup_all do
    %{plot: Logo.plot(@dots, @dot)}
  end

  defp dots(stroke), do: MapSet.new(stroke, &elem(&1, 1))

  test "the strokes are sorted by when the pen reaches them, and never share a dot", %{plot: plot} do
    for stroke <- [plot.dark, plot.light] do
      times = Enum.map(stroke, &elem(&1, 0))
      assert times == Enum.sort(times)
      assert Enum.all?(times, &(&1 >= 0.0 and &1 <= 1.0))
    end

    assert MapSet.disjoint?(dots(plot.dark), dots(plot.light))
  end

  test "the light stroke is the dark one turned half a turn around the middle", %{plot: plot} do
    {cols, rows} = @dots
    turned = MapSet.new(dots(plot.dark), fn {x, y} -> {cols - 1 - x, rows - 1 - y} end)

    assert turned == dots(plot.light)
  end

  test "the mark is centred, inside the canvas, and keeps its proportions in pixels", %{
    plot: plot
  } do
    {cols, rows} = @dots
    {dot_w, dot_h} = @dot
    all = MapSet.union(dots(plot.dark), dots(plot.light))
    {xs, ys} = {Enum.map(all, &elem(&1, 0)), Enum.map(all, &elem(&1, 1))}

    assert Enum.min(xs) > 0 and Enum.max(xs) < cols - 1
    assert Enum.min(ys) > 0 and Enum.max(ys) < rows - 1
    assert_in_delta Enum.min(xs) + Enum.max(xs), cols - 1, 1.0
    assert_in_delta Enum.min(ys) + Enum.max(ys), rows - 1, 1.0

    width = (Enum.max(xs) - Enum.min(xs) + 1) * dot_w
    height = (Enum.max(ys) - Enum.min(ys) + 1) * dot_h
    assert_in_delta width / height, 189 / 154, 0.05
  end

  test "the dark pen starts at the foot, bottom left, and ends at the tip of the diagonal", %{
    plot: plot
  } do
    {cols, rows} = @dots
    {_at, {x, y}, _diagonal} = hd(plot.dark)
    assert x < cols / 2 and y < rows / 3

    {_at, {x, y}, _diagonal} = List.last(plot.dark)
    assert x > cols / 2
    assert_in_delta y, rows / 2, rows / 6
  end

  test "progress inks more and more, the head leading", %{plot: plot} do
    {none, start} = Logo.inked(plot.dark, 0.0, 0.05)
    {half, head} = Logo.inked(plot.dark, 0.5, 0.05)
    {all, []} = Logo.inked(plot.dark, 1.0, 0.05)

    assert none == [] and start != []
    assert length(half) > 0 and length(half) < length(all)
    assert head != [] and MapSet.disjoint?(MapSet.new(half), MapSet.new(head))
    assert length(all) == length(plot.dark)
  end

  test "the band of light crosses from the top left to the bottom right", %{plot: plot} do
    assert Logo.shine(plot.dark, -0.2, 0.03) == []

    {_x, early} = plot.dark |> Logo.shine(0.3, 0.03) |> Enum.max_by(&elem(&1, 1))
    {_x, late} = plot.light |> Logo.shine(0.7, 0.03) |> Enum.min_by(&elem(&1, 1))

    # Canvas y grows upwards: early in the sweep is high on the canvas.
    assert early > late
  end
end
