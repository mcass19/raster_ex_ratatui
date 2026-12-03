defmodule UnkernelFramebuffer.DashboardTest do
  use ExUnit.Case, async: true

  alias ExRatatui.Command
  alias ExRatatui.Event.Key
  alias ExRatatui.Event.Mouse
  alias ExRatatui.Event.Resize
  alias ExRatatui.Subscription
  alias ExRatatui.Widgets.Canvas
  alias ExRatatui.Widgets.Paragraph
  alias ExRatatui.Widgets.Sparkline
  alias ExRatatui.Widgets.Tabs
  alias UnkernelFramebuffer.Dashboard

  doctest Dashboard

  @panel %{
    size: {640, 480},
    format: RasterExRatatui.PixelFormat.XRGB8888,
    scale: 2,
    grid_size: {53, 30},
    cell_size: {12, 16}
  }

  setup do
    {:ok, state, commands: [_frame]} = Dashboard.init(surface: @panel, frame_ms: 20)
    %{state: state}
  end

  defp key(code, modifiers \\ []), do: %Key{code: code, kind: "press", modifiers: modifiers}
  defp click(x, y), do: %Mouse{kind: "down", button: "left", x: x, y: y}
  defp frame(state), do: {:info, {:frame, state.nerves.generation}}

  describe "init/1" do
    test "opens on the Nerves tab with the mark fitted and the first frame asked for" do
      assert {:ok, state, commands: [%Command{kind: :after, delay_ms: 20, message: {:frame, 1}}]} =
               Dashboard.init(surface: @panel, frame_ms: 20)

      assert %{active: 0, size: {53, 30}, cell_size: {12, 16}, panel: @panel} = state
      assert state.nerves.plot.size == {106, 92}
    end

    test "in a terminal the size comes from the options, or later from a resize" do
      assert {:ok, %{size: {80, 24}, cell_size: {8, 16}, panel: nil}, _commands} =
               Dashboard.init(width: 80, height: 24)

      assert {:ok, %{size: nil} = state, _commands} = Dashboard.init([])
      assert state.nerves.plot.size == {0, 0}

      assert {:noreply, %{size: {80, 24}} = state} =
               Dashboard.update({:event, %Resize{width: 80, height: 24}}, state)

      # 80x24 cells leave the canvas 80x17 of them.
      assert state.nerves.plot.size == {160, 68}
    end
  end

  describe "frames" do
    test "each one asks for the next, and renders while something moves", %{state: state} do
      Process.sleep(5)

      assert {:noreply, later,
              commands: [%Command{kind: :after, message: {:frame, 1}}], render?: true} =
               Dashboard.update(frame(state), state)

      assert later.nerves.now > state.nerves.now
    end

    test "a frame of a drawing that was replaced ends its chain", %{state: state} do
      assert {:noreply, ^state, render?: false} = Dashboard.update({:info, {:frame, 0}}, state)
    end

    test "frames stop while the Device tab is up", %{state: state} do
      stale = frame(state)
      assert {:noreply, %{active: 1} = state} = Dashboard.update({:event, key("2")}, state)
      assert {:noreply, _state, render?: false} = Dashboard.update(stale, state)
    end

    test "the Device tab samples every second, and renders only when it is up", %{state: state} do
      assert [%Subscription{id: :sample, interval_ms: 1_000, message: :sample}] =
               Dashboard.subscriptions(state)

      assert {:noreply, %{device: %{ticks: 1}} = state, render?: false} =
               Dashboard.update({:info, :sample}, state)

      assert {:noreply, %{device: %{ticks: 2}}, render?: true} =
               Dashboard.update({:info, :sample}, %{state | active: 1})
    end
  end

  describe "switching tabs" do
    test "tab, back_tab, and the digits", %{state: state} do
      assert {:noreply, %{active: 1} = state} = Dashboard.update({:event, key("tab")}, state)

      assert {:noreply, %{active: 0, nerves: %{generation: 2}} = state, commands: [_frame]} =
               Dashboard.update({:event, key("back_tab", ["shift"])}, state)

      assert {:noreply, %{active: 1} = state} = Dashboard.update({:event, key("2")}, state)
      assert {:noreply, %{active: 1}, render?: true} = Dashboard.update({:event, key("2")}, state)

      assert {:noreply, %{active: 0}, commands: [_frame]} =
               Dashboard.update({:event, key("1")}, state)
    end

    test "a click on a title, and nothing for the rest of the bar", %{state: state} do
      assert {:noreply, %{active: 1} = state} = Dashboard.update({:event, click(12, 1)}, state)

      assert {:noreply, %{active: 1}, render?: true} =
               Dashboard.update({:event, click(40, 1)}, state)

      assert {:noreply, %{active: 0, nerves: %{generation: 2}}, commands: [_frame]} =
               Dashboard.update({:event, click(3, 1)}, state)
    end

    test "the same tab again changes nothing", %{state: state} do
      assert {:noreply, %{active: 0, nerves: %{generation: 1}}, render?: false} =
               Dashboard.update({:event, key("1")}, state)
    end
  end

  describe "the Nerves tab" do
    test "space, enter, and a click on it draw the mark again", %{state: state} do
      for event <- [key(" "), key("enter"), click(20, 12)] do
        assert {:noreply, %{nerves: %{generation: 2}},
                commands: [%Command{kind: :after, message: {:frame, 2}}]} =
                 Dashboard.update({:event, event}, state)
      end
    end

    test "other keys and pointer events are kept for the Device tab without a render", %{
      state: state
    } do
      assert {:noreply, %{device: %{key: %Key{code: "a"}}} = state, render?: false} =
               Dashboard.update({:event, key("a")}, state)

      drag = %Mouse{kind: "drag", button: "left", x: 4, y: 9}

      assert {:noreply, %{device: %{pointer: ^drag}}, render?: false} =
               Dashboard.update({:event, drag}, state)
    end
  end

  describe "the Device tab" do
    test "shows the last key and pointer event, and replays nothing", %{state: state} do
      state = %{state | active: 1}

      assert {:noreply, %{device: %{key: %Key{code: " "}}, nerves: %{generation: 1}},
              render?: true} =
               Dashboard.update({:event, key(" ")}, state)

      assert {:noreply, %{device: %{pointer: %Mouse{x: 20, y: 12}}, nerves: %{generation: 1}},
              render?: true} = Dashboard.update({:event, click(20, 12)}, state)
    end
  end

  test "q quits, and nothing else renders", %{state: state} do
    assert {:stop, ^state} = Dashboard.update({:event, key("q")}, state)

    assert {:noreply, ^state, render?: false} =
             Dashboard.update({:event, %Key{code: "a", kind: "release"}}, state)

    assert {:noreply, ^state, render?: false} = Dashboard.update({:info, :other}, state)
  end

  describe "render/2" do
    test "the tab bar, the tab on screen, and its hints", %{state: state} do
      assert [
               {%Tabs{titles: ["Nerves", "Device"], selected: 0}, %{y: 0, height: 3}},
               {%Canvas{}, %{y: 3, height: 23}},
               {%Paragraph{}, _name},
               {%Paragraph{}, _subtitle},
               {%Paragraph{text: hints}, %{y: 29, height: 1}}
             ] = Dashboard.render(state, %{width: 53, height: 30})

      assert Enum.map(hints.spans, & &1.content) ==
               [" space", " replay ", " tab", " next ", " q", " quit "]

      assert [
               {%Tabs{selected: 1}, _bar},
               {%Paragraph{}, _panel},
               {%Sparkline{}, _load},
               {%Paragraph{}, _input},
               {%Paragraph{text: hints}, _hints}
             ] = Dashboard.render(%{state | active: 1}, %{width: 53, height: 30})

      assert Enum.map(hints.spans, & &1.content) == [" tab", " next ", " q", " quit "]
    end
  end
end
