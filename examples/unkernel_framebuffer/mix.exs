defmodule UnkernelFramebuffer.MixProject do
  use Mix.Project

  @app :unkernel_framebuffer
  @version "0.1.0"
  @all_targets [:unkernel]

  def project do
    [
      app: @app,
      version: @version,
      elixir: "~> 1.19",
      archives: [nerves_bootstrap: "~> 1.13"],
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      releases: [{@app, release()}]
    ]
  end

  def application do
    [
      extra_applications: [:logger, :runtime_tools],
      mod: {UnkernelFramebuffer.Application, []}
    ]
  end

  def cli do
    [preferred_targets: [run: :host, test: :host]]
  end

  defp deps do
    [
      # nerves_system_unkernel is a Nerves 2.0 system.
      {:nerves, "~> 2.0.0-pre.5", runtime: false},
      {:nerves_runtime, "~> 0.13.0", targets: @all_targets},

      # The library from this repository (ex_ratatui comes with it). Outside the
      # repository this is `{:raster_ex_ratatui, "~> 0.4"}`.
      {:raster_ex_ratatui, path: "../.."},

      # The page's keyboard and pointer, through evdev. Linux only; it compiles
      # on a Linux host too, so the tests run there.
      {:input_event, "~> 1.4"},

      # Not on Hex yet. `mix firmware` downloads the prebuilt system from the
      # GitHub release with this tag; the dependency also brings the
      # `mix nerves.unkernel.*` tasks.
      {:nerves_system_unkernel,
       github: "SteffenDE/nerves_system_unkernel",
       tag: "v0.2.0",
       runtime: false,
       targets: :unkernel}
    ]
  end

  def release do
    [
      overwrite: true,
      cookie: "#{@app}_cookie",
      include_erts: &Nerves.erts/0,
      steps: [&Nerves.init_release/1, :assemble],
      strip_beams: Mix.env() == :prod or [keep: ["Docs"]]
    ]
  end
end
