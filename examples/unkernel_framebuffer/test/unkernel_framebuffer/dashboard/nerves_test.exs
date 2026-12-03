defmodule UnkernelFramebuffer.Dashboard.NervesTest do
  use ExUnit.Case, async: true

  alias ExRatatui.Layout.Rect
  alias ExRatatui.Widgets.Canvas
  alias ExRatatui.Widgets.Canvas.Points
  alias ExRatatui.Widgets.Paragraph
  alias UnkernelFramebuffer.Dashboard.Nerves
  alias UnkernelFramebuffer.Logo

  doctest Nerves

  @body %Rect{x: 0, y: 3, width: 53, height: 26}
  @cell {12, 16}
  @panel %{size: {640, 480}}

  defp at(ms) do
    nerves = [] |> Nerves.init() |> Nerves.fit(@body, @cell) |> Nerves.restart(0)
    %{nerves | now: ms}
  end

  defp points(nerves, panel \\ @panel) do
    [{%Canvas{shapes: [dark, light, bright]}, _rect} | _caption] =
      Nerves.render(nerves, @body, @cell, panel)

    {length(dark.coords), length(light.coords), length(bright.coords)}
  end

  test "fits the mark to the canvas above the caption, and keeps it" do
    assert %Nerves{plot: %Logo{size: {106, 92}, dark: [_ | _]}, frame_ms: 50} = at(0)
    assert %Nerves{plot: %Logo{size: {0, 0}}} = Nerves.fit(Nerves.init([]), nil, @cell)
    assert %Nerves{frame_ms: 20} = Nerves.init(frame_ms: 20)
  end

  test "the canvas takes the body but the caption's three rows, one braille dot per point" do
    assert [
             {%Canvas{marker: :braille} = canvas, %Rect{x: 0, y: 3, width: 53, height: 23}},
             {%Paragraph{text: "", alignment: :center}, %Rect{y: 27, height: 1}},
             {%Paragraph{text: "drawn on 640x480 pixels of /dev/fb0"}, %Rect{y: 28, height: 1}}
           ] = Nerves.render(at(0), @body, @cell, @panel)

    assert {canvas.x_bounds, canvas.y_bounds} == {{+0.0, 105.0}, {+0.0, 91.0}}

    assert [%Points{color: {:rgb, 50, 101, 127}}, %Points{color: {:rgb, 59, 167, 198}}, _bright] =
             canvas.shapes
  end

  test "the pens ink more with time, glow at the tip, and stop glowing when done" do
    {early, early_light, head} = points(at(800))
    {late, _light, _head} = points(at(2_400))
    {all, all_light, none} = points(at(3_300))

    assert early == early_light and all == all_light
    assert early < late and late < all
    assert head > 0 and none == 0
  end

  test "the name is spelled out, then the band of light crosses, then nothing moves" do
    caption = fn ms ->
      [_canvas, {%Paragraph{text: name}, _rect}, _subtitle] =
        Nerves.render(at(ms), @body, @cell, @panel)

      name
    end

    assert caption.(3_200 + 300) == "N  E"
    assert caption.(3_200 + 900) == "N  E  R  V  E  S"

    {_dark, _light, shining} = points(at(3_200 + 840 + 450))
    assert shining > 0

    assert points(at(7_000)) == points(at(9_000))
    assert {:rest, _nerves} = Nerves.tick(at(7_000), 9_000)
  end

  test "a canvas of another size than the kept plot is worked out on the spot" do
    smaller = %Rect{x: 0, y: 3, width: 40, height: 16}

    assert [{%Canvas{shapes: [dark, _light, _bright]} = canvas, _rect} | _caption] =
             Nerves.render(at(3_300), smaller, {8, 16}, nil)

    assert {canvas.x_bounds, canvas.y_bounds} == {{+0.0, 79.0}, {+0.0, 51.0}}
    assert dark.coords != []
    assert Enum.all?(dark.coords, fn {x, y} -> x <= 79.0 and y <= 51.0 end)
  end

  test "a body with no room for a canvas has only the caption, and a terminal says so" do
    tiny = %Rect{x: 0, y: 3, width: 53, height: 3}

    assert [{%Paragraph{}, _name}, {%Paragraph{text: "drawn in a terminal"}, _subtitle}] =
             Nerves.render(at(0), tiny, @cell, nil)
  end
end
