defmodule UnkernelFramebuffer.Application do
  @moduledoc false

  use Application

  require Logger

  @impl true
  def start(_type, _args) do
    surface = Application.fetch_env(:unkernel_framebuffer, UnkernelFramebuffer.Surface)
    # On the device, where the logo is about to be drawn for whoever opened the page.
    if match?({:ok, _opts}, surface),
      do: Logger.info("UnkernelFramebuffer: " <> UnkernelFramebuffer.notice())

    opts = [strategy: :one_for_one, name: UnkernelFramebuffer.Supervisor]
    Supervisor.start_link(children(surface), opts)
  end

  @doc false
  # The surface is not a child of this supervisor: a child that fails to start
  # fails the application, and on a device that is a reboot. The framebuffer is
  # the unknown here (`mix nerves.unkernel.run` has no screen at all), so a task
  # tries it once after boot and IEx comes up whatever it finds.
  #
  # `config/target.exs` configures the surface; the host has no framebuffer and
  # runs the dashboard in a terminal via UnkernelFramebuffer.run/0.
  def children(surface) do
    panels = {DynamicSupervisor, name: UnkernelFramebuffer.Panels, strategy: :one_for_one}

    case surface do
      {:ok, _opts} -> [panels, {Task, &UnkernelFramebuffer.start_surface/0}]
      :error -> [panels]
    end
  end
end
