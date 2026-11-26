if Code.ensure_loaded?(Ecto) do
  defmodule Durc.Ecto do
    @moduledoc """
    The default `Durc.Crud` implementation on top of Ecto.

        defmodule MyApp.Files.Crud do
          use Durc.Ecto,
            repo: MyApp.Repo,
            schema: MyApp.Files.File
        end

        MyApp.Files.Crud.create(%{name: "a.txt", organization_id: "o1"})
        MyApp.Files.Crud.get(%{"organization_id" => "o1", "limit" => 10})
        MyApp.Files.Crud.count(%{organization_id: "o1"})
        MyApp.Files.Crud.update(file_or_id, %{name: "b.txt"})
        MyApp.Files.Crud.delete(file_or_id)

    It needs the optional `:ecto` dependency.

    It has no side effects. For the events, see `Durc.Events`.

    ## Options

      * `:repo` - the Ecto repo. Required.
      * `:schema` - the Ecto schema. Required. It must have a `changeset/2`
        function, used by `create/2` and `update/3`.
      * `:query` - the module that validates the params. See "Params".
      * `:order_by` - the order of `get/2`, as in `Ecto.Query.order_by/3`.
        Defaults to the primary key, ascending.
      * `:nil_as_nil` - the fields where a missing or `nil` param means
        "the value is `nil`". See "Nil as nil". Defaults to `[]`.
      * `:lock` - whether `update/3` and `delete/2` lock the row (`FOR UPDATE`)
        when they read it by id. Defaults to `true` on PostgreSQL and MySQL,
        `false` on the other databases.

    ## Update and delete by id

    Given an id, `update/3` and `delete/2` read the entity and write it in
    one transaction, with the row locked (see the `:lock` option). So the
    `old` of `{:ok, new, old}` is the entity the update was applied to, and
    two updates at the same time do not overwrite each other.

    Given an entity, there is no read: `old` is the given entity.

    ## Returned values

      * `get/2` returns `{:ok, entities}`, `count/1` returns `{:ok, integer}`.
        Invalid params return the error of the query module (by default
        `{:error, %Ecto.Changeset{}}`).
      * `create/2` and `delete/2` return `{:ok, entity}`, `update/3` returns
        `{:ok, new, old}`. On invalid data they return
        `{:error, %Ecto.Changeset{}}`.
      * `update/3` and `delete/2` return `{:error, :not_found}` when the id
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

    ## Nil as nil

    By default a missing or `nil` param is not a filter. For the fields of
    the `:nil_as_nil` option it is: the query selects the rows where the
    column is `NULL`.

        use Durc.Ecto,
          repo: MyApp.Repo,
          schema: MyApp.Files.File,
          nil_as_nil: [:parent_id]

        get(%{organization_id: "o1"})                    # parent_id IS NULL: the root files
        get(%{organization_id: "o1", parent_id: "p1"})   # parent_id = "p1"

    There is then no way to get the files of every parent. `update/3` and
    `delete/2` by id are not affected.

    ## Query spec

    `get_query_spec/0` returns the fields of the query, see
    `c:Durc.Crud.get_query_spec/0`:

        MyApp.Files.Crud.get_query_spec()
        # [:id, :name, :organization_id, {:parent_id, :nil_as_nil}]

    The fields are the ones of the `:query` module when it is an Ecto
    schema, or the ones of the `:schema`. The `:nil_as_nil` fields are
    always part of it.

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
          def delete(%MyApp.Files.File{} = file, _opts) do
            file
            |> Ecto.Changeset.change(deleted_at: DateTime.utc_now(:second))
            |> MyApp.Repo.update()
          end

          def delete(id, opts), do: super(id, opts)
        end

    `filter/2` and `paginate/2` help to write a `get_query/2` from scratch.
    """

    import Ecto.Query

    @options [:repo, :schema, :query, :order_by, :nil_as_nil, :lock]
    @lock_adapters [Ecto.Adapters.Postgres, Ecto.Adapters.MyXQL]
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
        def create(attrs, opts \\ []), do: Durc.Ecto.create(@durc_config, attrs, opts)

        @impl Durc.Crud
        def update(entity_or_id, attrs, opts \\ []) do
          Durc.Ecto.update(@durc_config, entity_or_id, attrs, opts)
        end

        @impl Durc.Crud
        def delete(entity_or_id, opts \\ []) do
          Durc.Ecto.delete(@durc_config, entity_or_id, opts)
        end

        @impl Durc.Crud
        def get_query_spec, do: Durc.Ecto.get_query_spec(@durc_config)

        defoverridable get_query: 1,
                       get_query: 2,
                       get: 1,
                       get: 2,
                       count: 1,
                       create: 1,
                       create: 2,
                       update: 2,
                       update: 3,
                       delete: 1,
                       delete: 2,
                       get_query_spec: 0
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
          |> filter(validated, config.module.get_query_spec())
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
    Default `c:Durc.Crud.create/2`: inserts the changeset of the schema.
    """
    @spec create(config(), Durc.Crud.attrs(), Durc.Crud.opts()) :: Durc.Crud.result(struct())
    def create(config, attrs, _opts \\ []) do
      config.schema
      |> struct()
      |> config.schema.changeset(attrs)
      |> config.repo.insert()
    end

    @doc """
    Default `c:Durc.Crud.update/3`: updates the entity with the changeset
    of the schema and returns `{:ok, new, old}`.

    An id is read and updated in one transaction, with the row locked.
    """
    @spec update(config(), struct() | Durc.Crud.id(), Durc.Crud.attrs(), Durc.Crud.opts()) ::
            {:ok, struct(), struct()} | {:error, any()}
    def update(config, entity_or_id, attrs, opts \\ [])

    def update(%{schema: schema} = config, %{__struct__: schema} = entity, attrs, _opts) do
      with {:ok, new} <- entity |> schema.changeset(attrs) |> config.repo.update() do
        {:ok, new, entity}
      end
    end

    def update(config, id, attrs, opts) do
      transaction(config, fn ->
        with {:ok, entity} <- fetch(config, id) do
          config.module.update(entity, attrs, opts)
        end
      end)
    end

    @doc """
    Default `c:Durc.Crud.delete/2`: deletes the entity.

    An id is read and deleted in one transaction, with the row locked.
    """
    @spec delete(config(), struct() | Durc.Crud.id(), Durc.Crud.opts()) ::
            Durc.Crud.result(struct())
    def delete(config, entity_or_id, opts \\ [])

    def delete(%{schema: schema} = config, %{__struct__: schema} = entity, _opts) do
      config.repo.delete(entity)
    end

    def delete(config, id, opts) do
      transaction(config, fn ->
        with {:ok, entity} <- fetch(config, id) do
          config.module.delete(entity, opts)
        end
      end)
    end

    @doc """
    Adds an equality filter for every value of `filters` that is not `nil`.

    `filters` is a map or a struct. The `:offset`, `:limit` and `:order_by`
    keys are ignored.

        Durc.Ecto.filter(MyApp.Files.File, %{organization_id: "o1", parent_id: nil, limit: 10})
        # from f in MyApp.Files.File, where: f.organization_id == ^"o1"

    `spec` is the spec of the query, see `c:Durc.Crud.get_query_spec/0`.
    A `{field, :nil_as_nil}` field that is missing or `nil` in `filters`
    adds an `IS NULL` filter:

        Durc.Ecto.filter(MyApp.Files.File, %{organization_id: "o1"}, [{:parent_id, :nil_as_nil}])
        # from f in MyApp.Files.File,
        #   where: f.organization_id == ^"o1", where: is_nil(f.parent_id)
    """
    @spec filter(Ecto.Queryable.t(), map(), [Durc.Crud.field_spec()]) :: Ecto.Query.t()
    def filter(queryable, filters, spec \\ []) when is_map(filters) do
      filters = filters |> to_map() |> Map.drop(@reserved)

      query =
        Enum.reduce(filters, Ecto.Queryable.to_query(queryable), fn
          {_field, nil}, query -> query
          {field, value}, query -> where(query, [e], field(e, ^field) == ^value)
        end)

      for {field, :nil_as_nil} <- spec,
          Map.get(filters, field) == nil,
          reduce: query do
        query -> where(query, [e], is_nil(field(e, ^field)))
      end
    end

    @doc """
    Default `c:Durc.Crud.get_query_spec/0`: the fields of the query, with
    the `:nil_as_nil` option.
    """
    @spec get_query_spec(config()) :: [Durc.Crud.field_spec()]
    def get_query_spec(config) do
      nil_as_nil = Map.get(config, :nil_as_nil) || []

      for field <- Enum.uniq(query_fields(config) ++ nil_as_nil) do
        if field in nil_as_nil, do: {field, :nil_as_nil}, else: field
      end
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
      fields = schema_fields(schema)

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

    # Runs `fun` in a transaction and returns its result. An error result
    # rolls the transaction back.
    defp transaction(config, fun) do
      result =
        config.repo.transaction(fn ->
          case fun.() do
            {:error, reason} -> config.repo.rollback(reason)
            result -> result
          end
        end)

      case result do
        {:ok, result} -> result
        {:error, reason} -> {:error, reason}
      end
    end

    defp fetch(_config, nil), do: {:error, :not_found}

    defp fetch(config, id) do
      queryable = if lock?(config), do: lock(config.schema, "FOR UPDATE"), else: config.schema

      case config.repo.get(queryable, id) do
        nil -> {:error, :not_found}
        entity -> {:ok, entity}
      end
    end

    defp lock?(%{lock: lock}) when is_boolean(lock), do: lock
    defp lock?(config), do: config.repo.__adapter__() in @lock_adapters

    # The fields of the query module when it is an Ecto schema, else the
    # fields of the schema.
    defp query_fields(%{query: query}) when query != nil do
      # ensure_compiled: this also runs while other modules are compiled
      if match?({:module, _}, Code.ensure_compiled(query)) and
           function_exported?(query, :__schema__, 1) do
        query.__schema__(:fields) -- @reserved
      else
        []
      end
    end

    defp query_fields(config), do: schema_fields(config.schema) -- @reserved

    defp schema_fields(schema), do: schema.__schema__(:fields) -- schema.__schema__(:embeds)

    defp order(%{order_by: order_by}) when order_by != nil, do: order_by
    defp order(config), do: Enum.map(primary_key(config), &{:asc, &1})

    defp primary_key(config), do: config.schema.__schema__(:primary_key)

    defp to_map(%_{} = struct), do: Map.from_struct(struct)
    defp to_map(map), do: map
  end
end
