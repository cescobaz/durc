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
    def get_many(params, opts \\ []) do
      with {:ok, query} <- get_query(params, opts) do
        {:ok, Enum.filter(items(), query)}
      end
    end

    @impl true
    def get(params, opts \\ []) do
      case get_many(params, opts) do
        {:ok, [item]} -> {:ok, item}
        {:ok, []} -> {:error, :not_found}
        {:ok, _items} -> {:error, :too_many_results}
        {:error, reason} -> {:error, reason}
      end
    end

    @impl true
    def count(params, opts \\ []) do
      with {:ok, items} <- get_many(params, opts), do: {:ok, length(items)}
    end

    @impl true
    def contains?(params, item_or_id, opts \\ [])

    def contains?(params, %{id: id}, opts), do: contains?(params, id, opts)

    def contains?(params, id, opts) do
      case get_many(params, opts) do
        {:ok, items} -> Enum.any?(items, &(&1.id == id))
        {:error, reason} -> raise ArgumentError, "invalid params: #{inspect(reason)}"
      end
    end

    @impl true
    def create(attrs, opts \\ [])

    def create(%{id: id} = attrs, _opts) do
      Process.put({__MODULE__, id}, attrs)
      {:ok, attrs}
    end

    def create(_attrs, _opts), do: {:error, :invalid_data}

    @impl true
    def update(item_or_id, attrs, opts \\ [])

    def update(%{id: id} = item, attrs, _opts) do
      new = Map.merge(item, attrs)
      Process.put({__MODULE__, id}, new)
      {:ok, new, item}
    end

    def update(id, attrs, opts) do
      with {:ok, item} <- get(%{id: id}), do: update(item, attrs, opts)
    end

    @impl true
    def delete(item_or_id, opts \\ [])

    def delete(%{id: id} = item, _opts) do
      Process.delete({__MODULE__, id})
      {:ok, item}
    end

    def delete(id, opts) do
      with {:ok, item} <- get(%{id: id}), do: delete(item, opts)
    end

    defp items do
      Enum.sort_by(for({{__MODULE__, _id}, item} <- Process.get(), do: item), & &1.id)
    end
  end

  test "declares the callbacks" do
    assert Enum.sort(Durc.Crud.behaviour_info(:callbacks)) ==
             [
               contains?: 3,
               count: 2,
               create: 2,
               delete: 2,
               get: 2,
               get_many: 2,
               get_query: 2,
               update: 3
             ]
  end

  test "a module can implement it" do
    assert {:ok, a} = MemoryCrud.create(%{id: 1, org: "x", name: "a"})
    assert {:ok, b} = MemoryCrud.create(%{id: 2, org: "x", name: "b"})
    assert {:ok, c} = MemoryCrud.create(%{id: 3, org: "y", name: "c"})
    assert {:error, :invalid_data} = MemoryCrud.create(%{})

    assert {:ok, query} = MemoryCrud.get_query(%{org: "x"})
    assert is_function(query, 1)
    assert {:error, :invalid_params} = MemoryCrud.get_query(nil)

    assert {:ok, [^a]} = MemoryCrud.get_many(%{id: 1})
    assert {:ok, [^a, ^b]} = MemoryCrud.get_many(%{org: "x"})
    assert {:ok, []} = MemoryCrud.get_many(%{id: 9})
    assert {:error, :invalid_params} = MemoryCrud.get_many(nil)

    assert {:ok, ^a} = MemoryCrud.get(%{id: 1})
    assert {:error, :not_found} = MemoryCrud.get(%{id: 9})
    assert {:error, :too_many_results} = MemoryCrud.get(%{org: "x"})
    assert {:error, :invalid_params} = MemoryCrud.get(nil)
    assert {:ok, 3} = MemoryCrud.count(%{})
    assert MemoryCrud.contains?(%{org: "x"}, a)
    assert MemoryCrud.contains?(%{org: "x"}, 2)
    refute MemoryCrud.contains?(%{org: "x"}, 9)
    assert_raise ArgumentError, fn -> MemoryCrud.contains?(nil, a) end

    assert {:ok, %{id: 1, name: "z"}, ^a} = MemoryCrud.update(1, %{name: "z"})
    assert {:ok, %{id: 2, name: "y"}, ^b} = MemoryCrud.update(b, %{name: "y"})
    assert {:error, :not_found} = MemoryCrud.update(9, %{})

    assert {:ok, %{id: 1}} = MemoryCrud.delete(1)
    assert {:ok, %{id: 2}} = MemoryCrud.delete(b)
    assert {:error, :not_found} = MemoryCrud.delete(9)
    assert {:ok, [^c]} = MemoryCrud.get_many(%{})
  end
end
