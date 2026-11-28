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
          adapter: MyApp.EventsAdapter
      end

  `MyApp.Files` has the same API as `MyApp.Files.Crud` (it implements
  `Durc.Crud` too). Its `create/2`, `update/3` and `delete/2` call the
  CRUD module, then the `:adapter` when the operation succeeds:

      MyApp.Files.update(file_or_id, %{name: "b.txt"})
      # MyApp.Files.Crud.update(file_or_id, %{name: "b.txt"}, [])
      # MyApp.EventsAdapter.handle_event(MyApp.Files, :update, old, new, [])

  The reads (`get_query/2`, `get_many/2`, `get/2`, `count/2`, `contains?/3`) only call the
  CRUD module.

  ## The options of an operation

  `create/2`, `update/3` and `delete/2` split their options in two:

    * the `:event` key holds the options of the event. Its value is passed
      to the adapter, `[]` when the key is missing;
    * every other key is passed to the CRUD module.

  So the adapter never gets the options of the CRUD, and the CRUD never
  gets the ones of the event:

      MyApp.Files.update(file, attrs, preload: [:organization], event: [actor: user])
      # MyApp.Files.Crud.update(file, attrs, preload: [:organization])
      # MyApp.EventsAdapter.handle_event(MyApp.Files, :update, old, new, actor: user)

  ## Options

    * `:crud` - the `Durc.Crud` module. Required.
    * `:name` - the name of the resource in the topics, the first part of
      every topic: `"File/id:*"`. A string or an atom: `"File"`, `:file` or
      a module like `MyApp.Files.File` (which gives `"MyApp.Files.File/id:*"`).
      Defaults to the wrapper module.
    * `:topic_keys` - the fields that build the topics, a list of
      `t:Durc.Topics.key/0`. Defaults to `[:id]`. See "Topic keys".
      The adapter reads `:name` and `:topic_keys` to name the
      topics: the events module itself has no topic function.
    * `:adapter` - the module that publishes the events, see
      `Durc.Events.Adapter`. Required: without it the events go nowhere, and
      the pure CRUD module is all that is needed.

  ## Subscribe

  A listener subscribes to the events of a query with `subscribe/2`:

      MyApp.Files.subscribe(%{organization_id: "o1"})
      MyApp.Files.unsubscribe(%{organization_id: "o1"})

  It calls `subscribe/3` of the `:adapter` with the params. The
  adapter knows where the events are published and how the topics are
  named. See `Durc.Events.Adapter`.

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
              topic_keys: [:id, :organization_id, {:parent_id, :nil_as_value}],
              adapter: MyApp.EventsAdapter
          end

          params = %{organization_id: "o1"}
          MyApp.Files.get_many(params)    # the root files of o1
          MyApp.EventsAdapter.topic(MyApp.Files, params)
          # "File/id:*/organization_id:o1/parent_id:nil"

  Then the topic and the query of the same params select the same entities.

  The special value `:any` asks for any value of a key, in the topic and,
  with `Durc.Ecto`, in the query:

      params = %{organization_id: "o1", parent_id: :any}
      MyApp.Files.get_many(params)    # every file of o1
      MyApp.EventsAdapter.topic(MyApp.Files, params)
      # "File/id:*/organization_id:o1/parent_id:*"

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
  the CRUD module, calls the adapter when it is a success, and returns
  the result:

      MyApp.Files.Crud.create(attrs) |> MyApp.Files.notify(:create)
      MyApp.Files.Crud.update(id, attrs) |> MyApp.Files.notify(:update, actor: user)
      MyApp.Files.Crud.delete(id) |> MyApp.Files.notify(:delete)

  `opts` are the options of the event, passed as they are to
  the adapter. See `notify/4` for the results it takes.
  """

  @typedoc "The name of an event topic, e.g. `\"File/id:*/organization_id:o1\"`."
  @type topic :: String.t()

  @typedoc "The operation of an event."
  @type action :: :create | :update | :delete

  @typedoc "The options of `use Durc.Events`, as a map, with the wrapper module."
  @type config :: %{
          required(:module) => module(),
          required(:crud) => module(),
          required(:adapter) => module(),
          optional(atom()) => term()
        }

  @doc """
  Subscribes the calling process to the events of the entities that match
  `params`.

  The default calls `c:Durc.Events.Adapter.subscribe/3` of the `:adapter`.
  """
  @callback subscribe(Durc.Crud.params(), opts :: keyword()) :: any()

  @doc """
  Unsubscribes the calling process from the events of the entities that
  match `params`.

  The default calls `c:Durc.Events.Adapter.unsubscribe/3` of the `:adapter`.
  """
  @callback unsubscribe(Durc.Crud.params(), opts :: keyword()) :: any()

  @optional_callbacks subscribe: 2, unsubscribe: 2

  @options [:crud, :name, :topic_keys, :adapter]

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
      def count(params, opts \\ []), do: @durc_events.crud.count(params, opts)

      @impl Durc.Crud
      def contains?(params, entity_or_id, opts \\ []) do
        @durc_events.crud.contains?(params, entity_or_id, opts)
      end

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
      Calls the adapter when `result` is the successful result of the
      `action`, then returns `result`. See `Durc.Events.notify/4`.
      """
      def notify(result, action, opts \\ []) do
        Durc.Events.notify(result, __MODULE__, action, opts)
      end

      @impl Durc.Events
      def subscribe(params, opts \\ []) do
        Durc.Events.subscribe(@durc_events, params, opts)
      end

      @impl Durc.Events
      def unsubscribe(params, opts \\ []) do
        Durc.Events.unsubscribe(@durc_events, params, opts)
      end

      defoverridable get_query: 1,
                     get_query: 2,
                     get_many: 1,
                     get_many: 2,
                     get: 1,
                     get: 2,
                     count: 1,
                     count: 2,
                     contains?: 2,
                     contains?: 3,
                     create: 1,
                     create: 2,
                     update: 2,
                     update: 3,
                     delete: 1,
                     delete: 2,
                     notify: 2,
                     notify: 3,
                     subscribe: 1,
                     subscribe: 2,
                     unsubscribe: 1,
                     unsubscribe: 2
    end
  end

  @doc false
  def __config__(module, opts) do
    opts = Keyword.validate!(opts, @options)

    for key <- [:crud, :adapter] do
      (is_atom(opts[key]) and opts[key] != nil) ||
        raise ArgumentError, "use Durc.Events expects the #{inspect(key)} option to be a module"
    end

    opts |> Map.new() |> Map.put(:module, module)
  end

  @doc """
  Calls `c:Durc.Events.Adapter.handle_event/5` of the `:adapter` of the
  `events` module when `result` is the successful result of the `action`,
  then returns `result`.

  The adapter gets the entity before and after the operation:

  | action    | old               | new                |
  | --------- | ----------------- | ------------------ |
  | `:create` | `nil`             | the created entity |
  | `:update` | the entity before | the entity after   |
  | `:delete` | the entity before | `nil`              |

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

  `opts` are the options of the event, passed as they are to the adapter
  (here they are not under the `:event` key).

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
    handle_event(events, :create, nil, new, opts)
    result
  end

  def notify({:ok, new, old} = result, events, :update, opts) do
    handle_event(events, :update, old, new, opts)
    result
  end

  def notify({:ok, old} = result, events, :delete, opts) do
    handle_event(events, :delete, old, nil, opts)
    result
  end

  def notify(result, _events, action, _opts) when action in [:create, :update, :delete] do
    result
  end

  @doc """
  Default `c:subscribe/2`: calls `c:Durc.Events.Adapter.subscribe/3` of the
  `:adapter` with the events module and the `params`.

  Raises when the `:adapter` has no `subscribe/3`.
  """
  @spec subscribe(config(), Durc.Crud.params(), keyword()) :: any()
  def subscribe(config, params, opts \\ []) do
    adapter!(config, :subscribe).subscribe(config.module, params, opts)
  end

  @doc """
  Default `c:unsubscribe/2`: calls `c:Durc.Events.Adapter.unsubscribe/3` of
  the `:adapter` with the events module and the `params`.
  """
  @spec unsubscribe(config(), Durc.Crud.params(), keyword()) :: any()
  def unsubscribe(config, params, opts \\ []) do
    adapter!(config, :unsubscribe).unsubscribe(config.module, params, opts)
  end

  # Calls the adapter of the events module.
  defp handle_event(events, action, old, new, opts) do
    events.__durc_events__().adapter.handle_event(events, action, old, new, opts)
  end

  # The adapter, which must have the optional `function`.
  defp adapter!(%{adapter: adapter} = config, function) do
    if Code.ensure_loaded?(adapter) and function_exported?(adapter, function, 3) do
      adapter
    else
      raise ArgumentError,
            "#{inspect(config.module)}.#{function}/2 needs #{inspect(adapter)}.#{function}/3, " <>
              "see Durc.Events.Adapter"
    end
  end
end
