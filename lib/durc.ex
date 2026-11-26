defmodule Durc do
  @moduledoc """
  CRUD behaviours and default implementations for Elixir.

    * `Durc.Crud` - the behaviour every CRUD module implements.
    * `Durc.Ecto` - the default implementation on top of Ecto.
    * `Durc.Events` - the events of a resource, on top of its CRUD module.
    * `Durc.EventHandler` - the behaviour of a module that handles the events.
    * `Durc.Topics` - builds the event topics of a resource.
  """
end
