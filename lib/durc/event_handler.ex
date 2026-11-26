defmodule Durc.EventHandler do
  @moduledoc """
  The behaviour of a module that handles the events of many resources.

  The default `c:Durc.Events.handle_event/4` of a `use Durc.Events` module
  forwards the event to its `:event_handler`, with the module itself as
  first argument:

      defmodule MyApp.Crud.Events do
        @behaviour Durc.EventHandler

        @impl true
        def handle_event(events, action, old, new, opts) do
          # an update goes to the old topics too, so a listener of the
          # old query learns that the entity left
          topics =
            [old, new]
            |> Enum.reject(&is_nil/1)
            |> Enum.flat_map(&events.topics/1)
            |> Enum.uniq()

          for topic <- topics do
            Phoenix.PubSub.broadcast(MyApp.PubSub, topic, {action, old, new, opts[:actor]})
          end
        end
      end

      defmodule MyApp.Files do
        use Durc.Events, crud: MyApp.Files.Crud, event_handler: MyApp.Crud.Events
      end

  `opts` are the options of the event: the value of the `:event` key of the
  options of the operation, e.g.
  `MyApp.Files.update(file, attrs, event: [actor: user])`.

  A listener subscribes to `MyApp.Files.topic(params)`.
  """

  @doc """
  Handles an event of the `events` module. See `c:Durc.Events.handle_event/4`.
  """
  @callback handle_event(
              events :: module(),
              Durc.Events.action(),
              old :: Durc.Crud.entity() | nil,
              new :: Durc.Crud.entity() | nil,
              Durc.Crud.opts()
            ) :: any()
end
