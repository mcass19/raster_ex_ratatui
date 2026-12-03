defmodule UnkernelFramebuffer.ProbeTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureIO

  alias UnkernelFramebuffer.Probe

  doctest Probe

  @moduletag :tmp_dir

  # What the page gives the device (unkernel's kwinput driver): a keyboard with
  # every key code below BTN_MISC, some of which input_event has no name for
  # and hands over as integers, a relative mouse, and an absolute tablet with a
  # mouse's buttons and no btn_touch.
  defmodule Input do
    def enumerate do
      [
        {"/dev/input/event0",
         %{name: "kwinput keyboard", report_info: [ev_key: [:key_a, :key_b, 84, :key_enter]]}},
        {"/dev/input/event1",
         %{
           name: "kwinput mouse",
           report_info: [ev_key: [:btn_left], ev_rel: [:rel_x, :rel_y, :rel_wheel]]
         }},
        {"/dev/input/event2",
         %{
           name: "kwinput tablet",
           report_info: [
             ev_key: [:btn_left, :btn_right, :btn_middle],
             ev_rel: [:rel_wheel],
             ev_abs: [abs_x: %{min: 0, max: 32_767}, abs_y: %{min: 0, max: 32_767}]
           ]
         }}
      ]
    end
  end

  defmodule NoInput do
    def enumerate, do: []
  end

  defp panel(root, bpp) do
    graphics = Path.join(root, "sys/class/graphics/fb0")
    console = Path.join(root, "sys/class/vtconsole/vtcon0")
    Enum.each([graphics, console, Path.join(root, "dev")], &File.mkdir_p!/1)
    File.write!(Path.join(graphics, "virtual_size"), "640,480\n")
    File.write!(Path.join(graphics, "bits_per_pixel"), "#{bpp}\n")
    File.write!(Path.join(graphics, "stride"), "#{640 * div(bpp, 8)}\n")
    File.write!(Path.join(console, "name"), "(S) dummy device\n")
    File.write!(Path.join(root, "dev/fb0"), "")
  end

  test "reports the framebuffer, the consoles, and what each input device is for", %{
    tmp_dir: root
  } do
    panel(root, 32)

    assert %{
             framebuffer:
               {:ok,
                %{
                  width: 640,
                  height: 480,
                  bits_per_pixel: 32,
                  stride: 2560,
                  format: RasterExRatatui.PixelFormat.XRGB8888
                }},
             consoles: [{"vtcon0", "(S) dummy device"}],
             input: [keyboard, mouse, tablet]
           } = Probe.report(root: root, input: Input)

    assert %{path: "/dev/input/event0", role: :keyboard, buttons: [], relative: false} = keyboard
    assert %{role: nil, buttons: [:btn_left], relative: true} = mouse

    assert %{
             role: :touch,
             buttons: [:btn_left, :btn_right, :btn_middle],
             axes: %{abs_x: {0, 32_767}, abs_y: {0, 32_767}},
             relative: true
           } = tablet
  end

  test "a depth the library cannot pack, and a framebuffer that is not there", %{tmp_dir: root} do
    assert %{framebuffer: {:error, {:enoent, _path}}, consoles: [], input: []} =
             Probe.report(root: root, input: NoInput)

    panel(root, 24)

    assert %{framebuffer: {:ok, %{bits_per_pixel: 24, format: :unsupported}}} =
             Probe.report(root: root, input: NoInput)

    assert Probe.bars(root: root) == {:error, :unsupported}
  end

  test "prints the report", %{tmp_dir: root} do
    panel(root, 32)

    assert capture_io(fn -> Probe.print(root: root, input: Input) end) == """
           fb0      640x480, 32 bpp, stride 2560 -> RasterExRatatui.PixelFormat.XRGB8888
           console  vtcon0: (S) dummy device
           input    /dev/input/event0 "kwinput keyboard" -> keyboard
           input    /dev/input/event1 "kwinput mouse" -> unused (buttons btn_left, relative)
           input    /dev/input/event2 "kwinput tablet" -> touch (buttons btn_left btn_right btn_middle, axes abs_x 0..32767 abs_y 0..32767, relative)
           """
  end

  test "bars fill the framebuffer", %{tmp_dir: root} do
    panel(root, 32)

    assert Probe.bars(root: root) == :ok
    assert <<0, 0, 255, 0, _rest::binary>> = frame = File.read!(Path.join(root, "dev/fb0"))
    assert byte_size(frame) == 640 * 480 * 4
    assert binary_part(frame, byte_size(frame) - 4, 4) == <<255, 255, 255, 0>>

    assert Probe.bars(root: Path.join(root, "nowhere")) ==
             {:error, {:enoent, Path.join(root, "nowhere/sys/class/graphics/fb0/virtual_size")}}
  end
end
