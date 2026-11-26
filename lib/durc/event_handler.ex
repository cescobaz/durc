defmodule Durc.EventHandler do
  @moduledoc """
  The behaviour of a module that handles the events of many resources.

  A `use Durc.Events` module calls its `:event_handler` after every
  successful create, update and delete, with the module itself as first
  argument:

      defmodule MyApp.Crud.Events do
        @behaviour Durc.EventHandler

        @impl true
        def handle_event(events, action, old, new, opts) do
          # an update goes to the old topics too, so a listener of the
          # old query learns that the entity left
          for topic <- events.topics([old, new]) do
            Phoenix.PubSub.broadcast(MyApp.PubSub, topic, {action, old, new, opts[:actor]})
          end
        end

        @impl true
        def subscribe(events, params, _opts) do
          Phoenix.PubSub.subscribe(MyApp.PubSub, events.topic(params))
        end

        @impl true
        def unsubscribe(events, params, _opts) do
          Phoenix.PubSub.unsubscribe(MyApp.PubSub, events.topic(params))
        end
      end

      defmodule MyApp.Files do
        use Durc.Events, crud: MyApp.Files.Crud, event_handler: MyApp.Crud.Events
      end

  `opts` are the options of the event: the value of the `:event` key of the
  options of the operation, e.g.
  `MyApp.Files.update(file, attrs, event: [actor: user])`.

  A listener subscribes with `MyApp.Files.subscribe(params)`, which calls
  `c:subscribe/3` with the same params:

      MyApp.Files.subscribe(%{organization_id: "o1"})
      # MyApp.Crud.Events.subscribe(MyApp.Files, %{organization_id: "o1"}, [])

  Like `c:handle_event/5`, the handler gets the raw data and decides what
  to do with it. The topic of the params is `events.topic(params)`, but
  the handler is free to do something else: subscribe to more than one
  topic, refuse some params, use another transport.

  `c:subscribe/3` and `c:unsubscribe/3` are optional. Without them, a
  listener subscribes by hand to `MyApp.Files.topic(params)`.
  """

  @doc """
  Handles the event of a successful create, update or delete of the
  `events` module.

  | action    | old               | new                |
  | --------- | ----------------- | ------------------ |
  | `:create` | `nil`             | the created entity |
  | `:update` | the entity before | the entity after   |
  | `:delete` | the entity before | `nil`              |

  `opts` are the options of the event. The returned value is ignored.

  It can publish the event, e.g. to a `Phoenix.PubSub`, on the topics of
  `old` and of `new`: `events.topics([old, new])`.
  """
  @callback handle_event(
              events :: module(),
              Durc.Events.action(),
              old :: Durc.Crud.entity() | nil,
              new :: Durc.Crud.entity() | nil,
              Durc.Crud.opts()
            ) :: any()

  @doc """
  Subscribes the calling process to the events of the entities of the
  `events` module that match `params`.

  The topic of the params is `events.topic(params)`.

  `opts` are the options given to `subscribe/2` of the events module. The
  returned value is returned to the caller.
  """
  @callback subscribe(events :: module(), Durc.Crud.params(), opts :: keyword()) :: any()

  @doc """
  Unsubscribes the calling process from the events of the entities of the
  `events` module that match `params`.
  """
  @callback unsubscribe(events :: module(), Durc.Crud.params(), opts :: keyword()) :: any()

  @optional_callbacks subscribe: 3, unsubscribe: 3
end
