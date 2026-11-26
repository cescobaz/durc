# Durc

CRUD behaviours and default implementations for Elixir.

One CRUD module per resource, all with the same API:

- every function returns `{:ok, value}` or `{:error, reason}`
- `get/2` takes params and always returns a list
- `update/2` and `delete/1` work on one entity, given the entity or its id
- `get_query/2` turns params into the query of the storage
- `topic/1` and `topics/1` name the event topics of params and of an entity

Based on [How I design a CRUD module in Elixir](https://notes.burelli.xyz/posts/engineering/elixir/crud/).

## Installation

```elixir
def deps do
  [
    {:durc, "~> 0.1.0"}
  ]
end
```

## Usage

```elixir
defmodule MyApp.Users.Crud do
  @behaviour Durc.Crud

  @impl true
  def get_query(params, _opts \\ []) do
    case Map.fetch(params, :org_id) do
      {:ok, org_id} -> {:ok, fn user -> user.org_id == org_id end}
      :error -> {:error, :org_id_required}
    end
  end

  @impl true
  def get(params, opts \\ []) do
    with {:ok, query} <- get_query(params, opts) do
      {:ok, Enum.filter(MyApp.Store.all(:users), query)}
    end
  end

  # count/1, create/1, update/2, delete/1 ...
end
```

## Roadmap

- [x] `Durc.Crud` behaviour
- [ ] Ecto implementation (one macro per operation)
- [ ] Events

## License

MIT. See [LICENSE](LICENSE).
