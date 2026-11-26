if Code.ensure_loaded?(Ecto) do
  defmodule Durc.Ecto do
    @moduledoc """
    The default `Durc.Crud` implementation on top of Ecto.

        defmodule MyApp.Files.Crud do
          use Durc.Ecto,
            repo: MyApp.Repo,
            schema: MyApp.Files.File,
            topic_keys: [:id, :organization_id, {:parent_id, :nil_as_nil}]
        end

        MyApp.Files.Crud.create(%{name: "a.txt", organization_id: "o1"})
        MyApp.Files.Crud.get(%{"organization_id" => "o1", "limit" => 10})
        MyApp.Files.Crud.count(%{organization_id: "o1"})
        MyApp.Files.Crud.update(file_or_id, %{name: "b.txt"})
        MyApp.Files.Crud.delete(file_or_id)

    It needs the optional `:ecto` dependency.

    ## Options

      * `:repo` - the Ecto repo. Required.
      * `:schema` - the Ecto schema. Required. It must have a `changeset/2`
        function, used by `create/1` and `update/2`.
      * `:query` - the module that validates the params. See "Params".
      * `:order_by` - the order of `get/2`, as in `Ecto.Query.order_by/3`.
        Defaults to the primary key, ascending.
      * `:name` - the name of the resource in the topics. Defaults to the schema.
      * `:topic_keys` - the keys of the topics, see `Durc.Topics`.
        Defaults to the primary key.

    ## Returned values

      * `get/2` returns `{:ok, entities}`, `count/1` returns `{:ok, integer}`.
        Invalid params return the error of the query module (by default
        `{:error, %Ecto.Changeset{}}`).
      * `create/1`, `update/2` and `delete/1` return `{:ok, entity}` or
        `{:error, %Ecto.Changeset{}}`.
      * `update/2` and `delete/1` return `{:error, :not_found}` when the id
        does not exist.

    ## Params

    The params are validated, then every value that is not `nil` becomes an
    equality filter. Three params are not filters:

      * `offset` and `limit` - the pagination.
      * `order_by` - the order, e.g. `"-size,name"` or `[desc: :size, asc: :name]`,
        see `Durc.Ecto.OrderBy`. Defaults to the `:order_by` option.

    Without the `:query` option, the fields of the schema are the filters,
    every field can be used in `order_by` and there is no default limit.

    With the `:query` option, the module decides the filters. It must have a
    `validate/1` function that returns `{:ok, map_or_struct}` or `{:error, reason}`:

        defmodule MyApp.Files.Crud.Query do
          use Ecto.Schema
          import Ecto.Changeset

          @primary_key false
          embedded_schema do
            field :offset, :integer, default: 0
            field :limit, :integer, default: 25
            field :order_by, Durc.Ecto.OrderBy, fields: [:name, :size]
            field :organization_id, :binary_id
          end

          def validate(params) do
            %__MODULE__{}
            |> cast(params, [:offset, :limit, :order_by, :organization_id])
            |> validate_required([:organization_id])
            |> apply_action(:validate)
          end
        end

    Only the fields of the query module can be filters, and a required field
    makes a filter mandatory. Without an `order_by` field, the order can not
    be changed by the params.

    ## Options of `get/2` and `get_query/2`

      * `:preload` - the associations to preload.

    ## Overrides

    Every function can be overridden. The default functions call each other
    through the CRUD module, so `get/2` and `count/1` use a custom `get_query/2`.

        defmodule MyApp.Files.Crud do
          use Durc.Ecto, repo: MyApp.Repo, schema: MyApp.Files.File
          import Ecto.Query

          # hide the soft deleted files
          @impl true
          def get_query(params, opts) do
            with {:ok, query} <- super(params, opts) do
              {:ok, where(query, [f], is_nil(f.deleted_at))}
            end
          end

          # soft delete
          @impl true
          def delete(%MyApp.Files.File{} = file) do
            file
            |> Ecto.Changeset.change(deleted_at: DateTime.utc_now(:second))
            |> MyApp.Repo.update()
          end
        end

    `filter/2` and `paginate/2` help to write a `get_query/2` from scratch.
    """

    import Ecto.Query

    @options [:repo, :schema, :query, :order_by, :name, :topic_keys]
    @pagination [:offset, :limit]
    @reserved [:order_by | @pagination]

    @typedoc "The options of `use Durc.Ecto`, as a map, with the CRUD module."
    @type config :: %{
            required(:module) => module(),
            required(:repo) => module(),
            required(:schema) => module(),
            optional(atom()) => term()
          }

    defmacro __using__(opts) do
      quote bind_quoted: [opts: opts] do
        @behaviour Durc.Crud

        @durc_config Durc.Ecto.__config__(__MODULE__, opts)

        @doc false
        def __durc__, do: @durc_config

        @impl Durc.Crud
        def get_query(params, opts \\ []), do: Durc.Ecto.get_query(@durc_config, params, opts)

        @impl Durc.Crud
        def get(params, opts \\ []), do: Durc.Ecto.get(@durc_config, params, opts)

        @impl Durc.Crud
        def count(params), do: Durc.Ecto.count(@durc_config, params)

        @impl Durc.Crud
        def create(attrs), do: Durc.Ecto.create(@durc_config, attrs)

        @impl Durc.Crud
        def update(entity_or_id, attrs), do: Durc.Ecto.update(@durc_config, entity_or_id, attrs)

        @impl Durc.Crud
        def delete(entity_or_id), do: Durc.Ecto.delete(@durc_config, entity_or_id)

        @impl Durc.Crud
        def topic(params), do: Durc.Ecto.topic(@durc_config, params)

        @impl Durc.Crud
        def topics(entity), do: Durc.Ecto.topics(@durc_config, entity)

        defoverridable get_query: 1,
                       get_query: 2,
                       get: 1,
                       get: 2,
                       count: 1,
                       create: 1,
                       update: 2,
                       delete: 1,
                       topic: 1,
                       topics: 1
      end
    end

    @doc false
    def __config__(module, opts) do
      opts = Keyword.validate!(opts, @options)

      for key <- [:repo, :schema] do
        (is_atom(opts[key]) and opts[key] != nil) ||
          raise ArgumentError, "use Durc.Ecto expects the #{inspect(key)} option to be a module"
      end

      opts |> Map.new() |> Map.put(:module, module)
    end

    @doc """
    Default `c:Durc.Crud.get_query/2`: validates `params`, then builds the
    query with the filters, the order, the pagination and the preloads.
    """
    @spec get_query(config(), Durc.Crud.params(), Durc.Crud.opts()) ::
            Durc.Crud.result(Ecto.Query.t())
    def get_query(config, params, opts \\ []) do
      with {:ok, validated} <- validate(config, params) do
        query =
          config.schema
          |> filter(validated)
          |> order_by(^(Map.get(validated, :order_by) || order(config)))
          |> paginate(validated)
          |> preload(^Keyword.get(opts, :preload, []))

        {:ok, query}
      end
    end

    @doc """
    Default `c:Durc.Crud.get/2`: runs the query of `get_query/2`.
    """
    @spec get(config(), Durc.Crud.params(), Durc.Crud.opts()) :: Durc.Crud.result([struct()])
    def get(config, params, opts \\ []) do
      with {:ok, query} <- config.module.get_query(params, opts) do
        {:ok, config.repo.all(query)}
      end
    end

    @doc """
    Default `c:Durc.Crud.count/1`: counts the rows of the query of
    `get_query/2`, without its order, pagination and preloads.
    """
    @spec count(config(), Durc.Crud.params()) :: Durc.Crud.result(non_neg_integer())
    def count(config, params) do
      with {:ok, query} <- config.module.get_query(params, []) do
        query =
          Enum.reduce([:order_by, :limit, :offset, :preload], query, &exclude(&2, &1))

        {:ok, config.repo.aggregate(query, :count)}
      end
    end

    @doc """
    Default `c:Durc.Crud.create/1`: inserts the changeset of the schema.
    """
    @spec create(config(), Durc.Crud.attrs()) :: Durc.Crud.result(struct())
    def create(config, attrs) do
      config.schema
      |> struct()
      |> config.schema.changeset(attrs)
      |> config.repo.insert()
    end

    @doc """
    Default `c:Durc.Crud.update/2`: updates the entity with the changeset
    of the schema. An id is fetched first.
    """
    @spec update(config(), struct() | Durc.Crud.id(), Durc.Crud.attrs()) ::
            Durc.Crud.result(struct())
    def update(%{schema: schema} = config, %{__struct__: schema} = entity, attrs) do
      entity
      |> schema.changeset(attrs)
      |> config.repo.update()
    end

    def update(config, id, attrs) do
      with {:ok, entity} <- fetch(config, id) do
        config.module.update(entity, attrs)
      end
    end

    @doc """
    Default `c:Durc.Crud.delete/1`: deletes the entity. An id is fetched first.
    """
    @spec delete(config(), struct() | Durc.Crud.id()) :: Durc.Crud.result(struct())
    def delete(%{schema: schema} = config, %{__struct__: schema} = entity) do
      config.repo.delete(entity)
    end

    def delete(config, id) do
      with {:ok, entity} <- fetch(config, id) do
        config.module.delete(entity)
      end
    end

    @doc """
    Default `c:Durc.Crud.topic/1`, built by `Durc.Topics.topic/3`.
    """
    @spec topic(config(), Durc.Crud.params()) :: Durc.Crud.topic()
    def topic(config, params) do
      Durc.Topics.topic(name(config), topic_keys(config), params)
    end

    @doc """
    Default `c:Durc.Crud.topics/1`, built by `Durc.Topics.topics/3`.
    """
    @spec topics(config(), struct()) :: [Durc.Crud.topic()]
    def topics(config, entity) do
      Durc.Topics.topics(name(config), topic_keys(config), entity)
    end

    @doc """
    Adds an equality filter for every value of `filters` that is not `nil`.

    `filters` is a map or a struct. The `:offset`, `:limit` and `:order_by`
    keys are ignored.

        Durc.Ecto.filter(MyApp.Files.File, %{organization_id: "o1", parent_id: nil, limit: 10})
        # from f in MyApp.Files.File, where: f.organization_id == ^"o1"
    """
    @spec filter(Ecto.Queryable.t(), map()) :: Ecto.Query.t()
    def filter(queryable, filters) when is_map(filters) do
      filters
      |> to_map()
      |> Map.drop(@reserved)
      |> Enum.reduce(Ecto.Queryable.to_query(queryable), fn
        {_field, nil}, query -> query
        {field, value}, query -> where(query, [e], field(e, ^field) == ^value)
      end)
    end

    @doc """
    Adds the `:offset` and the `:limit` of `params` to the query, when not `nil`.
    """
    @spec paginate(Ecto.Queryable.t(), map()) :: Ecto.Query.t()
    def paginate(queryable, params) when is_map(params) do
      Enum.reduce(@pagination, Ecto.Queryable.to_query(queryable), fn key, query ->
        case {key, Map.get(params, key)} do
          {_key, nil} -> query
          {:offset, offset} -> offset(query, ^offset)
          {:limit, limit} -> limit(query, ^limit)
        end
      end)
    end

    defp validate(%{query: query}, params) when query != nil, do: query.validate(params)

    # No query module: the fields of the schema are the filters.
    defp validate(%{schema: schema}, params) do
      fields = schema.__schema__(:fields) -- schema.__schema__(:embeds)

      types =
        fields
        |> Map.new(&{&1, schema.__schema__(:type, &1)})
        |> Map.merge(%{
          offset: :integer,
          limit: :integer,
          order_by: Ecto.ParameterizedType.init(Durc.Ecto.OrderBy, fields: fields)
        })

      {%{}, types}
      |> Ecto.Changeset.cast(to_map(params), Map.keys(types))
      |> Ecto.Changeset.validate_number(:offset, greater_than_or_equal_to: 0)
      |> Ecto.Changeset.validate_number(:limit, greater_than_or_equal_to: 0)
      |> Ecto.Changeset.apply_action(:validate)
    end

    defp fetch(_config, nil), do: {:error, :not_found}

    defp fetch(config, id) do
      case config.repo.get(config.schema, id) do
        nil -> {:error, :not_found}
        entity -> {:ok, entity}
      end
    end

    defp order(%{order_by: order_by}) when order_by != nil, do: order_by
    defp order(config), do: Enum.map(primary_key(config), &{:asc, &1})

    defp name(%{name: name}) when name != nil, do: name
    defp name(config), do: config.schema

    defp topic_keys(%{topic_keys: keys}) when keys != nil, do: keys
    defp topic_keys(config), do: primary_key(config)

    defp primary_key(config), do: config.schema.__schema__(:primary_key)

    defp to_map(%_{} = struct), do: Map.from_struct(struct)
    defp to_map(map), do: map
  end
end
