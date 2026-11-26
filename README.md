# Durc

CRUD behaviours and default implementations for Elixir.

One CRUD module per resource, all with the same API:

- every function returns `{:ok, value}` or `{:error, reason}`
- `get/2` takes params and always returns a list
- `update/3` and `delete/2` work on one entity, given the entity or its id
- `update/3` returns the entity after and before: `{:ok, new, old}`
- `get_query/2` turns params into the query of the storage
- `get_query_spec/0` describes the fields of the query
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
{:ok, [file]} = MyApp.Files.Crud.get(%{"organization_id" => "o1", "limit" => 10})
{:ok, 1} = MyApp.Files.Crud.count(%{organization_id: "o1"})
{:ok, file, old} = MyApp.Files.Crud.update(file.id, %{name: "b.txt"})
{:ok, file} = MyApp.Files.Crud.delete(file)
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
    event_handler: MyApp.Crud.Events
end

defmodule MyApp.Crud.Events do
  @behaviour Durc.EventHandler

  @impl true
  def handle_event(events, action, old, new, _opts) do
    topics =
      [old, new]
      |> Enum.reject(&is_nil/1)
      |> Enum.flat_map(&events.topics/1)
      |> Enum.uniq()

    for topic <- topics do
      Phoenix.PubSub.broadcast(MyApp.PubSub, topic, {action, old, new})
    end
  end
end

# a listener
Phoenix.PubSub.subscribe(MyApp.PubSub, MyApp.Files.topic(%{organization_id: "o1"}))

MyApp.Files.update(file, %{name: "b.txt"})
```

## Roadmap

- [x] `Durc.Crud` behaviour
- [x] Ecto implementation
- [x] Events

## License

MIT. See [LICENSE](LICENSE).
