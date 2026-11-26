defmodule Durc.Crud do
  @moduledoc """
  The behaviour every CRUD module implements.

  One CRUD module per resource. Every module has the same API, whatever
  the storage behind it.

  ## Rules

    * Every callback returns `{:ok, value}` or `{:error, reason}`.
    * `c:get/2` takes `params` and always returns a list.
    * `c:update/3` and `c:delete/2` work on one entity, given the entity
      or its id.
    * `c:update/3` returns the entity after and before: `{:ok, new, old}`.
    * `c:get_query/2` turns `params` into the query of the storage.
      The other callbacks build on it, so they always agree on the filters.
    * `c:get_query_spec/0` describes the fields of the query: which params
      are filters and how a `nil` is read.
    * No side effects: a CRUD module changes the data and nothing else.
      The events live on top of it, see `Durc.Events`.
    * No permission checks. The caller checks them before calling the CRUD.

  ## Example

      defmodule MyApp.Users.Crud do
        @behaviour Durc.Crud

        @impl true
        def get_query(params, _opts \\\\ []) do
          case Map.fetch(params, :org_id) do
            {:ok, org_id} -> {:ok, fn user -> user.org_id == org_id end}
            :error -> {:error, :org_id_required}
          end
        end

        @impl true
        def get(params, opts \\\\ []) do
          with {:ok, query} <- get_query(params, opts) do
            {:ok, Enum.filter(MyApp.Store.all(:users), query)}
          end
        end

        # count/1, create/2, update/3, delete/2 ...
      end
  """

  @typedoc "A resource, usually a struct."
  @type entity :: term()

  @typedoc "The identifier of an entity."
  @type id :: term()

  @typedoc "Filters and pagination, e.g. `%{\"user_id\" => \"u1\", \"limit\" => 10}`."
  @type params :: map()

  @typedoc "The data to create or update an entity."
  @type attrs :: map()

  @typedoc "Options of the operation, e.g. `[preload: [:user]]`."
  @type opts :: keyword()

  @typedoc "The query of the storage, e.g. an `Ecto.Query`."
  @type query :: term()

  @typedoc """
  A field of the query, with its option.

    * `field` - a missing or `nil` param means "any value": no filter.
    * `{field, :nil_as_nil}` - a missing or `nil` param means "the value
      is `nil`": the query selects the entities where the field is `nil`.
  """
  @type field_spec :: atom() | {atom(), :nil_as_nil}

  @type result(value) :: {:ok, value} | {:error, any()}

  @doc """
  Builds the query that selects the entities matching `params`.

  Invalid params return an error.
  """
  @callback get_query(params(), opts()) :: result(query())

  @doc """
  Returns the spec of the query: the fields `c:get_query/2` can filter on,
  each with its option. See `t:field_spec/0`.

      [:id, :name, :organization_id, {:parent_id, :nil_as_nil}]

  It describes the query, so other code can agree with it. `Durc.Events`
  reads it to build topics that select the same entities as the query.
  """
  @callback get_query_spec() :: [field_spec()]

  @doc """
  Gets the entities that match `params`.

  Always returns a list, also for zero or one entity.
  """
  @callback get(params(), opts()) :: result([entity()])

  @doc """
  Counts the entities that match `params`.

  Uses the same filters as `c:get/2` and ignores the pagination.
  """
  @callback count(params()) :: result(non_neg_integer())

  @doc """
  Creates an entity.
  """
  @callback create(attrs(), opts()) :: result(entity())

  @doc """
  Updates one entity, given the entity or its id.

  Returns `{:ok, new, old}`: the entity after and before the update.
  Given an id, reading the entity and updating it must be one atomic
  step, so `old` is the entity the update was applied to.
  """
  @callback update(entity() | id(), attrs(), opts()) ::
              {:ok, new :: entity(), old :: entity()} | {:error, any()}

  @doc """
  Deletes one entity, given the entity or its id.

  Returns the deleted entity.
  """
  @callback delete(entity() | id(), opts()) :: result(entity())
end
