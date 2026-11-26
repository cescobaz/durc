defmodule Durc.Events.Adapter do
  @moduledoc """
  The adapter between the events of the resources and the engine that
  carries them, e.g. a `Phoenix.PubSub`.

  An adapter is responsible for:

    * the engine: where the events are published and how a listener
      subscribes;
    * the shape of the messages;
    * the topics: which ones to use and how to build them (by default
      with `Durc.Topics`).

  One adapter serves many resources:

      defmodule MyApp.EventsAdapter do
        use Durc.Events.Adapter

        @impl true
        def handle_event(events, action, old, new, opts) do
          # an update goes to the old topics too, so a listener of the
          # old query learns that the entity left
          for topic <- topics(events, [old, new]) do
            Phoenix.PubSub.broadcast(MyApp.PubSub, topic, {action, old, new, opts[:actor]})
          end
        end

        @impl true
        def subscribe(events, params, _opts) do
          Phoenix.PubSub.subscribe(MyApp.PubSub, topic(events, params))
        end

        @impl true
        def unsubscribe(events, params, _opts) do
          Phoenix.PubSub.unsubscribe(MyApp.PubSub, topic(events, params))
        end
      end

      defmodule MyApp.Files do
        use Durc.Events, crud: MyApp.Files.Crud, adapter: MyApp.EventsAdapter
      end

  Every callback gets the events module (`MyApp.Files`) as first argument,
  and the raw data: the adapter decides what to do with it.

  ## Events

  A `use Durc.Events` module calls `c:handle_event/5` after every
  successful create, update and delete. `opts` are the options of the
  event: the value of the `:event` key of the options of the operation,
  e.g. `MyApp.Files.update(file, attrs, event: [actor: user])`.

  ## Topics

  `use Durc.Events.Adapter` defines `c:topic/2` and `c:topics/2`, built by
  `Durc.Topics` from the `:name` and the `:topic_keys` of the events module:

      MyApp.EventsAdapter.topic(MyApp.Files, %{organization_id: "o1"})
      # "File/id:*/organization_id:o1"

      MyApp.EventsAdapter.topics(MyApp.Files, [old, new])
      # ["File/id:f1/organization_id:o1", "File/id:f1/organization_id:*", ...]

  Both can be overridden, to name the topics in another way:

      @impl true
      def topic(events, params), do: "v2:" <> super(events, params)

      @impl true
      def topics(events, entities), do: Enum.map(super(events, entities), &("v2:" <> &1))

  ## Subscribe

  A listener subscribes with `MyApp.Files.subscribe(params)`, which calls
  `c:subscribe/3` with the same params:

      MyApp.Files.subscribe(%{organization_id: "o1"})
      # MyApp.EventsAdapter.subscribe(MyApp.Files, %{organization_id: "o1"}, [])

  The adapter is free to do something else than one topic: subscribe to
  more than one, refuse some params, use another transport.

  `c:subscribe/3` and `c:unsubscribe/3` are optional.
  """

  @typedoc "A `use Durc.Events` module."
  @type events :: module()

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
  `old` and of `new`: `topics(events, [old, new])`.
  """
  @callback handle_event(
              events(),
              Durc.Events.action(),
              old :: Durc.Crud.entity() | nil,
              new :: Durc.Crud.entity() | nil,
              Durc.Crud.opts()
            ) :: any()

  @doc """
  Returns the topic to subscribe to for the entities of the `events`
  module that match `params`.

  A listener of `topic(events, params)` receives the events of every
  entity that `c:Durc.Crud.get_many/2` returns for the same `params`.
  """
  @callback topic(events(), Durc.Crud.params()) :: Durc.Events.topic()

  @doc """
  Returns every topic an event of an entity of the `events` module is
  published to, without duplicates.

  It holds `topic(events, params)` for every `params` that match the entity.

  It also takes a list of entities and returns the topics of all of them,
  still without duplicates. A `nil` in the list is skipped, so the `old`
  and the `new` of an event can be given as they are:

      topics(events, [old, new])
  """
  @callback topics(events(), Durc.Crud.entity() | [Durc.Crud.entity() | nil]) ::
              [Durc.Events.topic()]

  @doc """
  Subscribes the calling process to the events of the entities of the
  `events` module that match `params`.

  The topic of the params is `topic(events, params)`.

  `opts` are the options given to `subscribe/2` of the events module. The
  returned value is returned to the caller.
  """
  @callback subscribe(events(), Durc.Crud.params(), opts :: keyword()) :: any()

  @doc """
  Unsubscribes the calling process from the events of the entities of the
  `events` module that match `params`.
  """
  @callback unsubscribe(events(), Durc.Crud.params(), opts :: keyword()) :: any()

  @optional_callbacks subscribe: 3, unsubscribe: 3

  defmacro __using__(_opts) do
    quote do
      @behaviour Durc.Events.Adapter

      @impl Durc.Events.Adapter
      def topic(events, params), do: Durc.Events.Adapter.topic(events, params)

      @impl Durc.Events.Adapter
      def topics(events, entities), do: Durc.Events.Adapter.topics(events, entities)

      defoverridable topic: 2, topics: 2
    end
  end

  @doc """
  Default `c:topic/2`, built by `Durc.Topics.topic/3` from the `:name` and
  the `:topic_keys` of the `events` module.
  """
  @spec topic(events(), Durc.Crud.params()) :: Durc.Events.topic()
  def topic(events, params) do
    {name, keys} = name_and_keys(events)
    Durc.Topics.topic(name, keys, params)
  end

  @doc """
  Default `c:topics/2`, built by `Durc.Topics.topics/3` from the `:name` and
  the `:topic_keys` of the `events` module.

  Takes an entity or a list of entities, and returns unique topics.
  """
  @spec topics(events(), Durc.Crud.entity() | [Durc.Crud.entity() | nil]) ::
          [Durc.Events.topic()]
  def topics(events, entities) when is_list(entities) do
    {name, keys} = name_and_keys(events)

    entities
    |> Enum.reject(&is_nil/1)
    |> Enum.flat_map(&Durc.Topics.topics(name, keys, &1))
    |> Enum.uniq()
  end

  def topics(events, entity), do: topics(events, [entity])

  defp name_and_keys(events) do
    config = events.__durc_events__()
    {Map.get(config, :name) || events, Map.get(config, :topic_keys) || [:id]}
  end
end
