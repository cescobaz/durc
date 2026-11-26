defmodule Durc.EctoTest do
  use ExUnit.Case, async: false

  import Ecto.Query

  alias Durc.Test.{CustomFiles, File, Files, Org, Repo}

  setup do
    Repo.delete_all(File)
    Repo.delete_all(Org)
    org1 = Repo.insert!(%Org{name: "one"})
    org2 = Repo.insert!(%Org{name: "two"})
    {:ok, a} = Files.create(%{name: "a", size: 1, org_id: org1.id})
    {:ok, b} = Files.create(%{name: "b", size: 2, org_id: org1.id, parent_id: a.id})
    {:ok, c} = Files.create(%{name: "c", size: 2, org_id: org2.id})
    %{org1: org1, org2: org2, a: a, b: b, c: c}
  end

  test "implements the behaviour" do
    assert Durc.Crud in Files.__info__(:attributes)[:behaviour]
  end

  describe "defaults" do
    test "get/2 filters by the fields of the schema", %{org1: org1, a: a, b: b, c: c} do
      assert {:ok, [^a, ^b, ^c]} = Files.get(%{})
      assert {:ok, [^a, ^b]} = Files.get(%{org_id: org1.id})
      assert {:ok, [^b]} = Files.get(%{"org_id" => to_string(org1.id), "size" => "2"})
      assert {:ok, [^a]} = Files.get(%{id: a.id})
      assert {:ok, []} = Files.get(%{id: -1})
    end

    test "get/2 ignores nil and unknown params", %{a: a, b: b, c: c} do
      assert {:ok, [^a, ^b, ^c]} = Files.get(%{"parent_id" => nil, "nope" => 1})
    end

    test "get/2 paginates", %{b: b, c: c} do
      assert {:ok, [^b]} = Files.get(%{offset: 1, limit: 1})
      assert {:ok, [^b, ^c]} = Files.get(%{"offset" => "1", "limit" => "5"})
    end

    test "get/2 returns an error on invalid params" do
      assert {:error, %Ecto.Changeset{} = changeset} = Files.get(%{size: "big", limit: -1})
      assert Keyword.keys(changeset.errors) |> Enum.sort() == [:limit, :size]
    end

    test "get/2 preloads", %{org1: org1, a: a} do
      assert {:ok, [file]} = Files.get(%{id: a.id}, preload: [:org])
      assert file.org == org1
    end

    test "get/2 orders by the order_by param", %{a: a, b: b, c: c} do
      assert {:ok, [^c, ^b, ^a]} = Files.get(%{order_by: [desc: :id]})
      assert {:ok, [^c, ^b, ^a]} = Files.get(%{"order_by" => "-id"})
      assert {:ok, [^b, ^c, ^a]} = Files.get(%{"order_by" => "-size,name"})
      assert {:ok, [^b, ^c, ^a]} = Files.get(%{"order_by" => "-size, name"})

      assert {:ok, [^c, ^b, ^a]} =
               Files.get(%{"order_by" => "name, -id", "limit" => 9})
               |> then(fn {:ok, l} -> {:ok, Enum.reverse(l)} end)

      assert {:ok, [^b, ^c, ^a]} = Files.get(%{"order_by" => ["-size", "name"]})
      assert {:ok, [^a, ^b, ^c]} = Files.get(%{order_by: :name})
      assert {:ok, 3} = Files.count(%{order_by: "-id"})
    end

    test "get/2 returns an error on an invalid order_by" do
      for order_by <- ["nope", "-size,nope", [up: :size], 1, "org"] do
        assert {:error, %Ecto.Changeset{errors: [order_by: _]}} = Files.get(%{order_by: order_by})
      end
    end

    test "get_query/2 returns the query of get/2", %{org1: org1, a: a, b: b} do
      assert {:ok, %Ecto.Query{} = query} = Files.get_query(%{org_id: org1.id})
      assert Repo.all(query) == [a, b]
      assert {:error, %Ecto.Changeset{}} = Files.get_query(%{id: "x"})
    end

    test "count/1 uses the filters and ignores the pagination", %{org1: org1} do
      assert {:ok, 3} = Files.count(%{})
      assert {:ok, 2} = Files.count(%{org_id: org1.id, limit: 1, offset: 1})
      assert {:ok, 0} = Files.count(%{id: -1})
      assert {:error, %Ecto.Changeset{}} = Files.count(%{id: "x"})
    end

    test "create/1 returns the changeset on invalid attrs" do
      assert {:ok, %File{name: "d"}} = Files.create(%{"name" => "d"})
      assert {:error, %Ecto.Changeset{errors: [name: _]}} = Files.create(%{})
    end

    test "update/2 accepts the entity or its id", %{a: a} do
      assert {:ok, %File{name: "x"} = a} = Files.update(a, %{name: "x"})
      assert {:ok, %File{name: "y"}} = Files.update(a.id, %{name: "y"})
      assert {:ok, [%File{name: "y"}]} = Files.get(%{id: a.id})
      assert {:error, %Ecto.Changeset{}} = Files.update(a.id, %{name: nil})
      assert {:error, :not_found} = Files.update(-1, %{name: "z"})
      assert {:error, :not_found} = Files.update(nil, %{name: "z"})
    end

    test "delete/1 accepts the entity or its id", %{a: a, b: b, c: c} do
      assert {:ok, %File{}} = Files.delete(a)
      assert {:ok, %File{}} = Files.delete(b.id)
      assert {:ok, [^c]} = Files.get(%{})
      assert {:error, :not_found} = Files.delete(b.id)
    end

    test "topic/1 and topics/1 use the schema and its primary key", %{a: a} do
      assert Files.topic(%{}) == "Durc.Test.File/id:*"
      assert Files.topic(%{"id" => a.id}) == "Durc.Test.File/id:#{a.id}"
      assert Files.topics(a) == ["Durc.Test.File/id:#{a.id}", "Durc.Test.File/id:*"]
    end
  end

  describe "options and overrides" do
    test "the query module validates the params", %{org1: org1, a: a, b: b} do
      assert {:error, %Ecto.Changeset{errors: [org_id: _]}} = CustomFiles.get(%{})
      assert {:error, %Ecto.Changeset{}} = CustomFiles.count(%{})

      # order_by: [desc: :name], default limit: 2
      assert {:ok, [^b, ^a]} = CustomFiles.get(%{org_id: org1.id})
      assert {:ok, [^a]} = CustomFiles.get(%{"org_id" => org1.id, "offset" => 1})
      assert {:ok, [^a, ^b]} = CustomFiles.get(%{"org_id" => org1.id, "order_by" => "name"})

      # only name is an order field of the query module
      assert {:error, %Ecto.Changeset{errors: [order_by: _]}} =
               CustomFiles.get(%{org_id: org1.id, order_by: "size"})

      # size is not a field of the query module
      assert {:ok, [^b, ^a]} = CustomFiles.get(%{org_id: org1.id, size: 1})
    end

    test "get/1 and count/1 use the overridden get_query/2", %{org1: org1, a: a, b: b} do
      assert {:ok, %File{deleted_at: ~U[2026-01-01 00:00:00Z]}} = CustomFiles.delete(b.id)

      assert {:ok, [^a]} = CustomFiles.get(%{org_id: org1.id})
      assert {:ok, 1} = CustomFiles.count(%{org_id: org1.id})
      assert {:ok, 2} = Files.count(%{org_id: org1.id})
      assert {:error, :not_found} = CustomFiles.delete(-1)
    end

    test "topic/1 and topics/1 use the name and the topic keys", %{org1: org1, a: a, b: b} do
      assert CustomFiles.topic(%{org_id: org1.id}) == "File/id:*/org_id:#{org1.id}/parent_id:nil"
      assert CustomFiles.topic(%{org_id: org1.id}) in CustomFiles.topics(a)
      refute CustomFiles.topic(%{org_id: org1.id}) in CustomFiles.topics(b)
      assert CustomFiles.topic(%{org_id: org1.id, parent_id: a.id}) in CustomFiles.topics(b)
    end

    test "unknown or missing options raise" do
      assert_raise ArgumentError, fn ->
        Durc.Ecto.__config__(M, repo: Repo, schema: File, x: 1)
      end

      assert_raise ArgumentError, fn -> Durc.Ecto.__config__(M, schema: File) end
    end
  end

  describe "helpers" do
    test "filter/2 and paginate/2 build a query", %{org1: org1, b: b} do
      params = %{org_id: org1.id, parent_id: nil, offset: 1, limit: 5}

      query = File |> Durc.Ecto.filter(params) |> order_by(:id) |> Durc.Ecto.paginate(params)

      assert Repo.all(query) == [b]
    end
  end
end
