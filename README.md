# Durc

CRUD behaviours and default implementations for Elixir.

One CRUD module per resource, all with the same API:

- every function returns `{:ok, value}` or `{:error, reason}`
- `get_many/2` takes params and returns a list, `get/2` takes the same params
  and returns the one entity that matches
- `update/3` and `delete/2` work on one entity, given the entity or its id
- `contains/3` tells whether one entity is among the ones that match the params
- `update/3` returns the entity after and before: `{:ok, new, old}`
- `get_query/2` turns params into the query of the storage
- no side effects: the events live on top, in `Durc.Events`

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

With Ecto, `use Durc.Ecto` gives the default implementation:

```elixir
defmodule MyApp.Files.Crud do
  use Durc.Ecto,
    repo: MyApp.Repo,
    schema: MyApp.Files.File
end

{:ok, file} = MyApp.Files.Crud.create(%{name: "a.txt", organization_id: "o1"})
{:ok, [file]} = MyApp.Files.Crud.get_many(%{"organization_id" => "o1", "limit" => 10})
{:ok, file} = MyApp.Files.Crud.get(%{id: file.id})
{:ok, 1} = MyApp.Files.Crud.count(%{organization_id: "o1"})
{:ok, true} = MyApp.Files.Crud.contains(%{organization_id: "o1"}, file)
{:ok, file, old} = MyApp.Files.Crud.update(file.id, %{name: "b.txt"})
{:ok, file} = MyApp.Files.Crud.delete(file)
```

The params are equality filters. A search, or any other filter, is one option:

```elixir
use Durc.Ecto,
  repo: MyApp.Repo,
  schema: MyApp.Files.File,
  filters: [search: {:search, [:name]}, before: :before]

def before(query, id), do: where(query, [f], f.id < ^id)

{:ok, files} = MyApp.Files.Crud.get_many(%{search: "report", before: 100})
```

Every function can be overridden. See `Durc.Ecto`.

Ecto is an optional dependency, add it to your deps:

```elixir
{:ecto_sql, "~> 3.10"}
```

Without Ecto, implement the `Durc.Crud` behaviour by hand.

## Events

`use Durc.Events` wraps a CRUD module: same API, plus an event after every
create, update and delete.

```elixir
defmodule MyApp.Files do
  use Durc.Events,
    crud: MyApp.Files.Crud,
    name: "File",
    topic_keys: [:id, :organization_id],
    adapter: MyApp.EventsAdapter
end

defmodule MyApp.EventsAdapter do
  use Durc.Events.Adapter

  @impl true
  def handle_event(events, action, old, new, _opts) do
    for topic <- topics(events, [old, new]) do
      Phoenix.PubSub.broadcast(MyApp.PubSub, topic, {action, old, new})
    end
  end

  @impl true
  def subscribe(events, params, _opts) do
    Phoenix.PubSub.subscribe(MyApp.PubSub, topic(events, params))
  end
end

# a listener
MyApp.Files.subscribe(%{organization_id: "o1"})

MyApp.Files.update(file, %{name: "b.txt"})
```

## Roadmap

- [x] `Durc.Crud` behaviour
- [x] Ecto implementation
- [x] Events

## License

MIT. See [LICENSE](LICENSE).
