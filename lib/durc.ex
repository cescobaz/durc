defmodule Durc do
  @moduledoc """
  CRUD behaviours and default implementations for Elixir.

    * `Durc.Crud` - the behaviour every CRUD module implements.
    * `Durc.Ecto` - the default implementation on top of Ecto.
    * `Durc.Events` - the events of a resource, on top of its CRUD module.
    * `Durc.Events.Adapter` - the adapter between the events and the engine
      that carries them, e.g. a `Phoenix.PubSub`.
    * `Durc.Topics` - builds the event topics of a resource.
  """
end
