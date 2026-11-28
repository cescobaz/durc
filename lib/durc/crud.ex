defmodule Durc.Crud do
  @moduledoc """
  The behaviour every CRUD module implements.

  One CRUD module per resource. Every module has the same API, whatever
  the storage behind it.

  ## Rules

    * Every callback returns `{:ok, value}` or `{:error, reason}`, but
      `c:contains?/3`, which returns a boolean.
    * `c:get_many/2` and `c:get/2` take the same `params`: `c:get_many/2`
      returns a list, `c:get/2` returns the one entity that matches.
    * `c:update/3` and `c:delete/2` work on one entity, given the entity
      or its id.
    * `c:contains?/3` tells whether one entity is among the entities that
      match `params`.
    * `c:update/3` returns the entity after and before: `{:ok, new, old}`.
    * `c:get_query/2` turns `params` into the query of the storage.
      The other callbacks build on it, so they always agree on the filters.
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
        def get_many(params, opts \\\\ []) do
          with {:ok, query} <- get_query(params, opts) do
            {:ok, Enum.filter(MyApp.Store.all(:users), query)}
          end
        end

        @impl true
        def get(params, opts \\\\ []) do
          case get_many(params, opts) do
            {:ok, [user]} -> {:ok, user}
            {:ok, []} -> {:error, :not_found}
            {:ok, _users} -> {:error, :too_many_results}
            {:error, reason} -> {:error, reason}
          end
        end

        # count/2, contains?/3, create/2, update/3, delete/2 ...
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

  @typedoc """
  Options of the operation, e.g. `[preload: [:user]]`.

  They are for the CRUD module. The options of an event are apart, under
  the `:event` key of `Durc.Events`.
  """
  @type opts :: keyword()

  @typedoc "The query of the storage, e.g. an `Ecto.Query`."
  @type query :: term()

  @type result(value) :: {:ok, value} | {:error, any()}

  @doc """
  Builds the query that selects the entities matching `params`.

  Invalid params return an error.
  """
  @callback get_query(params(), opts()) :: result(query())

  @doc """
  Gets the entities that match `params`.

  Always returns a list, also for zero or one entity.
  """
  @callback get_many(params(), opts()) :: result([entity()])

  @doc """
  Gets the one entity that matches `params`.

  It takes the same `params` and `opts` as `c:get_many/2`, and returns:

    * `{:ok, entity}` - exactly one entity matches;
    * `{:error, :not_found}` - no entity matches;
    * `{:error, :too_many_results}` - more than one entity matches;
    * any error of `c:get_many/2`.
  """
  @callback get(params(), opts()) :: result(entity())

  @doc """
  Counts the entities that match `params`.

  Uses the same filters as `c:get_many/2` and ignores the pagination.
  It takes the same `opts` as `c:get_many/2`; the ones that only shape the
  list, like a preload, do not change the count.
  """
  @callback count(params(), opts()) :: result(non_neg_integer())

  @doc """
  Tells whether the entity, given as the entity or its id, is among the
  entities that match `params`.

  Uses the same filters as `c:get_many/2` and ignores the pagination: it
  answers for the whole query, not for one page of it. An entity that no
  longer exists is not contained.

  A listener of the events of a query asks it after an update: is the
  entity still in my list?

  Returns a boolean. Invalid `params` raise: the listener got them from
  a list it already loaded, so they are a bug there, not an answer.
  """
  @callback contains?(params(), entity() | id(), opts()) :: boolean()

  @doc """
  Creates an entity.
  """
  @callback create(attrs(), opts()) :: result(entity())

  @doc """
  Updates one entity, given the entity or its id.

  Returns `{:ok, new, old}`: the entity after and before the update.
  Reading the entity and updating it must be one atomic step, so `old` is
  the entity the update was applied to. This holds for an entity too: it
  can be stale, so only its identity is used.
  """
  @callback update(entity() | id(), attrs(), opts()) ::
              {:ok, new :: entity(), old :: entity()} | {:error, any()}

  @doc """
  Deletes one entity, given the entity or its id.

  Returns the deleted entity.
  """
  @callback delete(entity() | id(), opts()) :: result(entity())
end
