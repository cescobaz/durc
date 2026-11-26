defmodule DurcTest do
  use ExUnit.Case, async: true

  defmodule MemoryCrud do
    @behaviour Durc.Crud

    @impl true
    def get_query(params, _opts \\ [])

    def get_query(params, _opts) when is_map(params) do
      {:ok, fn item -> Enum.all?(params, fn {key, value} -> Map.get(item, key) == value end) end}
    end

    def get_query(_params, _opts), do: {:error, :invalid_params}

    @impl true
    def get(params, opts \\ []) do
      with {:ok, query} <- get_query(params, opts) do
        {:ok, Enum.filter(items(), query)}
      end
    end

    @impl true
    def count(params) do
      with {:ok, items} <- get(params), do: {:ok, length(items)}
    end

    @impl true
    def create(%{id: id} = attrs) do
      Process.put({__MODULE__, id}, attrs)
      {:ok, attrs}
    end

    def create(_attrs), do: {:error, :invalid_data}

    @impl true
    def update(%{id: id} = item, attrs) do
      item = Map.merge(item, attrs)
      Process.put({__MODULE__, id}, item)
      {:ok, item}
    end

    def update(id, attrs) do
      with {:ok, item} <- fetch(id), do: update(item, attrs)
    end

    @impl true
    def delete(%{id: id} = item) do
      Process.delete({__MODULE__, id})
      {:ok, item}
    end

    def delete(id) do
      with {:ok, item} <- fetch(id), do: delete(item)
    end

    @impl true
    def topic(params) do
      "Item/id:#{Map.get(params, :id, "*")}/org:#{Map.get(params, :org, "*")}"
    end

    @impl true
    def topics(%{id: id, org: org}) do
      for id <- [id, "*"], org <- [org, "*"], do: topic(%{id: id, org: org})
    end

    defp fetch(id) do
      case get(%{id: id}) do
        {:ok, [item]} -> {:ok, item}
        {:ok, []} -> {:error, :not_found}
      end
    end

    defp items do
      Enum.sort_by(for({{__MODULE__, _id}, item} <- Process.get(), do: item), & &1.id)
    end
  end

  test "declares the callbacks" do
    assert Enum.sort(Durc.Crud.behaviour_info(:callbacks)) ==
             [
               count: 1,
               create: 1,
               delete: 1,
               get: 2,
               get_query: 2,
               topic: 1,
               topics: 1,
               update: 2
             ]
  end

  test "topics of an entity hold the topic of every matching params" do
    item = %{id: 1, org: "x", name: "a"}
    topics = MemoryCrud.topics(item)

    assert length(topics) == 4
    assert MemoryCrud.topic(%{}) in topics
    assert MemoryCrud.topic(%{id: 1}) in topics
    assert MemoryCrud.topic(%{org: "x"}) in topics
    assert MemoryCrud.topic(%{id: 1, org: "x"}) in topics
    refute MemoryCrud.topic(%{org: "y"}) in topics
  end

  test "a module can implement it" do
    assert {:ok, a} = MemoryCrud.create(%{id: 1, org: "x", name: "a"})
    assert {:ok, b} = MemoryCrud.create(%{id: 2, org: "x", name: "b"})
    assert {:ok, c} = MemoryCrud.create(%{id: 3, org: "y", name: "c"})
    assert {:error, :invalid_data} = MemoryCrud.create(%{})

    assert {:ok, query} = MemoryCrud.get_query(%{org: "x"})
    assert is_function(query, 1)
    assert {:error, :invalid_params} = MemoryCrud.get_query(nil)

    assert {:ok, [^a]} = MemoryCrud.get(%{id: 1})
    assert {:ok, [^a, ^b]} = MemoryCrud.get(%{org: "x"})
    assert {:ok, []} = MemoryCrud.get(%{id: 9})
    assert {:error, :invalid_params} = MemoryCrud.get(nil)
    assert {:ok, 3} = MemoryCrud.count(%{})

    assert {:ok, %{id: 1, name: "z"}} = MemoryCrud.update(1, %{name: "z"})
    assert {:ok, %{id: 2, name: "y"}} = MemoryCrud.update(b, %{name: "y"})
    assert {:error, :not_found} = MemoryCrud.update(9, %{})

    assert {:ok, %{id: 1}} = MemoryCrud.delete(1)
    assert {:ok, %{id: 2}} = MemoryCrud.delete(b)
    assert {:error, :not_found} = MemoryCrud.delete(9)
    assert {:ok, [^c]} = MemoryCrud.get(%{})
  end
end
