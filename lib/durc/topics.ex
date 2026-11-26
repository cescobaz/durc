defmodule Durc.Topics do
  @moduledoc """
  Builds the event topics of a resource: one topic per query.

  A topic is the name of the resource followed by every topic key, set
  to a value or to `*` (any value):

      File/id:*/organization_id:o1/parent_id:*

  A listener subscribes to the one topic of its query (`topic/3`).
  An event of an entity goes to every topic that matches the entity
  (`topics/3`): each combination of every key set to its value or `*`.
  So an entity with `n` keys is published to at most `2^n` topics. Keep
  the keys few.

  Only equality filters can be topic keys.

  ## Usage

  `use Durc.Events` uses it for the default `c:Durc.Events.topic/1` and
  `c:Durc.Events.topics/1`. By hand:

      defmodule MyApp.Files do
        @behaviour Durc.Events

        @topic_keys [:id, :organization_id, :parent_id]

        @impl true
        def topic(params), do: Durc.Topics.topic("File", @topic_keys, params)

        @impl true
        def topics(file), do: Durc.Topics.topics("File", @topic_keys, file)
      end
  """

  @typedoc """
  The name of the resource: a string or an atom.

  A module name loses the `Elixir.` prefix: `MyApp.File` becomes `"MyApp.File"`.
  """
  @type name :: String.t() | atom()
  @typedoc """
  A topic key.

  With a plain key, a key that is missing or `nil` in the params means
  "any value" (`*`). There is no topic for the `nil` value.

  With `{key, :nil_as_value}`, the `nil` is a value like any other: a key
  that is missing or `nil` in the params means "the value is `nil`", and
  an entity with a `nil` value has the `nil` topic.

  With both, the special value `:any` in the params means "any value"
  (`*`). It is the only way to ask for any value of a `:nil_as_value` key.

  The topic keys must match the query: a `{key, :nil_as_value}` key is
  right only when the query of the same params selects the entities where
  the key is `nil` (with `Durc.Ecto`, its `:nil_as_value` option).
  """
  @type key :: atom() | String.t() | {atom() | String.t(), :nil_as_value}

  @doc """
  Returns the topic of the entities that match `params`.

  A key that is missing or `nil` in `params` matches any value, or only
  the `nil` value for a `{key, :nil_as_value}` key. Params
  keys can be atoms or strings. The value `:any` matches any value, with
  every kind of key. Keys of `params` that are not in `keys`
  are ignored. The keys are sorted, so their order does not matter.

      iex> Durc.Topics.topic("File", [:organization_id, :id], %{organization_id: "o1"})
      "File/id:*/organization_id:o1"

      iex> Durc.Topics.topic("File", [:id, :organization_id], %{"id" => "f1", "limit" => 10})
      "File/id:f1/organization_id:*"

      iex> Durc.Topics.topic("File", [:id, {:parent_id, :nil_as_value}], %{})
      "File/id:*/parent_id:nil"

      iex> Durc.Topics.topic("File", [:id, {:parent_id, :nil_as_value}], %{parent_id: :any})
      "File/id:*/parent_id:*"

      iex> Durc.Topics.topic(:file, [:id], %{})
      "file/id:*"

      iex> Durc.Topics.topic(MyApp.File, [:id], %{})
      "MyApp.File/id:*"
  """
  @spec topic(name(), [key()], map()) :: Durc.Events.topic()
  def topic(name, keys, params)
      when (is_binary(name) or is_atom(name)) and is_list(keys) and is_map(params) do
    segments =
      for {key, nil_as} <- sort(keys) do
        case param(params, key) do
          nil -> segment(key, nil_as)
          :any -> segment(key, "*")
          value -> segment(key, value)
        end
      end

    join(name, segments)
  end

  @doc """
  Returns every topic an event of `entity` is published to.

  Every key is set to its value and to `*`, in every combination. The
  first topic is the most specific one. There are no duplicates.

  A `nil` value depends on the key:

    * a plain key has no topic for `nil`: it gives only `*`;
    * a `{key, :nil_as_value}` key treats `nil` like any other value: it
      gives `nil` and `*`.

      iex> Durc.Topics.topics("File", [:id, :organization_id], %{id: "f1", organization_id: "o1"})
      [
        "File/id:f1/organization_id:o1",
        "File/id:f1/organization_id:*",
        "File/id:*/organization_id:o1",
        "File/id:*/organization_id:*"
      ]

      iex> Durc.Topics.topics("File", [:id, :parent_id], %{id: "f1", parent_id: nil})
      ["File/id:f1/parent_id:*", "File/id:*/parent_id:*"]

      iex> Durc.Topics.topics("File", [:id, {:parent_id, :nil_as_value}], %{id: "f1", parent_id: nil})
      [
        "File/id:f1/parent_id:nil",
        "File/id:f1/parent_id:*",
        "File/id:*/parent_id:nil",
        "File/id:*/parent_id:*"
      ]

      iex> Durc.Topics.topics("File", [{:parent_id, :nil_as_value}], %{parent_id: "p1"})
      ["File/parent_id:p1", "File/parent_id:*"]
  """
  @spec topics(name(), [key()], map()) :: [Durc.Events.topic()]
  def topics(name, keys, entity)
      when (is_binary(name) or is_atom(name)) and is_list(keys) and is_map(entity) do
    keys
    |> sort()
    |> Enum.reverse()
    |> Enum.reduce([[]], fn {key, nil_as}, acc ->
      values =
        case {Map.get(entity, key), nil_as} do
          {nil, "*"} -> ["*"]
          {nil, "nil"} -> ["nil", "*"]
          {value, _nil_as} -> [value, "*"]
        end

      for value <- values, rest <- acc, do: [segment(key, value) | rest]
    end)
    |> Enum.map(&join(name, &1))
    |> Enum.uniq()
  end

  # Returns `{key, nil_as}` sorted by key, where `nil_as` is the value of
  # a key that is missing or nil in the params.
  defp sort(keys) do
    keys
    |> Enum.map(fn
      {key, :nil_as_value} -> {key, "nil"}
      key when is_atom(key) or is_binary(key) -> {key, "*"}
    end)
    |> Enum.uniq_by(fn {key, _nil_as} -> key end)
    |> Enum.sort_by(fn {key, _nil_as} -> to_string(key) end)
  end

  defp param(params, key) when is_atom(key) do
    case Map.get(params, key) do
      nil -> Map.get(params, Atom.to_string(key))
      value -> value
    end
  end

  defp param(params, key), do: Map.get(params, key)

  defp segment(key, value), do: "#{key}:#{value}"

  defp join(name, segments), do: Enum.join([name(name) | segments], "/")

  defp name(name) when is_binary(name), do: name

  defp name(name) do
    case Atom.to_string(name) do
      "Elixir." <> rest -> rest
      string -> string
    end
  end
end
