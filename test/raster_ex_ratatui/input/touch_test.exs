defmodule RasterExRatatui.Input.TouchTest do
  use ExUnit.Case, async: true

  alias ExRatatui.Event.Mouse
  alias RasterExRatatui.Input.Touch
  alias RasterExRatatui.PixelFormat.Mono
  alias RasterExRatatui.Raster

  doctest Touch

  defp touch(opts \\ []) do
    Touch.new(
      Keyword.merge([size: {24, 16}, cell_at: fn {x, y} -> {div(x, 6), div(y, 8)} end], opts)
    )
  end

  defp syn, do: {:ev_syn, :syn_report, 0}

  # One frame as input_event delivers it: no syn_report at the end.
  defp at(x, y), do: [{:ev_abs, :abs_mt_position_x, x}, {:ev_abs, :abs_mt_position_y, y}]

  defp kinds({_touch, events}), do: Enum.map(events, &{&1.kind, &1.x, &1.y})

  test "a tap as a Goodix panel sends it through input_event: two messages, no syn_report" do
    # Captured on a Raspberry Pi Touch Display 2, scaled onto the test panel.
    t = touch(axes: %{x: {0, 719}, y: {0, 1279}})

    down = [
      {:ev_abs, :abs_mt_tracking_id, 33},
      {:ev_abs, :abs_mt_position_x, 683},
      {:ev_abs, :abs_mt_position_y, 195},
      {:ev_abs, :abs_mt_touch_major, 46},
      {:ev_abs, :abs_mt_width_major, 46},
      {:ev_key, :btn_touch, 1},
      {:ev_abs, :abs_x, 683},
      {:ev_abs, :abs_y, 195}
    ]

    up = [{:ev_abs, :abs_mt_tracking_id, -1}, {:ev_key, :btn_touch, 0}]

    # 683 of 719 is pixel 21 of 24, 195 of 1279 is pixel 2 of 16: cell (3, 0).
    assert {t, [%Mouse{kind: "down", button: "left", x: 3, y: 0}]} = Touch.translate_all(t, down)
    assert {_t, [%Mouse{kind: "up", x: 3, y: 0}]} = Touch.translate_all(t, up)
  end

  test "an absolute pointer: the left button is the contact, and hovering emits nothing" do
    # A tablet as QEMU's usb-tablet reports it: abs_x/abs_y over 0..32767 for
    # the whole picture, btn_left, no btn_touch. Axes arrive only when they change.
    t = touch(axes: %{x: {0, 32_767}, y: {0, 32_767}})

    assert {t, []} = Touch.translate_all(t, [{:ev_abs, :abs_x, 16_384}, {:ev_abs, :abs_y, 0}])

    assert {t, [%Mouse{kind: "down", button: "left", x: 1, y: 0}]} =
             Touch.translate_all(t, [{:ev_key, :btn_left, 1}])

    assert {t, []} = Touch.translate_all(t, [{:ev_abs, :abs_x, 17_000}])

    assert {t, [%Mouse{kind: "drag", x: 3, y: 1}]} =
             Touch.translate_all(t, [{:ev_abs, :abs_x, 32_767}, {:ev_abs, :abs_y, 32_767}])

    assert {t, [%Mouse{kind: "up", x: 3, y: 1}]} =
             Touch.translate_all(t, [{:ev_key, :btn_left, 0}])

    # The pointer stays where it is between clicks, so a second click needs no motion.
    assert {t, []} = Touch.translate_all(t, [{:ev_abs, :abs_x, 0}])

    assert {_t, [%Mouse{kind: "down", x: 0, y: 1}]} =
             Touch.translate_all(t, [{:ev_key, :btn_left, 1}])
  end

  test "explicit syn_reports still end frames, and nothing trails the last one" do
    t = touch()

    frames =
      [{:ev_key, :btn_touch, 1}] ++
        at(1, 1) ++ [syn()] ++ at(7, 1) ++ [syn(), {:ev_key, :btn_touch, 0}, syn()]

    assert kinds(Touch.translate_all(t, frames)) == [
             {"down", 0, 0},
             {"drag", 1, 0},
             {"up", 1, 0}
           ]
  end

  test "requires size and cell_at" do
    assert_raise ArgumentError, ~r/:size/, fn -> Touch.new(cell_at: & &1) end
    assert_raise ArgumentError, ~r/:cell_at/, fn -> Touch.new(size: {1, 1}) end
  end

  test "scales the controller's axes to the panel and clamps" do
    t = touch(axes: %{x: {0, 4095}, y: {100, 200}})

    assert kinds(Touch.translate_all(t, [{:ev_abs, :abs_mt_tracking_id, 1} | at(4095, 200)])) ==
             [{"down", 3, 1}]

    assert kinds(Touch.translate_all(t, [{:ev_abs, :abs_mt_tracking_id, 1} | at(9_999, -5)])) ==
             [{"down", 3, 0}]
  end

  test "takes a degenerate axis range as pixels" do
    t = touch(axes: %{x: {5, 5}, y: {0, 0}})

    assert kinds(Touch.translate_all(t, [{:ev_key, :btn_touch, 1} | at(13, 99)])) == [
             {"down", 2, 1}
           ]
  end

  test "swaps and inverts the axes when the controller does not follow the panel" do
    down = fn t -> kinds(Touch.translate_all(t, [{:ev_key, :btn_touch, 1} | at(2, 9)])) end

    assert down.(touch()) == [{"down", 0, 1}]
    assert down.(touch(invert_x: true)) == [{"down", 3, 1}]
    assert down.(touch(invert_y: true)) == [{"down", 0, 0}]
    # x along the panel's height: axis x = 2 is panel y = 2, axis y = 9 is panel x = 9.
    assert down.(touch(swap_xy: true, axes: %{x: {0, 15}, y: {0, 23}})) == [{"down", 1, 0}]
  end

  test "a finger that stays in its cell emits nothing more, and lifting outside the grid still ends it" do
    outside = fn {x, y} -> if x < 12, do: {div(x, 6), div(y, 8)}, else: :outside end
    t = touch(cell_at: outside)

    {t, [%Mouse{kind: "down", x: 0, y: 0}]} =
      Touch.translate_all(t, [{:ev_abs, :abs_mt_tracking_id, 3} | at(1, 1)])

    {t, []} = Touch.translate_all(t, at(4, 3))
    {t, []} = Touch.translate_all(t, at(20, 3))

    {t, [%Mouse{kind: "up", x: 0, y: 0}]} =
      Touch.translate_all(t, [{:ev_abs, :abs_mt_tracking_id, -1}, {:ev_key, :btn_touch, 0}])

    # And nothing at all without a contact.
    assert {^t, []} = Touch.translate_all(t, [syn()])
    assert {^t, []} = Touch.translate_all(t, [{:ev_msc, :msc_timestamp, 5}])
    assert {^t, []} = Touch.translate_all(t, [])
  end

  test "a release with no contact on the grid emits nothing" do
    t = touch()
    assert {_t, []} = Touch.translate_all(t, [{:ev_key, :btn_touch, 0}])
    assert {_t, []} = Touch.translate_all(t, :disconnect)
  end

  test "maps through a rotated raster's cell_at" do
    raster = Raster.new(size: {24, 16}, format: Mono, rotate: 90)
    t = Touch.new(size: {24, 16}, cell_at: &Raster.cell_at(raster, &1))

    # Panel pixel (5, 10) is the app's (10, 18): column 1, row 2 of the turned 2×3 grid.
    assert kinds(Touch.translate_all(t, [{:ev_abs, :abs_mt_tracking_id, 1} | at(5, 10)])) ==
             [{"down", 1, 2}]
  end
end
