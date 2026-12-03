defmodule UnkernelFramebuffer.ApplicationTest do
  use ExUnit.Case, async: true

  alias UnkernelFramebuffer.Application, as: App

  doctest UnkernelFramebuffer

  test "with a configured surface, a task tries it after the supervisor is up" do
    assert [{DynamicSupervisor, panels}, {Task, start}] = App.children({:ok, scale: 2})
    assert panels[:name] == UnkernelFramebuffer.Panels
    assert start == (&UnkernelFramebuffer.start_surface/0)
  end

  test "without one (the host) there is only the supervisor to start it under" do
    assert [{DynamicSupervisor, _panels}] = App.children(:error)
  end
end
