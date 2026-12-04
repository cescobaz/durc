# Changelog

## Unreleased

- Add the `Durc.Crud` behaviour.
- Add `contains/3` to `Durc.Crud`: is this entity among the ones that match the params?
- Add the `:filters` option of `Durc.Ecto`, with the `{:search, fields}` filter, and `Durc.Ecto.search/4`.
- `count/2` takes `opts`, like the other callbacks. `Durc.Ecto` passes them to `get_query/2`.
- Add `Durc.Ecto`, the default Ecto implementation.
- The reads take a struct of the `:query` module, `create/2` a changeset or an entity, `update/3` and `delete/2` a changeset: validated values, used as they are.
