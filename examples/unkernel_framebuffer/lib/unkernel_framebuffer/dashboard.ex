defmodule UnkernelFramebuffer.Dashboard do
  @moduledoc """
  The app on the screen: two tabs under a tab bar, and a hint line.

      ╭ raster_ex_ratatui on unkernel ────────────────────╮
      │ Nerves │ Device                                   │
      ╰───────────────────────────────────────────────────╯
                       the tab on screen
       space replay  tab next  q quit

  `UnkernelFramebuffer.Dashboard.Nerves` draws the Nerves mark on a canvas, over and over; `UnkernelFramebuffer.Dashboard.Device` shows the panel, the BEAM at work, and the last key and pointer event.

  It is an ordinary `ExRatatui.App` on the reducer runtime and knows nothing about pixels: `UnkernelFramebuffer.Surface` runs it on the framebuffer, `UnkernelFramebuffer.run/1` in a terminal.

  ## Keys and pointer

  | Input | Action |
  | ----- | ------ |
  | `tab` / `back_tab`, `1`, `2` | switch tabs |
  | a click on a tab's title | switch to it |
  | `space`, `enter`, or a click on the Nerves tab | draw the mark again |
  | `q` | quit |

  Quitting stops the app. On the screen the surface starts a fresh one, since the panel has nothing else to show.

  ## Frames

  The Nerves tab asks for its next frame itself, with a `send_after` command each time one arrives, so a device that renders slower than `frame_ms:` (an option, default 50) never has more than one frame waiting. Only the tab on screen causes renders: the Device tab's samples are still taken once a second while the Nerves tab is up, and shown when it is back.
  """

  use ExRatatui.App, runtime: :reducer

  alias ExRatatui.Command
  alias ExRatatui.Event.Key
  alias ExRatatui.Event.Mouse
  alias ExRatatui.Event.Resize
  alias ExRatatui.Layout
  alias ExRatatui.Layout.Rect
  alias ExRatatui.Style
  alias ExRatatui.Subscription
  alias ExRatatui.Text.Line
  alias ExRatatui.Text.Span
  alias ExRatatui.Widgets.Block
  alias ExRatatui.Widgets.Paragraph
  alias ExRatatui.Widgets.Tabs
  alias UnkernelFramebuffer.Dashboard.Device
  alias UnkernelFramebuffer.Dashboard.Nerves

  @titles ["Nerves", "Device"]
  @jump %{"1" => 0, "2" => 1}
  @bar_height 3

  @impl ExRatatui.App
  def init(opts) do
    panel = Keyword.get(opts, :surface)
    cell_size = cell_size(panel)
    size = size(panel, opts)

    nerves =
      opts |> Nerves.init() |> Nerves.fit(body(size), cell_size) |> Nerves.restart(now())

    state = %{
      active: 0,
      size: size,
      cell_size: cell_size,
      panel: panel,
      nerves: nerves,
      device: Device.init()
    }

    {:ok, state, commands: [next_frame(state)]}
  end

  @impl ExRatatui.App
  def update({:event, %Key{code: "q", kind: "press", modifiers: []}}, state), do: {:stop, state}

  def update({:event, %Key{kind: "press"} = key}, state) do
    state = put_in(state.device.key, key)

    case key do
      %Key{code: "tab"} -> show(state, turn(state.active, 1))
      %Key{code: "back_tab"} -> show(state, turn(state.active, -1))
      %Key{code: code, modifiers: []} when is_map_key(@jump, code) -> show(state, @jump[code])
      %Key{code: code} when code in [" ", "enter"] and state.active == 0 -> replay(state)
      _other -> {:noreply, state, render?: state.active == 1}
    end
  end

  def update({:event, %Mouse{} = mouse}, state) do
    state = put_in(state.device.pointer, mouse)

    case {mouse.kind, mouse.y < @bar_height, tab_at(mouse.x)} do
      {"down", true, index} when is_integer(index) -> show(state, index)
      {"down", false, _tab} when state.active == 0 -> replay(state)
      _elsewhere -> {:noreply, state, render?: state.active == 1}
    end
  end

  def update({:event, %Resize{width: width, height: height}}, state) do
    size = {width, height}

    {:noreply,
     %{state | size: size, nerves: Nerves.fit(state.nerves, body(size), state.cell_size)}}
  end

  # A frame of the drawing on screen. One from a drawing that was replaced, or
  # that arrives while the other tab is up, ends its chain here.
  def update(
        {:info, {:frame, generation}},
        %{active: 0, nerves: %{generation: generation}} = state
      ) do
    {status, nerves} = Nerves.tick(state.nerves, now())
    state = %{state | nerves: nerves}
    {:noreply, state, commands: [next_frame(state)], render?: status == :render}
  end

  def update({:info, :sample}, state),
    do: {:noreply, update_in(state.device, &Device.tick/1), render?: state.active == 1}

  def update(_message, state), do: {:noreply, state, render?: false}

  @impl ExRatatui.App
  def subscriptions(_state), do: [Subscription.interval(:sample, 1_000, :sample)]

  @impl ExRatatui.App
  def render(state, %{width: width, height: height}) do
    [bar, body, hints] = layout(width, height)

    tabs = %Tabs{
      titles: @titles,
      selected: state.active,
      style: %Style{fg: :gray},
      # No :bold here: the raster brightens bold colours, and bright black on cyan is hard to read.
      highlight_style: %Style{fg: :black, bg: :light_cyan},
      block: %Block{
        title: " raster_ex_ratatui on unkernel ",
        borders: [:all],
        border_type: :rounded,
        border_style: %Style{fg: :dark_gray}
      }
    }

    tab =
      case state.active do
        0 -> Nerves.render(state.nerves, body, state.cell_size, state.panel)
        1 -> Device.render(state.device, body, state.panel)
      end

    [{tabs, bar}] ++ tab ++ [{hint_line(state.active), hints}]
  end

  @doc """
  The tab index `step` tabs away from `index`, wrapping at both ends.

  ## Examples

      iex> UnkernelFramebuffer.Dashboard.turn(1, 1)
      0

      iex> UnkernelFramebuffer.Dashboard.turn(0, -1)
      1
  """
  @spec turn(non_neg_integer(), integer()) :: non_neg_integer()
  def turn(index, step), do: Integer.mod(index + step, length(@titles))

  @doc """
  The index of the tab whose title is at column `x` of the tab bar, or `nil` for the border, the divider, or the empty rest of the bar.

  The bar draws, after its one-column border, each title padded by a space on both sides, with a one-column divider between two titles: `│ Nerves │ Device │`.

  ## Examples

      iex> Enum.map([0, 1, 8, 9, 10, 17, 18], &UnkernelFramebuffer.Dashboard.tab_at/1)
      [nil, 0, 0, nil, 1, 1, nil]
  """
  @spec tab_at(integer()) :: non_neg_integer() | nil
  def tab_at(x) do
    @titles
    |> Enum.map(&(String.length(&1) + 2))
    |> Enum.with_index()
    |> Enum.reduce_while(1, fn {width, index}, start ->
      if x >= start and x < start + width,
        do: {:halt, {:found, index}},
        else: {:cont, start + width + 1}
    end)
    |> case do
      {:found, index} -> index
      _past_the_titles -> nil
    end
  end

  @doc """
  The rect the tab on screen is drawn in on a `{width, height}` grid, or `nil` while the size is unknown.

  ## Examples

      iex> UnkernelFramebuffer.Dashboard.body({53, 30})
      %ExRatatui.Layout.Rect{x: 0, y: 3, width: 53, height: 26}

      iex> UnkernelFramebuffer.Dashboard.body(nil)
      nil
  """
  @spec body({pos_integer(), pos_integer()} | nil) :: Rect.t() | nil
  def body(nil), do: nil

  def body({width, height}) do
    [_bar, body, _hints] = layout(width, height)
    body
  end

  # Switching to the Nerves tab starts its drawing, and its frames, over.
  defp show(%{active: active} = state, active), do: {:noreply, state, render?: active == 1}
  defp show(state, 0), do: replay(%{state | active: 0})
  defp show(state, 1), do: {:noreply, %{state | active: 1}}

  defp replay(state) do
    state = update_in(state.nerves, &Nerves.restart(&1, now()))
    {:noreply, state, commands: [next_frame(state)]}
  end

  defp next_frame(%{nerves: nerves}),
    do: Command.send_after(nerves.frame_ms, {:frame, nerves.generation})

  defp now, do: System.monotonic_time(:millisecond)

  # The grid: a surface says it, a terminal only at its first resize.
  defp size(%{grid_size: size}, _opts), do: size

  defp size(nil, opts) do
    case {opts[:width], opts[:height]} do
      {width, height} when is_integer(width) and is_integer(height) -> {width, height}
      _unknown -> nil
    end
  end

  # A terminal's cells are about twice as high as wide.
  defp cell_size(%{cell_size: cell_size}), do: cell_size
  defp cell_size(nil), do: {8, 16}

  defp layout(width, height) do
    area = %Rect{x: 0, y: 0, width: width, height: height}
    Layout.split(area, :vertical, [{:length, @bar_height}, {:fill, 1}, {:length, 1}])
  end

  defp hint_line(active) do
    replay = if active == 0, do: [{"space", "replay"}], else: []

    spans =
      Enum.flat_map(replay ++ [{"tab", "next"}, {"q", "quit"}], fn {key, action} ->
        [
          %Span{content: " #{key}", style: %Style{fg: :light_yellow, modifiers: [:bold]}},
          %Span{content: " #{action} ", style: %Style{fg: :gray}}
        ]
      end)

    %Paragraph{text: %Line{spans: spans}}
  end
end
