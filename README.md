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

With Ecto, `use Durc.Ecto` gives the default implementation:

```elixir
defmodule MyApp.Files.Crud do
  use Durc.Ecto,
    repo: MyApp.Repo,
    schema: MyApp.Files.File,
    topic_keys: [:id, :organization_id]
end

{:ok, file} = MyApp.Files.Crud.create(%{name: "a.txt", organization_id: "o1"})
{:ok, [file]} = MyApp.Files.Crud.get(%{"organization_id" => "o1", "limit" => 10})
{:ok, 1} = MyApp.Files.Crud.count(%{organization_id: "o1"})
{:ok, file} = MyApp.Files.Crud.update(file.id, %{name: "b.txt"})
{:ok, file} = MyApp.Files.Crud.delete(file)
```

Every function can be overridden. See `Durc.Ecto`.

Ecto is an optional dependency, add it to your deps:

```elixir
{:ecto_sql, "~> 3.10"}
```

Without Ecto, implement the `Durc.Crud` behaviour by hand.

## Roadmap

- [x] `Durc.Crud` behaviour
- [x] Ecto implementation
- [ ] Events

## License

MIT. See [LICENSE](LICENSE).
