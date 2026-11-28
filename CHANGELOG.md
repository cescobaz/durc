# Changelog

## Unreleased

- Add the `Durc.Crud` behaviour.
- Add `contains?/3` to `Durc.Crud`: is this entity among the ones that match the params?
- Add the `:filters` option of `Durc.Ecto`, with the `{:search, fields}` filter, and `Durc.Ecto.search/4`.
- `count/2` takes `opts`, like the other callbacks. `Durc.Ecto` passes them to `get_query/2`.
- Add `Durc.Topics`.
- Add `Durc.Ecto`, the default Ecto implementation.
- Add `Durc.Events` and `Durc.Events.Adapter`.
