defmodule Durc.Events do
  @moduledoc """
  The events of a resource: the behaviour and a wrapper of a CRUD module.

  A `Durc.Crud` module is pure: it changes the data and nothing else.
  The events live here, on top of it.

  ## The wrapper

      defmodule MyApp.Files do
        use Durc.Events,
          crud: MyApp.Files.Crud,
          name: "File",
          topic_keys: [:id, :organization_id, {:parent_id, :nil_as_value}],
          event_handler: MyApp.Crud.Events
      end

  `MyApp.Files` has the same API as `MyApp.Files.Crud` (it implements
  `Durc.Crud` too). Its `create/2`, `update/3` and `delete/2` call the
  CRUD module, then `handle_event/4` when the operation succeeds:

      MyApp.Files.update(file_or_id, %{name: "b.txt"})
      # MyApp.Files.Crud.update(file_or_id, %{name: "b.txt"}, [])
      # MyApp.Files.handle_event(:update, old, new, [])

  The reads (`get_query/2`, `get_many/2`, `get/2`, `count/1`) only call the
  CRUD module.

  ## The options of an operation

  `create/2`, `update/3` and `delete/2` split their options in two:

    * the `:event` key holds the options of the event. Its value is passed
      to `handle_event/4`, `[]` when the key is missing;
    * every other key is passed to the CRUD module.

  So the handler never gets the options of the CRUD, and the CRUD never
  gets the ones of the event:

      MyApp.Files.update(file, attrs, preload: [:organization], event: [actor: user])
      # MyApp.Files.Crud.update(file, attrs, preload: [:organization])
      # MyApp.Files.handle_event(:update, old, new, actor: user)

  ## Options

    * `:crud` - the `Durc.Crud` module. Required.
    * `:name` - the name of the resource in the topics, the first part of
      every topic: `"File/id:*"`. A string or an atom: `"File"`, `:file` or
      a module like `MyApp.Files.File` (which gives `"MyApp.Files.File/id:*"`).
      Defaults to the wrapper module.
    * `:topic_keys` - the fields that build the topics, a list of
      `t:Durc.Topics.key/0`. Defaults to `[:id]`. See "Topic keys".

  ## Topic keys

  The CRUD module can filter on many fields, but every topic key doubles
  the topics of an entity. So the `:topic_keys` are a short list.

  It is your responsibility to make them match the query of the CRUD
  module. The library does not check it.

    * A key must be a field the query filters on. With any other key, no
      params can fill it: it is always `*` in the topic.
    * A field where a missing or `nil` param means "the value is `nil`"
      must be a `{key, :nil_as_value}` key, and the other way round:

          defmodule MyApp.Files.Crud do
            use Durc.Ecto,
              repo: MyApp.Repo,
              schema: MyApp.Files.File,
              nil_as_value: [:parent_id]
          end

          defmodule MyApp.Files do
            use Durc.Events,
              crud: MyApp.Files.Crud,
              name: "File",
              topic_keys: [:id, :organization_id, {:parent_id, :nil_as_value}]
          end

          params = %{organization_id: "o1"}
          MyApp.Files.get_many(params)    # the root files of o1
          MyApp.Files.topic(params)  # "File/id:*/organization_id:o1/parent_id:nil"

  Then the topic and the query of the same params select the same entities.

  The special value `:any` asks for any value of a key, in the topic and,
  with `Durc.Ecto`, in the query:

      params = %{organization_id: "o1", parent_id: :any}
      MyApp.Files.get_many(params)    # every file of o1
      MyApp.Files.topic(params)  # "File/id:*/organization_id:o1/parent_id:*"

  A filter that is not a topic key (like `name`) is not in the topic: the
  topic is then wider than the query, and the listener filters the events.

  Every function can be overridden.

  ## Transactions

  Inside a transaction, use the CRUD module and send the events after
  the commit, with the `notify/3` of the wrapper:

      MyApp.Repo.transaction(fn ->
        with {:ok, new, old} <- MyApp.Files.Crud.update(id, attrs),
             :ok <- something_else(new) do
          {:ok, new, old}
        else
          {:error, reason} -> MyApp.Repo.rollback(reason)
        end
      end)
      |> MyApp.Files.notify(:update, actor: user)
      # {:ok, new, old} and the event when committed
      # {:error, reason} and no event when rolled back

  ## Notify

  `notify(result, action, opts \\ [])` takes the result of an operation of
  the CRUD module, calls `handle_event/4` when it is a success, and returns
  the result:

      MyApp.Files.Crud.create(attrs) |> MyApp.Files.notify(:create)
      MyApp.Files.Crud.update(id, attrs) |> MyApp.Files.notify(:update, actor: user)
      MyApp.Files.Crud.delete(id) |> MyApp.Files.notify(:delete)

  `opts` are the options of the event, passed as they are to
  `handle_event/4`. See `notify/4` for the results it takes.
  """

  @typedoc "The name of an event topic, e.g. `\"File/id:*/organization_id:o1\"`."
  @type topic :: String.t()

  @typedoc "The operation of an event."
  @type action :: :create | :update | :delete

  @typedoc "The options of `use Durc.Events`, as a map, with the wrapper module."
  @type config :: %{
          required(:module) => module(),
          required(:crud) => module(),
          optional(atom()) => term()
        }

  @doc """
  Returns the topic to subscribe to for the entities that match `params`.

  A listener of `topic(params)` receives the events of every entity
  that `c:Durc.Crud.get_many/2` returns for the same `params`.
  """
  @callback topic(Durc.Crud.params()) :: topic()

  @doc """
  Returns every topic an event of `entity` is published to, without
  duplicates.

  It holds `topic(params)` for every `params` that match the entity.

  It also takes a list of entities and returns the topics of all of them,
  still without duplicates. A `nil` in the list is skipped, so the `old`
  and the `new` of an event can be given as they are:

      topics([old, new])
  """
  @callback topics(Durc.Crud.entity() | [Durc.Crud.entity() | nil]) :: [topic()]

  @doc """
  Handles the event of a successful create, update or delete.

  | action    | old               | new                |
  | --------- | ----------------- | ------------------ |
  | `:create` | `nil`             | the created entity |
  | `:update` | the entity before | the entity after   |
  | `:delete` | the entity before | `nil`              |

  `opts` are the options of the event: the value of the `:event` key of
  the options of the operation. The returned value is ignored.

  It can publish the event, e.g. to a `Phoenix.PubSub`, on the topics of
  `old` and of `new`: `topics([old, new])`.
  """
  @callback handle_event(
              action(),
              old :: Durc.Crud.entity() | nil,
              new :: Durc.Crud.entity() | nil,
              Durc.Crud.opts()
            ) :: any()

  @options [:crud, :name, :topic_keys, :event_handler]

  defmacro __using__(opts) do
    quote bind_quoted: [opts: opts] do
      @behaviour Durc.Crud
      @behaviour Durc.Events

      @durc_events Durc.Events.__config__(__MODULE__, opts)

      @doc false
      def __durc_events__, do: @durc_events

      @impl Durc.Crud
      def get_query(params, opts \\ []), do: @durc_events.crud.get_query(params, opts)

      @impl Durc.Crud
      def get_many(params, opts \\ []), do: @durc_events.crud.get_many(params, opts)

      @impl Durc.Crud
      def get(params, opts \\ []), do: @durc_events.crud.get(params, opts)

      @impl Durc.Crud
      def count(params), do: @durc_events.crud.count(params)

      @impl Durc.Crud
      def create(attrs, opts \\ []) do
        {event, opts} = Keyword.pop(opts, :event, [])

        attrs
        |> @durc_events.crud.create(opts)
        |> notify(:create, event)
      end

      @impl Durc.Crud
      def update(entity_or_id, attrs, opts \\ []) do
        {event, opts} = Keyword.pop(opts, :event, [])

        entity_or_id
        |> @durc_events.crud.update(attrs, opts)
        |> notify(:update, event)
      end

      @impl Durc.Crud
      def delete(entity_or_id, opts \\ []) do
        {event, opts} = Keyword.pop(opts, :event, [])

        entity_or_id
        |> @durc_events.crud.delete(opts)
        |> notify(:delete, event)
      end

      @doc """
      Calls `handle_event/4` when `result` is the successful result of the
      `action`, then returns `result`. See `Durc.Events.notify/4`.
      """
      def notify(result, action, opts \\ []) do
        Durc.Events.notify(result, __MODULE__, action, opts)
      end

      @impl Durc.Events
      def topic(params), do: Durc.Events.topic(@durc_events, params)

      @impl Durc.Events
      def topics(entity), do: Durc.Events.topics(@durc_events, entity)

      @impl Durc.Events
      def handle_event(action, old, new, opts) do
        Durc.Events.handle_event(@durc_events, action, old, new, opts)
      end

      defoverridable get_query: 1,
                     get_query: 2,
                     get_many: 1,
                     get_many: 2,
                     get: 1,
                     get: 2,
                     count: 1,
                     create: 1,
                     create: 2,
                     update: 2,
                     update: 3,
                     delete: 1,
                     delete: 2,
                     topic: 1,
                     topics: 1,
                     handle_event: 4,
                     notify: 2,
                     notify: 3
    end
  end

  @doc false
  def __config__(module, opts) do
    opts = Keyword.validate!(opts, @options)

    (is_atom(opts[:crud]) and opts[:crud] != nil) ||
      raise ArgumentError, "use Durc.Events expects the :crud option to be a module"

    opts |> Map.new() |> Map.put(:module, module)
  end

  @doc """
  Calls `c:handle_event/4` of the `events` module when `result` is the
  successful result of the `action`, then returns `result`.

  The expected results are the ones of `Durc.Crud`:

    * `:create` - `{:ok, new}`
    * `:update` - `{:ok, new, old}`
    * `:delete` - `{:ok, old}`

  Any other result, like `{:error, reason}`, is returned untouched.

  It also takes the result of a transaction whose function returns one of
  these results. `Repo.transaction/1` wraps it in `{:ok, result}`: the
  wrapper is removed, so the returned value is the result itself.

      Repo.transaction(fn -> MyApp.Files.Crud.update(id, attrs) end)
      |> Durc.Events.notify(MyApp.Files, :update)
      # {:ok, new, old}, not {:ok, {:ok, new, old}}

  A `use Durc.Events` module has the shorter `notify/3`:
  `MyApp.Files.notify(result, :update)`.

  `opts` are the options of the event, passed as they are to
  `c:handle_event/4` (here they are not under the `:event` key).

      MyApp.Files.Crud.update(id, attrs)
      |> Durc.Events.notify(MyApp.Files, :update, actor: user)
  """
  @spec notify(result, module(), action(), Durc.Crud.opts()) :: result when result: term()
  def notify(result, events, action, opts \\ [])

  # the result of a transaction: {:ok, result}
  def notify({:ok, {:ok, _} = result}, events, action, opts) when action != :update do
    notify(result, events, action, opts)
  end

  def notify({:ok, {:ok, _, _} = result}, events, :update, opts) do
    notify(result, events, :update, opts)
  end

  def notify({:ok, {:error, _} = result}, _events, action, _opts)
      when action in [:create, :update, :delete] do
    result
  end

  def notify({:ok, new} = result, events, :create, opts) do
    events.handle_event(:create, nil, new, opts)
    result
  end

  def notify({:ok, new, old} = result, events, :update, opts) do
    events.handle_event(:update, old, new, opts)
    result
  end

  def notify({:ok, old} = result, events, :delete, opts) do
    events.handle_event(:delete, old, nil, opts)
    result
  end

  def notify(result, _events, action, _opts) when action in [:create, :update, :delete] do
    result
  end

  @doc """
  Default `c:topic/1`, built by `Durc.Topics.topic/3`.
  """
  @spec topic(config(), Durc.Crud.params()) :: topic()
  def topic(config, params) do
    Durc.Topics.topic(name(config), topic_keys(config), params)
  end

  @doc """
  Default `c:topics/1`, built by `Durc.Topics.topics/3`.

  Takes an entity or a list of entities, and returns unique topics.
  """
  @spec topics(config(), Durc.Crud.entity() | [Durc.Crud.entity() | nil]) :: [topic()]
  def topics(config, entities) when is_list(entities) do
    name = name(config)
    keys = topic_keys(config)

    entities
    |> Enum.reject(&is_nil/1)
    |> Enum.flat_map(&Durc.Topics.topics(name, keys, &1))
    |> Enum.uniq()
  end

  def topics(config, entity), do: topics(config, [entity])

  @doc """
  Default `c:handle_event/4`: calls the `:event_handler`, if any, with the
  wrapper module as first argument.
  """
  @spec handle_event(config(), action(), term(), term(), Durc.Crud.opts()) :: any()
  def handle_event(%{event_handler: handler} = config, action, old, new, opts)
      when handler != nil do
    handler.handle_event(config.module, action, old, new, opts)
  end

  def handle_event(_config, _action, _old, _new, _opts), do: :ok

  defp name(%{name: name}) when name != nil, do: name
  defp name(config), do: config.module

  defp topic_keys(%{topic_keys: keys}) when keys != nil, do: keys
  defp topic_keys(_config), do: [:id]
end
