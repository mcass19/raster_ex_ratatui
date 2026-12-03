defmodule UnkernelFramebuffer.Dashboard.DeviceTest do
  use ExUnit.Case, async: true

  alias ExRatatui.Layout.Rect
  alias ExRatatui.Widgets.Paragraph
  alias ExRatatui.Widgets.Sparkline
  alias UnkernelFramebuffer.Dashboard.Device

  doctest Device

  test "each tick is a sample, newest first" do
    assert %Device{ticks: 0, load: [], key: nil, pointer: nil} = device = Device.init()
    assert %Device{ticks: 1, load: [first]} = device = Device.tick(device)
    assert %Device{ticks: 2, load: [_second, ^first]} = Device.tick(device)
    assert first >= 0
  end

  test "lays out the panel, the sparkline, and the input pane" do
    device = %{Device.init() | load: [3, 2, 1]}
    body = %Rect{x: 0, y: 3, width: 53, height: 26}

    assert [
             {%Paragraph{text: panel}, %Rect{y: 3, height: 5, width: 53}},
             {%Sparkline{data: [1, 2, 3]}, %Rect{y: 8, height: 17}},
             {%Paragraph{text: "key      none yet\npointer  none yet"}, %Rect{y: 25, height: 4}}
           ] = Device.render(device, body, nil)

    assert panel == "panel   none\ngrid    a terminal's\nup      0 s"
  end
end
