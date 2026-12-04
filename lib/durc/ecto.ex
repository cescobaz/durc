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
        MyApp.Files.Crud.get_many(%{"organization_id" => "o1", "limit" => 10})
        MyApp.Files.Crud.get(%{id: id})
        MyApp.Files.Crud.count(%{organization_id: "o1"})
        MyApp.Files.Crud.contains(%{organization_id: "o1"}, file_or_id)
        MyApp.Files.Crud.update(file_or_id, %{name: "b.txt"})
        MyApp.Files.Crud.delete(file_or_id)

    It needs the optional `:ecto` dependency.

    ## Validated values

    Every function also takes a value that is already validated, and does
    not validate it again:

      * the reads take a struct of the `:query` module in place of the params;
      * `create/2` takes a changeset, or an entity, in place of the attrs;
      * `update/3` takes a changeset in place of the attrs;
      * `delete/2` takes a changeset of the entity in place of the entity.

            {:ok, query} = MyApp.Files.Crud.Query.validate(params)
            MyApp.Files.Crud.get_many(query)

            MyApp.Files.Crud.create(MyApp.Files.File.changeset(%MyApp.Files.File{}, attrs))
            MyApp.Files.Crud.update(file, MyApp.Files.File.changeset(file, attrs))

    A changeset is written as it is, without the `:changeset` option. An
    entity given to `create/2` is inserted with no changeset: a constraint
    of the database raises.

    It has no side effects.

    ## Options

      * `:repo` - the Ecto repo. Required.
      * `:schema` - the Ecto schema. Required. It must have a `changeset/2`
        function, used by `create/2` and `update/3`.
      * `:query` - the module that validates the params. See "Params".
      * `:order_by` - the order of `get_many/2`, as in `Ecto.Query.order_by/3`.
        Defaults to the primary key, ascending.
      * `:filters` - the params that are not equality filters, e.g. a
        search. See "Filters". Defaults to `[]`.
      * `:nil_as_value` - the fields where a missing or `nil` param means
        "the value is `nil`". See "Nil as value". Defaults to `[]`.
      * `:lock` - whether `update/3` and `delete/2` lock the row (`FOR UPDATE`)
        when they read it. Defaults to `true` on PostgreSQL and MySQL,
        `false` on the other databases.

    ## Update and delete

    `update/3` always reads the entity and writes it in one transaction,
    with the row locked (see the `:lock` option). So the `old` of
    `{:ok, new, old}` is the entity the update was applied to, and two
    updates at the same time do not overwrite each other.

    Given an entity, `update/3` uses only its primary key and reads the row
    again: the given entity can be stale, `old` and `new` never are. Its
    other fields, changes and preloads are ignored. When the row is gone,
    it returns `{:error, :not_found}`.

    Inside a transaction of the caller, they run in that transaction and an
    error does not roll it back: the caller decides.

    Given a changeset, `update/3` reads nothing and locks nothing: the
    changeset is written as it is, its first argument is not used, and
    `old` is the data of the changeset.

    Given an id, `delete/2` does the same as `update/3`. Given an entity,
    or a changeset of it, it deletes it without reading it.

    ## Returned values

      * `get_many/2` returns `{:ok, entities}`, `count/2` returns `{:ok, integer}`.
      * `get/2` takes the same params as `get_many/2` and returns
        `{:ok, entity}` when exactly one entity matches, `{:error, :not_found}`
        for none and `{:error, :too_many_results}` for more.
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

    ## Filters

    By default every param is an equality filter on the field of the same
    name. The `:filters` option gives other params a filter of their own.
    The order, the pagination and the preloads stay the default ones.

        use Durc.Ecto,
          repo: MyApp.Repo,
          schema: MyApp.Files.File,
          query: MyApp.Files.Crud.Query,
          filters: [search: {:search, [:name, :description]}, before: :before]

        import Ecto.Query

        def before(query, id), do: where(query, [f], f.id < ^id)

        get_many(%{organization_id: "o1", search: "report", before: 100})

    A filter is one of:

      * `{:search, fields}` - a case-insensitive search: the rows where one
        of the `fields` contains the text of the param. See `search/4`.
        It uses `ILIKE` on PostgreSQL and `LIKE` on the other databases.
      * a function name - a public function of the CRUD module that takes
        the query and the value of the param, and returns the query.
      * a remote function of two arguments, e.g. `&MyApp.Filters.before/2`.

    A param that is missing, `nil` or `:any` is no filter, as for the
    equality filters. With a query module, the param must be one of its
    fields, e.g. `field :search, :string`. Without one, a search param is
    cast to a string and the other ones are passed as they are.

    ## Nil as value

    By default a missing or `nil` param is not a filter. For the fields of
    the `:nil_as_value` option it is: the query selects the rows where the
    column is `NULL`.

        use Durc.Ecto,
          repo: MyApp.Repo,
          schema: MyApp.Files.File,
          nil_as_value: [:parent_id]

        get_many(%{organization_id: "o1"})                    # parent_id IS NULL: the root files
        get_many(%{organization_id: "o1", parent_id: "p1"})   # parent_id = "p1"

    The special value `:any` asks for every value of the field:

        get_many(%{organization_id: "o1", parent_id: :any})   # no filter on parent_id

    `:any` works with every field and means "no filter". It is an atom, so
    it can only come from the code, never from the params of a request.

    `update/3` and `delete/2` by id are not affected.

    ## Options of `get_many/2` and `get_query/2`

      * `:preload` - the associations to preload.

    `count/2` and `contains/3` pass their options to `get_query/2`.

    ## Options of `create/2`, `update/3` and `delete/2`

      * `:preload` - the associations to preload in the returned entities:
        the created entity, both `new` and `old` of an update, the deleted
        entity.

            MyApp.Files.Crud.update(file, attrs, preload: [:organization])
            # {:ok, %File{organization: %Organization{}}, %File{organization: %Organization{}}}

        In `update/3`, and in `delete/2` by id, the preload runs in the
        same transaction as the write. A deleted entity is preloaded before
        it is deleted.

    Only for `create/2` and `update/3`:

      * `:changeset` - the changeset to use instead of `changeset/2` of the
        schema. A function of the schema, by name, or any function that takes
        the entity and the attrs:

            MyApp.Files.Crud.update(file, attrs, changeset: :rename_changeset)
            MyApp.Files.Crud.update(file, attrs, changeset: &MyApp.Files.File.rename_changeset/2)

        In `update/3` it gets the entity just read from the database, so
        the read, the lock and the transaction stay the same.

    ## Overrides

    Every function can be overridden. The default functions call each other
    through the CRUD module, so `get_many/2` and `count/2` use a custom `get_query/2`.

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

    @options [:repo, :schema, :query, :order_by, :filters, :nil_as_value, :lock]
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
        def get_many(params, opts \\ []), do: Durc.Ecto.get_many(@durc_config, params, opts)

        @impl Durc.Crud
        def get(params, opts \\ []), do: Durc.Ecto.get(@durc_config, params, opts)

        @impl Durc.Crud
        def count(params, opts \\ []), do: Durc.Ecto.count(@durc_config, params, opts)

        @impl Durc.Crud
        def contains(params, entity_or_id, opts \\ []) do
          Durc.Ecto.contains(@durc_config, params, entity_or_id, opts)
        end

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

        defoverridable get_query: 1,
                       get_query: 2,
                       get_many: 1,
                       get_many: 2,
                       get: 1,
                       get: 2,
                       count: 1,
                       count: 2,
                       contains: 2,
                       contains: 3,
                       create: 1,
                       create: 2,
                       update: 2,
                       update: 3,
                       delete: 1,
                       delete: 2
      end
    end

    @doc false
    def __config__(module, opts) do
      opts = Keyword.validate!(opts, @options)

      for key <- [:repo, :schema] do
        (is_atom(opts[key]) and opts[key] != nil) ||
          raise ArgumentError, "use Durc.Ecto expects the #{inspect(key)} option to be a module"
      end

      for {key, filter} <- Keyword.get(opts, :filters) || [] do
        valid_filter?(filter) ||
          raise ArgumentError,
                "use Durc.Ecto expects the filter of #{inspect(key)} to be {:search, fields}, " <>
                  "a function name or a remote function of two arguments, got: #{inspect(filter)}"
      end

      opts |> Map.new() |> Map.put(:module, module)
    end

    defp valid_filter?({:search, [_ | _] = fields}), do: Enum.all?(fields, &is_atom/1)
    defp valid_filter?(name) when is_atom(name), do: name != nil
    defp valid_filter?(fun), do: is_function(fun, 2)

    @doc """
    Default `c:Durc.Crud.get_query/2`: validates `params`, then builds the
    query with the filters, the order, the pagination and the preloads.
    """
    @spec get_query(config(), Durc.Crud.params(), Durc.Crud.opts()) ::
            Durc.Crud.result(Ecto.Query.t())
    def get_query(config, params, opts \\ []) do
      {params, any} = pop_any(params)
      nil_as_value = Enum.reject(Map.get(config, :nil_as_value) || [], &(to_string(&1) in any))
      filters = Map.get(config, :filters) || []

      with {:ok, validated} <- validated(config, params) do
        validated = to_map(validated)

        query =
          config.schema
          |> filter(Map.drop(validated, Keyword.keys(filters)), nil_as_value: nil_as_value)
          |> custom_filters(config, filters, validated)
          |> order_by(^(Map.get(validated, :order_by) || order(config)))
          |> paginate(validated)
          |> preload(^Keyword.get(opts, :preload, []))

        {:ok, query}
      end
    end

    @doc """
    Default `c:Durc.Crud.get_many/2`: runs the query of `get_query/2`.
    """
    @spec get_many(config(), Durc.Crud.params(), Durc.Crud.opts()) :: Durc.Crud.result([struct()])
    def get_many(config, params, opts \\ []) do
      with {:ok, query} <- config.module.get_query(params, opts) do
        {:ok, config.repo.all(query)}
      end
    end

    @doc """
    Default `c:Durc.Crud.get/2`: the one entity of `get_many/2`.

    Returns `{:error, :not_found}` for no entity and
    `{:error, :too_many_results}` for more than one.
    """
    @spec get(config(), Durc.Crud.params(), Durc.Crud.opts()) :: Durc.Crud.result(struct())
    def get(config, params, opts \\ []) do
      case config.module.get_many(params, opts) do
        {:ok, [entity]} -> {:ok, entity}
        {:ok, []} -> {:error, :not_found}
        {:ok, [_ | _]} -> {:error, :too_many_results}
        {:error, reason} -> {:error, reason}
      end
    end

    @doc """
    Default `c:Durc.Crud.count/2`: counts the rows of the query of
    `get_query/2`, without its order, pagination and preloads.

    `opts` are passed to `get_query/2`.
    """
    @spec count(config(), Durc.Crud.params(), Durc.Crud.opts()) ::
            Durc.Crud.result(non_neg_integer())
    def count(config, params, opts \\ []) do
      with {:ok, query} <- config.module.get_query(params, opts) do
        query =
          Enum.reduce([:order_by, :limit, :offset, :preload], query, &exclude(&2, &1))

        {:ok, config.repo.aggregate(query, :count)}
      end
    end

    @doc """
    Default `c:Durc.Crud.contains/3`: asks the database whether the query
    of `get_query/2`, without its order, pagination and preloads, selects
    the entity.

    Given an entity, only its primary key is used: the row is read again.
    """
    @spec contains(config(), Durc.Crud.params(), struct() | Durc.Crud.id(), Durc.Crud.opts()) ::
            Durc.Crud.result(boolean())
    def contains(config, params, entity_or_id, opts \\ []) do
      with {:ok, query} <- config.module.get_query(params, opts) do
        case primary_key_filter(config, entity_or_id) do
          nil ->
            {:ok, false}

          key ->
            query =
              Enum.reduce([:order_by, :limit, :offset, :preload], query, &exclude(&2, &1))

            {:ok, config.repo.exists?(where(query, ^key))}
        end
      end
    end

    @doc """
    Default `c:Durc.Crud.create/2`: inserts the changeset of the schema.

    A changeset, or an entity, is inserted as it is.
    """
    @spec create(config(), Durc.Crud.attrs() | Ecto.Changeset.t() | struct(), Durc.Crud.opts()) ::
            Durc.Crud.result(struct())
    def create(config, attrs, opts \\ [])

    def create(config, %Ecto.Changeset{} = changeset, opts), do: insert(config, changeset, opts)

    def create(%{schema: schema} = config, %{__struct__: schema} = entity, opts),
      do: insert(config, entity, opts)

    def create(config, attrs, opts),
      do:
        config.schema
        |> struct()
        |> changeset(config, attrs, opts)
        |> then(&insert(config, &1, opts))

    defp insert(config, changeset_or_entity, opts) do
      case config.repo.insert(changeset_or_entity) do
        {:ok, entity} -> {:ok, load(entity, config, opts)}
        {:error, changeset} -> {:error, changeset}
      end
    end

    @doc """
    Default `c:Durc.Crud.update/3`: updates the entity with the changeset
    of the schema and returns `{:ok, new, old}`.

    The entity is always read again (by the id, or by the primary key of
    the given entity) and updated in one transaction, with the row locked.

    A changeset is written as it is: nothing is read, and `old` is its data.
    """
    @spec update(
            config(),
            struct() | Durc.Crud.id(),
            Durc.Crud.attrs() | Ecto.Changeset.t(),
            Durc.Crud.opts()
          ) :: {:ok, struct(), struct()} | {:error, any()}
    def update(config, entity_or_id, attrs, opts \\ [])

    def update(config, _entity_or_id, %Ecto.Changeset{data: old} = changeset, opts) do
      with {:ok, new} <- config.repo.update(changeset) do
        {:ok, load(new, config, opts), load(old, config, opts)}
      end
    end

    # The given entity can be stale: only its primary key is used.
    def update(%{schema: schema} = config, %{__struct__: schema} = entity, attrs, opts) do
      update(config, {:primary_key, Map.take(entity, primary_key(config))}, attrs, opts)
    end

    def update(config, id, attrs, opts) do
      transaction(config, fn ->
        with {:ok, old} <- fetch(config, id),
             {:ok, new} <- old |> changeset(config, attrs, opts) |> config.repo.update() do
          {:ok, load(new, config, opts), load(old, config, opts)}
        end
      end)
    end

    @doc """
    Default `c:Durc.Crud.delete/2`: deletes the entity.

    An id is read and deleted in one transaction, with the row locked. An
    entity, or a changeset of it, is deleted without reading it.
    """
    @spec delete(config(), struct() | Ecto.Changeset.t() | Durc.Crud.id(), Durc.Crud.opts()) ::
            Durc.Crud.result(struct())
    def delete(config, entity_or_id, opts \\ [])

    def delete(config, %Ecto.Changeset{data: entity} = changeset, opts),
      do: config.repo.delete(%{changeset | data: load(entity, config, opts)})

    def delete(%{schema: schema} = config, %{__struct__: schema} = entity, opts) do
      entity |> load(config, opts) |> config.repo.delete()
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
    keys are ignored. A value `:any` is not a filter.

        Durc.Ecto.filter(MyApp.Files.File, %{organization_id: "o1", parent_id: nil, limit: 10})
        # from f in MyApp.Files.File, where: f.organization_id == ^"o1"

    ## Options

      * `:nil_as_value` - a list of fields. A field of the list that is
        missing or `nil` in `filters` adds an `IS NULL` filter:

        Durc.Ecto.filter(MyApp.Files.File, %{organization_id: "o1"}, nil_as_value: [:parent_id])
        # from f in MyApp.Files.File,
        #   where: f.organization_id == ^"o1", where: is_nil(f.parent_id)
    """
    @spec filter(Ecto.Queryable.t(), map(), keyword()) :: Ecto.Query.t()
    def filter(queryable, filters, opts \\ []) when is_map(filters) do
      filters = filters |> to_map() |> Map.drop(@reserved)

      query =
        Enum.reduce(filters, Ecto.Queryable.to_query(queryable), fn
          {_field, nil}, query -> query
          {_field, :any}, query -> query
          {field, value}, query -> where(query, [e], field(e, ^field) == ^value)
        end)

      for field <- Keyword.get(opts, :nil_as_value, []),
          Map.get(filters, field) == nil,
          reduce: query do
        query -> where(query, [e], is_nil(field(e, ^field)))
      end
    end

    @doc """
    Adds a case-insensitive search: the rows where one of the `fields`
    contains `text`.

    `%` and `_` in `text` are searched as they are. An empty `fields` list
    is not allowed.

        Durc.Ecto.search(MyApp.Files.File, [:name, :description], "report")
        # from f in MyApp.Files.File,
        #   where: f.name ILIKE '%report%' or f.description ILIKE '%report%'

    ## Options

      * `:ilike` - uses `ILIKE` when `true`, `LIKE` when `false`.
        Defaults to `true`.
    """
    @spec search(Ecto.Queryable.t(), [atom(), ...], String.t(), keyword()) :: Ecto.Query.t()
    def search(queryable, [first | rest], text, opts \\ []) when is_binary(text) do
      pattern = "%" <> String.replace(text, ~r/[%_!]/, "!\\0") <> "%"
      ilike? = Keyword.get(opts, :ilike, true)

      condition =
        Enum.reduce(rest, contains_text(first, pattern, ilike?), fn field, condition ->
          dynamic([e], ^condition or ^contains_text(field, pattern, ilike?))
        end)

      where(Ecto.Queryable.to_query(queryable), ^condition)
    end

    # "!" is the escape character: unlike a backslash, it is written the
    # same way in a string of every database.
    defp contains_text(field, pattern, true),
      do: dynamic([e], fragment("? ILIKE ? ESCAPE '!'", field(e, ^field), ^pattern))

    defp contains_text(field, pattern, false),
      do: dynamic([e], fragment("? LIKE ? ESCAPE '!'", field(e, ^field), ^pattern))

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

    # A struct of the query module is already validated.
    defp validated(%{query: query}, %{__struct__: query} = params) when query != nil,
      do: {:ok, params}

    defp validated(config, params), do: validate(config, params)

    defp validate(%{query: query}, params) when query != nil, do: query.validate(params)

    # No query module: the fields of the schema are the filters, with the
    # params of the :filters option.
    defp validate(%{schema: schema} = config, params) do
      fields = schema.__schema__(:fields) -- schema.__schema__(:embeds)

      filter_types =
        Map.new(Map.get(config, :filters) || [], fn
          {key, {:search, _fields}} -> {key, :string}
          {key, _filter} -> {key, :any}
        end)

      types =
        fields
        |> Map.new(&{&1, schema.__schema__(:type, &1)})
        |> Map.merge(filter_types)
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

    # Applies the filters of the :filters option to the params that are set.
    defp custom_filters(query, config, filters, validated) do
      Enum.reduce(filters, query, fn {key, filter}, query ->
        case Map.get(validated, key) do
          nil -> query
          value -> custom_filter(query, config, filter, value)
        end
      end)
    end

    defp custom_filter(query, config, {:search, fields}, value),
      do: search(query, fields, to_string(value), ilike: ilike?(config))

    defp custom_filter(query, config, name, value) when is_atom(name),
      do: apply(config.module, name, [query, value])

    defp custom_filter(query, _config, fun, value), do: fun.(query, value)

    defp ilike?(config), do: config.repo.__adapter__() == Ecto.Adapters.Postgres

    # The primary key of an entity or of an id, as the filters of a
    # `where`. `nil` when it is not known.
    defp primary_key_filter(%{schema: schema} = config, %{__struct__: schema} = entity) do
      key = entity |> Map.take(primary_key(config)) |> Map.to_list()
      if Enum.any?(key, fn {_field, value} -> value == nil end), do: nil, else: key
    end

    defp primary_key_filter(_config, nil), do: nil

    defp primary_key_filter(config, id) do
      case primary_key(config) do
        [field] ->
          [{field, id}]

        fields ->
          raise ArgumentError,
                "#{inspect(config.schema)} has the primary key #{inspect(fields)}: " <>
                  "contains/3 needs the entity, not an id"
      end
    end

    # Runs `fun` in a transaction and returns its result. An error result
    # rolls the transaction back.
    #
    # Inside a transaction of the caller, `fun` just runs in it: a nested
    # rollback would mark the whole transaction of the caller as failed,
    # and what to do with an error is up to the caller.
    defp transaction(config, fun) do
      if config.repo.in_transaction?() do
        fun.()
      else
        fn ->
          case fun.() do
            {:error, reason} -> config.repo.rollback(reason)
            result -> result
          end
        end
        |> config.repo.transaction()
        |> case do
          {:ok, result} -> result
          {:error, reason} -> {:error, reason}
        end
      end
    end

    # Preloads the associations of the :preload option.
    defp load(entity, config, opts) do
      case Keyword.get(opts, :preload, []) do
        [] -> entity
        preloads -> config.repo.preload(entity, preloads)
      end
    end

    # The changeset of the :changeset option, or changeset/2 of the schema.
    defp changeset(entity, config, attrs, opts) do
      case Keyword.get(opts, :changeset, :changeset) do
        fun when is_function(fun, 2) -> fun.(entity, attrs)
        name when is_atom(name) -> apply(config.schema, name, [entity, attrs])
      end
    end

    # Reads one entity by id, or by the primary key of an entity, with the
    # row locked.
    defp fetch(_config, nil), do: {:error, :not_found}

    defp fetch(config, id) do
      queryable = if lock?(config), do: lock(config.schema, "FOR UPDATE"), else: config.schema

      entity =
        case id do
          {:primary_key, key} ->
            if Enum.any?(key, fn {_field, value} -> value == nil end) do
              nil
            else
              config.repo.get_by(queryable, Map.to_list(key))
            end

          id ->
            config.repo.get(queryable, id)
        end

      case entity do
        nil -> {:error, :not_found}
        entity -> {:ok, entity}
      end
    end

    defp lock?(%{lock: lock}) when is_boolean(lock), do: lock
    defp lock?(config), do: config.repo.__adapter__() in @lock_adapters

    defp order(%{order_by: order_by}) when order_by != nil, do: order_by
    defp order(config), do: Enum.map(primary_key(config), &{:asc, &1})

    defp primary_key(config), do: config.schema.__schema__(:primary_key)

    # Removes the params with the value `:any`: they are not filters and
    # must not be validated. Returns the names of the removed params.
    # A struct stays a struct: its `:any` values become `nil`.
    defp pop_any(params) when is_map(params) do
      case for({key, :any} <- to_map(params), do: key) do
        [] -> {params, []}
        any -> {drop_any(params, any), Enum.map(any, &to_string/1)}
      end
    end

    defp pop_any(params), do: {params, []}

    defp drop_any(%_{} = struct, any), do: struct(struct, Map.new(any, &{&1, nil}))
    defp drop_any(map, any), do: Map.drop(map, any)

    defp to_map(%_{} = struct), do: Map.from_struct(struct)
    defp to_map(map), do: map
  end
end
