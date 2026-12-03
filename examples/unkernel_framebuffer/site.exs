# Builds a static site that boots this example's firmware in a browser tab:
# the firmware packed into two files, nerves_system_unkernel's boot page, and
# the unkernel web SDK. Any static host that answers Range requests serves it
# (GitHub Pages does).
#
#   MIX_TARGET=unkernel mix firmware
#   elixir site.exs [--out DIR] [--firmware FILE] [--host-tools DIR]
#
#   * `--out` - where the site goes (default `_site`)
#   * `--firmware` - the .fw to pack (default: the one `mix firmware` wrote)
#   * `--host-tools` - the `priv/host` directory of a nerves_system_unkernel
#     checkout, for a boot page newer than the dependency's (default: the
#     dependency's own)
#
# Needs Node 24 or later with npm, and fwup.
#
# The steps are the ones of nerves_system_unkernel's example-gallery/build.exs,
# for one firmware that is already built:
#
#   1. install the host tools in `_build/site/host` (`npm ci`);
#   2. boot the firmware in Node until IEx and record the disk blocks the boot
#      read (`check --record`), when the tools can;
#   3. pack it, those blocks first (`pack --boot`);
#   4. copy the boot page as `run.html`, its modules, and the SDK's web build;
#   5. write an `index.html` that goes straight to the running device.

defmodule Site do
  @app "unkernel_framebuffer"
  @title "raster_ex_ratatui"
  @source "https://github.com/mcass19/raster_ex_ratatui/tree/main/examples/unkernel_framebuffer"
  @ready "Interactive Elixir"

  # What the boot page imports, beside the SDK.
  @page [
    {"web/index.html", "run.html"},
    {"web/styles.css", "styles.css"},
    {"web/vm-sw.js", "vm-sw.js"},
    {"web/vm-ws.js", "vm-ws.js"},
    {"nerves-loader.mjs", "nerves-loader.mjs"},
    {"extents.mjs", "extents.mjs"},
    {"snapshots.mjs", "snapshots.mjs"},
    {"preview.mjs", "preview.mjs"}
  ]

  def run(argv) do
    here = __DIR__

    {opts, [], []} =
      OptionParser.parse(argv, strict: [out: :string, firmware: :string, host_tools: :string])

    out = Path.expand(opts[:out] || "_site", here)
    firmware = Path.expand(opts[:firmware] || default_firmware(here), here)
    tools = Path.expand(opts[:host_tools] || "deps/nerves_system_unkernel/priv/host", here)

    File.exists?(firmware) ||
      fail("no firmware at #{firmware}: run `MIX_TARGET=unkernel mix firmware` first")

    File.exists?(Path.join(tools, "boot.mjs")) ||
      fail("no host tools at #{tools}: run `MIX_TARGET=unkernel mix deps.get` first")

    host = install(tools, Path.join(here, "_build/site/host"))
    image = Path.join([out, "firmware", @app])
    File.rm_rf!(out)
    File.mkdir_p!(Path.dirname(image))

    pack(host, firmware, image)
    page(host, out)
    File.write!(Path.join(out, "index.html"), index())
    # GitHub Pages' Jekyll would drop the SDK's `_chunks` directory.
    File.write!(Path.join(out, ".nojekyll"), "")

    size = File.stat!(image <> ".data").size
    IO.puts("\n#{out}: #{Float.round(size / 1_048_576, 1)} MiB of firmware, open #{url()}")
  end

  defp default_firmware(here) do
    env = System.get_env("MIX_ENV", "dev")
    Path.join(here, "_build/unkernel_#{env}/nerves/images/#{@app}.fw")
  end

  # A copy of the tools with their dependencies, as the mix tasks keep one in
  # ~/.cache: the checkout itself stays untouched.
  defp install(tools, host) do
    File.rm_rf!(host)
    File.mkdir_p!(Path.dirname(host))
    File.cp_r!(tools, host)
    cmd!("npm", ["ci", "--omit=dev", "--no-audit", "--no-fund"], host)
    host
  end

  defp pack(host, firmware, image) do
    boot = Path.join(host, "boot.mjs")

    if File.read!(boot) =~ "--record" do
      reads = Path.join(host, "reads.json")

      cmd!(
        "node",
        [boot, "check", firmware, "--expect", @ready, "--quiet", "--record", reads],
        host
      )

      cmd!("node", [boot, "pack", firmware, "-o", image, "--boot", reads], host)
    else
      cmd!("node", [boot, "pack", firmware, "-o", image], host)
    end
  end

  defp page(host, out) do
    for {from, to} <- @page, do: File.cp!(Path.join(host, from), Path.join(out, to))

    sdk = Path.join(host, "node_modules/unkernel/dist")
    sdk_out = Path.join(out, "unkernel")
    File.mkdir_p!(Path.join(sdk_out, "_chunks"))

    # web.mjs, and beside it the GL renderer of SDKs that have one.
    for file <- ["web.mjs", "virgl.mjs", "virgl.wasm"], File.exists?(Path.join(sdk, file)) do
      File.cp!(Path.join(sdk, file), Path.join(sdk_out, file))
    end

    for file <- File.ls!(Path.join(sdk, "_chunks")), String.ends_with?(file, ".mjs") do
      File.cp!(Path.join([sdk, "_chunks", file]), Path.join([sdk_out, "_chunks", file]))
    end
  end

  # The boot page takes the image and its looks from the query string.
  defp url do
    query =
      URI.encode_query(
        extents: "firmware/#{@app}",
        title: @title,
        source: @source,
        screen: "large"
      )

    "run.html?" <> query
  end

  defp index do
    """
    <!doctype html>
    <html lang="en">
    <meta charset="utf-8">
    <title>#{@title} on Nerves, in this tab</title>
    <meta http-equiv="refresh" content="0; url=#{url() |> String.replace("&", "&amp;")}">
    <p><a href="#{url() |> String.replace("&", "&amp;")}">Boot the device</a></p>
    </html>
    """
  end

  defp cmd!(command, args, dir) do
    IO.puts("$ #{Enum.join([command | args], " ")}")

    case System.cmd(command, args, cd: dir, into: IO.stream(), stderr_to_stdout: true) do
      {_, 0} -> :ok
      {_, status} -> fail("#{command} failed with exit status #{status}")
    end
  end

  defp fail(message) do
    IO.puts(:stderr, "site.exs: " <> message)
    System.halt(1)
  end
end

Site.run(System.argv())
