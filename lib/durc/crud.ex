defmodule Durc.Crud do
  @moduledoc """
  The behaviour every CRUD module implements.

  One CRUD module per resource. Every module has the same API, whatever
  the storage behind it.

  ## Rules

    * Every callback returns `{:ok, value}` or `{:error, reason}`.
    * `c:get/2` takes `params` and always returns a list.
    * `c:update/2` and `c:delete/1` work on one entity, given the entity
      or its id.
    * `c:get_query/2` turns `params` into the query of the storage.
      The other callbacks build on it, so they always agree on the filters.
    * `c:topic/1` and `c:topics/1` name the event topics: listeners
      subscribe to `topic(params)`, events of an entity go to `topics(entity)`.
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

        # count/1, create/1, update/2, delete/1 ...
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

  @typedoc "The name of an event topic, e.g. `\"File/id:*/organization_id:o1\"`."
  @type topic :: String.t()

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
  @callback get(params(), opts()) :: result([entity()])

  @doc """
  Counts the entities that match `params`.

  Uses the same filters as `c:get/2` and ignores the pagination.
  """
  @callback count(params()) :: result(non_neg_integer())

  @doc """
  Creates an entity.
  """
  @callback create(attrs()) :: result(entity())

  @doc """
  Updates one entity, given the entity or its id.

  Returns the updated entity.
  """
  @callback update(entity() | id(), attrs()) :: result(entity())

  @doc """
  Deletes one entity, given the entity or its id.

  Returns the deleted entity.
  """
  @callback delete(entity() | id()) :: result(entity())

  @doc """
  Returns the topic to subscribe to for the entities that match `params`.

  A listener of `topic(params)` receives the events of every entity
  that `c:get/2` returns for the same `params`.
  """
  @callback topic(params()) :: topic()

  @doc """
  Returns every topic an event of `entity` is published to.

  It holds `topic(params)` for every `params` that match the entity.
  """
  @callback topics(entity()) :: [topic()]
end
