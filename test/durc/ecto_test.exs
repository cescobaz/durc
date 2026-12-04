defmodule Durc.EctoTest do
  use ExUnit.Case, async: false

  import Ecto.Query

  alias Durc.Test.{CustomFiles, File, FilteredFiles, Files, LockedFiles, Org, Repo, TreeFiles}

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
    test "get_many/2 filters by the fields of the schema", %{org1: org1, a: a, b: b, c: c} do
      assert {:ok, [^a, ^b, ^c]} = Files.get_many(%{})
      assert {:ok, [^a, ^b]} = Files.get_many(%{org_id: org1.id})
      assert {:ok, [^b]} = Files.get_many(%{"org_id" => to_string(org1.id), "size" => "2"})
      assert {:ok, [^a]} = Files.get_many(%{id: a.id})
      assert {:ok, []} = Files.get_many(%{id: -1})
    end

    test "get/2 returns the one entity that matches", %{org1: org1, a: a, b: b} do
      assert {:ok, ^a} = Files.get(%{id: a.id})
      assert {:ok, ^b} = Files.get(%{"org_id" => org1.id, "size" => "2"})
      assert {:ok, %File{org: ^org1}} = Files.get(%{id: a.id}, preload: [:org])

      assert {:error, :not_found} = Files.get(%{id: -1})
      assert {:error, :too_many_results} = Files.get(%{org_id: org1.id})
      assert {:error, :too_many_results} = Files.get(%{})
      assert {:error, %Ecto.Changeset{}} = Files.get(%{id: "x"})

      # same params as get_many/2: the pagination can pick one
      assert {:ok, ^b} = Files.get(%{org_id: org1.id, order_by: "-id", limit: 1})
    end

    test "get/2 uses the overridden get_query/2 and the :nil_as_value option", %{a: a, b: b} do
      assert {:ok, ^b} = CustomFiles.get(%{org_id: b.org_id, order_by: "-name", limit: 1})
      assert {:ok, _} = CustomFiles.delete(b.id)
      assert {:ok, ^a} = CustomFiles.get(%{org_id: a.org_id})

      # b is not a root file
      assert {:error, :not_found} = TreeFiles.get(%{id: b.id})
      assert {:ok, %File{}} = TreeFiles.get(%{id: b.id, parent_id: :any})
    end

    test "get_many/2 ignores nil and unknown params", %{a: a, b: b, c: c} do
      assert {:ok, [^a, ^b, ^c]} = Files.get_many(%{"parent_id" => nil, "nope" => 1})
    end

    test "get_many/2 paginates", %{b: b, c: c} do
      assert {:ok, [^b]} = Files.get_many(%{offset: 1, limit: 1})
      assert {:ok, [^b, ^c]} = Files.get_many(%{"offset" => "1", "limit" => "5"})
    end

    test "get_many/2 returns an error on invalid params" do
      assert {:error, %Ecto.Changeset{} = changeset} = Files.get_many(%{size: "big", limit: -1})
      assert Keyword.keys(changeset.errors) |> Enum.sort() == [:limit, :size]
    end

    test "get_many/2 preloads", %{org1: org1, a: a} do
      assert {:ok, [file]} = Files.get_many(%{id: a.id}, preload: [:org])
      assert file.org == org1
    end

    test "get_many/2 orders by the order_by param", %{a: a, b: b, c: c} do
      assert {:ok, [^c, ^b, ^a]} = Files.get_many(%{order_by: [desc: :id]})
      assert {:ok, [^c, ^b, ^a]} = Files.get_many(%{"order_by" => "-id"})
      assert {:ok, [^b, ^c, ^a]} = Files.get_many(%{"order_by" => "-size,name"})
      assert {:ok, [^b, ^c, ^a]} = Files.get_many(%{"order_by" => "-size, name"})

      assert {:ok, [^c, ^b, ^a]} =
               Files.get_many(%{"order_by" => "name, -id", "limit" => 9})
               |> then(fn {:ok, l} -> {:ok, Enum.reverse(l)} end)

      assert {:ok, [^b, ^c, ^a]} = Files.get_many(%{"order_by" => ["-size", "name"]})
      assert {:ok, [^a, ^b, ^c]} = Files.get_many(%{order_by: :name})
      assert {:ok, 3} = Files.count(%{order_by: "-id"})
    end

    test "get_many/2 returns an error on an invalid order_by" do
      for order_by <- ["nope", "-size,nope", [up: :size], 1, "org"] do
        assert {:error, %Ecto.Changeset{errors: [order_by: _]}} =
                 Files.get_many(%{order_by: order_by})
      end
    end

    test "get_query/2 returns the query of get_many/2", %{org1: org1, a: a, b: b} do
      assert {:ok, %Ecto.Query{} = query} = Files.get_query(%{org_id: org1.id})
      assert Repo.all(query) == [a, b]
      assert {:error, %Ecto.Changeset{}} = Files.get_query(%{id: "x"})
    end

    test "count/2 uses the filters and ignores the pagination", %{org1: org1} do
      assert {:ok, 3} = Files.count(%{})
      assert {:ok, 3} = Files.count(%{}, preload: [:org])
      assert {:ok, 2} = Files.count(%{org_id: org1.id, limit: 1, offset: 1})
      assert {:ok, 0} = Files.count(%{id: -1})
      assert {:error, %Ecto.Changeset{}} = Files.count(%{id: "x"})
    end

    test "create/1 returns the changeset on invalid attrs" do
      assert {:ok, %File{name: "d"}} = Files.create(%{"name" => "d"})
      assert {:error, %Ecto.Changeset{errors: [name: _]}} = Files.create(%{})
    end

    test "update/2 accepts the entity or its id", %{a: a} do
      assert {:ok, %File{name: "x"} = a, _old} = Files.update(a, %{name: "x"})
      assert {:ok, %File{name: "y"}, _old} = Files.update(a.id, %{name: "y"})
      assert {:ok, [%File{name: "y"}]} = Files.get_many(%{id: a.id})
      assert {:error, %Ecto.Changeset{}} = Files.update(a.id, %{name: nil})
      assert {:error, :not_found} = Files.update(-1, %{name: "z"})
      assert {:error, :not_found} = Files.update(nil, %{name: "z"})
    end

    test "update/2 returns the entity after and before", %{a: a} do
      assert {:ok, %File{name: "x"} = x, ^a} = Files.update(a, %{name: "x"})
      assert {:ok, %File{name: "y", size: 9}, ^x} = Files.update(a.id, %{name: "y", size: 9})

      # given a stale entity, old is the row before the update
      assert {:ok, %File{name: "z", size: 9}, %File{name: "y", size: 9}} =
               Files.update(a, %{name: "z"})
    end

    test "update/2 of an entity only uses its primary key", %{a: a} do
      {:ok, _, _} = Files.update(a.id, %{size: 7})

      # the stale size and the local change of the name are ignored
      stale = %{a | name: "local", size: 1}
      assert {:ok, new, old} = Files.update(stale, %{name: "x"})
      assert %File{name: "a", size: 7} = old
      assert %File{name: "x", size: 7} = new

      # a no-op on a stale entity returns the fresh row
      assert {:ok, ^new, ^new} = Files.update(a, %{})
    end

    test "the :preload option preloads the returned entities", %{org1: org1, org2: org2, a: a} do
      opts = [preload: [:org]]

      assert {:ok, %File{org: ^org1} = d} = Files.create(%{name: "d", org_id: org1.id}, opts)
      assert {:ok, %File{org: %Ecto.Association.NotLoaded{}}} = Files.create(%{name: "e"})

      # new and old, each with its own org
      assert {:ok, %File{org: ^org2}, %File{org: ^org1}} =
               Files.update(d, %{org_id: org2.id}, opts)

      assert {:ok, %File{org: ^org2}, %File{org: ^org2}} = Files.update(d.id, %{name: "x"}, opts)
      assert {:ok, %File{org: %Ecto.Association.NotLoaded{}}, _} = Files.update(d, %{name: "y"})

      # an entity given with a stale preload gets a fresh one
      stale = %{d | org: org1}
      assert {:ok, %File{org: ^org2}, %File{org: ^org2}} = Files.update(stale, %{name: "z"}, opts)

      assert {:ok, %File{org: ^org2}} = Files.delete(d.id, opts)
      assert {:ok, %File{org: ^org1}} = Files.delete(a, opts)
      assert {:ok, []} = Files.get_many(%{id: a.id})
    end

    test "the :changeset option picks the changeset", %{a: a} do
      attrs = %{name: "x", size: 5}

      # by name, by function, with an entity and with an id
      assert {:ok, %File{name: "a", size: 5}, ^a} =
               Files.update(a, attrs, changeset: :size_changeset)

      assert {:ok, %File{name: "a", size: 5}, _} =
               Files.update(a.id, attrs, changeset: &File.size_changeset/2)

      assert {:error, %Ecto.Changeset{errors: [size: _]}} =
               Files.update(a.id, %{size: 0}, changeset: :size_changeset)

      # create: size_changeset does not need a name
      assert {:error, %Ecto.Changeset{}} = Files.create(%{size: 3})

      assert {:ok, %File{name: nil, size: 3}} =
               Files.create(%{size: 3}, changeset: :size_changeset)

      # the default
      assert {:ok, %File{name: "x", size: 5}, _} = Files.update(a, attrs)
    end

    test "update/2 of an entity that is gone or not saved is not found", %{a: a} do
      assert {:ok, _} = Files.delete(a.id)
      assert {:error, :not_found} = Files.update(a, %{name: "x"})
      assert {:error, :not_found} = Files.update(%File{}, %{name: "x"})
    end

    test "update/2 and delete/1 by id roll back on error", %{a: a} do
      assert {:error, %Ecto.Changeset{}} = Files.update(a.id, %{name: nil})
      refute Repo.in_transaction?()
      assert {:ok, [^a]} = Files.get_many(%{id: a.id})
    end

    test "update/2 and delete/1 by id work inside a transaction", %{a: a} do
      assert {:ok, {:ok, %File{name: "x"}, ^a}} =
               Repo.transaction(fn -> Files.update(a.id, %{name: "x"}) end)

      assert {:error, :oops} =
               Repo.transaction(fn ->
                 {:ok, _} = Files.delete(a.id)
                 Repo.rollback(:oops)
               end)

      assert {:ok, [%File{name: "x"}]} = Files.get_many(%{id: a.id})
    end

    test "an error inside a transaction of the caller does not roll it back", %{a: a} do
      assert {:ok, {:ok, %File{name: "x"}, _}} =
               Repo.transaction(fn ->
                 assert {:error, :not_found} = Files.update(-1, %{name: "z"})
                 assert {:error, %Ecto.Changeset{}} = Files.update(a.id, %{name: nil})
                 assert {:error, :not_found} = Files.delete(-1)
                 Files.update(a.id, %{name: "x"})
               end)

      assert {:ok, [%File{name: "x"}]} = Files.get_many(%{id: a.id})
    end

    # SQLite has no row lock: the error proves the lock is in the query
    test "the :lock option locks the row read by id", %{a: a} do
      assert_raise ArgumentError, ~r/lock/i, fn -> LockedFiles.update(a.id, %{name: "x"}) end
      assert_raise ArgumentError, ~r/lock/i, fn -> LockedFiles.delete(a.id) end
      assert_raise ArgumentError, ~r/lock/i, fn -> LockedFiles.update(a, %{name: "x"}) end
      assert {:ok, %File{}} = LockedFiles.delete(a)
    end

    test "delete/1 accepts the entity or its id", %{a: a, b: b, c: c} do
      assert {:ok, %File{}} = Files.delete(a)
      assert {:ok, %File{}} = Files.delete(b.id)
      assert {:ok, [^c]} = Files.get_many(%{})
      assert {:error, :not_found} = Files.delete(b.id)
    end
  end

  describe "validated values" do
    alias Durc.Test.FileQuery

    test "the reads take a struct of the query module", %{org1: org1, a: a, b: b} do
      assert {:ok, %FileQuery{} = query} = FileQuery.validate(%{"org_id" => to_string(org1.id)})

      assert {:ok, [^b, ^a]} = CustomFiles.get_many(query)
      assert {:ok, 2} = CustomFiles.count(query)
      assert {:ok, true} = CustomFiles.contains(query, a)
      assert {:ok, ^a} = CustomFiles.get(%{query | search: "a"})

      # it is not validated again: org_id is required by validate/1
      assert {:ok, [_c, ^b]} = CustomFiles.get_many(%FileQuery{})
      assert {:ok, [_c, ^b]} = CustomFiles.get_many(%FileQuery{org_id: :any})
    end

    test "create/2 takes a changeset or an entity", %{org1: org1} do
      changeset = File.size_changeset(%File{name: "d", org_id: org1.id}, %{size: 4})

      assert {:ok, %File{id: id, name: "d", size: 4, org: ^org1}} =
               Files.create(changeset, preload: [:org])

      assert {:ok, %File{id: ^id}} = Files.get(%{id: id})

      assert {:error, %Ecto.Changeset{errors: [size: _]}} =
               Files.create(File.size_changeset(%File{}, %{size: 0}))

      assert {:ok, %File{name: "e", size: nil}} = Files.create(%File{name: "e"})
    end

    test "update/3 writes a changeset as it is", %{a: a} do
      {:ok, _new, _old} = Files.update(a, %{name: "z"})

      # `a` is stale: it is not read again
      assert {:ok, %File{size: 9, name: "a"} = new, ^a} =
               Files.update(a, File.size_changeset(a, %{size: 9}))

      assert {:ok, %File{size: 9, name: "z"}} = Files.get(%{id: a.id})
      assert new.id == a.id

      assert {:error, %Ecto.Changeset{errors: [size: _]}} =
               Files.update(a, File.size_changeset(a, %{size: 0}))
    end

    test "delete/2 takes a changeset of the entity", %{a: a, org1: org1} do
      assert {:ok, %File{id: id, org: ^org1}} =
               Files.delete(Ecto.Changeset.change(a), preload: [:org])

      assert id == a.id
      assert {:error, :not_found} = Files.get(%{id: a.id})
    end
  end

  describe "options and overrides" do
    test "the query module validates the params", %{org1: org1, a: a, b: b} do
      assert {:error, %Ecto.Changeset{errors: [org_id: _]}} = CustomFiles.get_many(%{})
      assert {:error, %Ecto.Changeset{}} = CustomFiles.count(%{})

      # order_by: [desc: :name], default limit: 2
      assert {:ok, [^b, ^a]} = CustomFiles.get_many(%{org_id: org1.id})
      assert {:ok, [^a]} = CustomFiles.get_many(%{"org_id" => org1.id, "offset" => 1})
      assert {:ok, [^a, ^b]} = CustomFiles.get_many(%{"org_id" => org1.id, "order_by" => "name"})

      # only name is an order field of the query module
      assert {:error, %Ecto.Changeset{errors: [order_by: _]}} =
               CustomFiles.get_many(%{org_id: org1.id, order_by: "size"})

      # size is not a field of the query module
      assert {:ok, [^b, ^a]} = CustomFiles.get_many(%{org_id: org1.id, size: 1})
    end

    test "get_many/1 and count/1 use the overridden get_query/2", %{org1: org1, a: a, b: b} do
      assert {:ok, %File{deleted_at: ~U[2026-01-01 00:00:00Z]}} = CustomFiles.delete(b.id)

      assert {:ok, [^a]} = CustomFiles.get_many(%{org_id: org1.id})
      assert {:ok, 1} = CustomFiles.count(%{org_id: org1.id})

      # the options reach the overridden get_query/2, from both
      assert {:ok, [%File{deleted_at: %DateTime{}}, ^a]} =
               CustomFiles.get_many(%{org_id: org1.id}, with_deleted: true)

      assert {:ok, 2} = CustomFiles.count(%{org_id: org1.id}, with_deleted: true)
      assert {:ok, 2} = Files.count(%{org_id: org1.id})
      assert {:error, :not_found} = CustomFiles.delete(-1)
    end

    test "unknown or missing options raise" do
      assert_raise ArgumentError, fn ->
        Durc.Ecto.__config__(M, repo: Repo, schema: File, x: 1)
      end

      assert_raise ArgumentError, fn -> Durc.Ecto.__config__(M, schema: File) end
    end
  end

  describe "filters" do
    test "{:search, fields} keeps the rows where a field contains the text", %{a: a, b: b, c: c} do
      {:ok, a, _} = Files.update(a, %{name: "Report 2026", label: "x"})
      {:ok, b, _} = Files.update(b, %{name: "notes", label: "Old REPORT"})

      assert {:ok, [^a, ^b]} = FilteredFiles.get_many(%{search: "report"})
      assert {:ok, [^a, ^b]} = FilteredFiles.get_many(%{"search" => "EPOR"})
      assert {:ok, [^a]} = FilteredFiles.get_many(%{search: "2026"})
      assert {:ok, []} = FilteredFiles.get_many(%{search: "nope"})
      assert {:ok, 2} = FilteredFiles.count(%{search: "report"})

      # a missing, nil, empty or :any search is no filter
      assert {:ok, [^a, ^b, ^c]} = FilteredFiles.get_many(%{})
      assert {:ok, [^a, ^b, ^c]} = FilteredFiles.get_many(%{search: nil})
      assert {:ok, [^a, ^b, ^c]} = FilteredFiles.get_many(%{"search" => ""})
      assert {:ok, [^a, ^b, ^c]} = FilteredFiles.get_many(%{search: :any})
    end

    test "{:search, fields} searches % and _ as they are", %{a: a, b: b} do
      {:ok, a, _} = Files.update(a, %{name: "100% done"})
      {:ok, b, _} = Files.update(b, %{name: "a_b!"})

      assert {:ok, [^a]} = FilteredFiles.get_many(%{search: "0%"})
      assert {:ok, [^b]} = FilteredFiles.get_many(%{search: "_"})
      assert {:ok, [^b]} = FilteredFiles.get_many(%{search: "b!"})
      assert {:ok, []} = FilteredFiles.get_many(%{search: "%%"})
    end

    test "a function filter gets the query and the value", %{org1: org1, a: a, b: b, c: c} do
      # by name, a function of the CRUD module
      assert {:ok, [^b, ^c]} = FilteredFiles.get_many(%{min_size: 2})
      # a remote function
      assert {:ok, [^a]} = FilteredFiles.get_many(%{max_size: 1})
      # with the equality filters, the order and the pagination
      assert {:ok, [^b]} = FilteredFiles.get_many(%{org_id: org1.id, min_size: 2})
      assert {:ok, [^c]} = FilteredFiles.get_many(%{min_size: 2, order_by: "-id", limit: 1})
      assert {:ok, 2} = FilteredFiles.count(%{min_size: 2})
    end

    test "the filters work with a query module and an overridden get_query/2", %{
      org1: org1,
      a: a,
      b: b
    } do
      assert {:ok, [^a]} = CustomFiles.get_many(%{org_id: org1.id, search: "A"})
      assert {:ok, [^b, ^a]} = CustomFiles.get_many(%{org_id: org1.id})
      assert {:ok, 1} = CustomFiles.count(%{org_id: org1.id, search: "b"})
    end

    test "search/4 builds a query", %{a: a, b: b} do
      assert Repo.all(Durc.Ecto.search(File, [:name], "A", ilike: false)) == [a]

      assert Repo.all(
               File
               |> where(size: 2)
               |> Durc.Ecto.search([:name, :label], "b", ilike: false)
             ) == [b]
    end

    test "an invalid filter raises" do
      for filter <- [{:search, []}, {:search, ["name"]}, nil, "min_size", &Function.identity/1] do
        assert_raise ArgumentError, ~r/expects the filter of :search/, fn ->
          Durc.Ecto.__config__(Mod, repo: Repo, schema: File, filters: [search: filter])
        end
      end
    end
  end

  describe "contains/3" do
    test "tells whether the entity matches the params", %{org1: org1, org2: org2, a: a, c: c} do
      assert {:ok, true} = Files.contains(%{}, a)
      assert {:ok, true} = Files.contains(%{org_id: org1.id}, a)
      assert {:ok, true} = Files.contains(%{org_id: org1.id}, a.id)
      assert {:ok, false} = Files.contains(%{org_id: org2.id}, a)
      assert {:ok, false} = Files.contains(%{org_id: org1.id}, c.id)

      assert {:error, %Ecto.Changeset{}} = Files.contains(%{id: "x"}, a)
    end

    test "ignores the pagination and the order", %{org1: org1, b: b} do
      assert {:ok, [_a]} = Files.get_many(%{org_id: org1.id, limit: 1})
      assert {:ok, true} = Files.contains(%{org_id: org1.id, limit: 1, order_by: "id"}, b)
      assert {:ok, true} = Files.contains(%{org_id: org1.id, offset: 5}, b, preload: [:org])
    end

    test "reads the row again: a stale, gone or unsaved entity", %{org1: org1, a: a} do
      {:ok, _moved, _} = Files.update(a, %{size: 9})

      # the given entity still has size 1
      assert {:ok, false} = Files.contains(%{size: 1}, a)
      assert {:ok, true} = Files.contains(%{size: 9}, a)

      assert {:ok, _} = Files.delete(a)
      assert {:ok, false} = Files.contains(%{org_id: org1.id}, a)
      assert {:ok, false} = Files.contains(%{}, %File{})
      assert {:ok, false} = Files.contains(%{}, nil)
      assert {:ok, false} = Files.contains(%{}, -1)
    end

    test "uses the filters and the overridden get_query/2", %{org1: org1, a: a, b: b} do
      assert {:ok, true} = FilteredFiles.contains(%{search: "A"}, a)
      assert {:ok, false} = FilteredFiles.contains(%{search: "A"}, b)
      assert {:ok, false} = FilteredFiles.contains(%{min_size: 2}, a)

      # CustomFiles hides the deleted files
      assert {:ok, true} = CustomFiles.contains(%{org_id: org1.id}, b)
      assert {:ok, _} = CustomFiles.delete(b.id)
      assert {:ok, false} = CustomFiles.contains(%{org_id: org1.id}, b)
      assert {:ok, true} = CustomFiles.contains(%{org_id: org1.id}, b, with_deleted: true)
    end
  end

  describe "nil as value" do
    test "every field is a filter", %{a: a, b: b, c: c} do
      assert {:ok, [^c]} = TreeFiles.get_many(%{size: 2})
      assert {:ok, [^a]} = TreeFiles.get_many(%{name: "a"})
      assert {:ok, [^b]} = TreeFiles.get_many(%{name: "b", parent_id: a.id})
    end

    test "a :nil_as_value field filters nil when missing or nil", %{org1: org1, a: a, b: b, c: c} do
      assert {:ok, [^a, ^c]} = TreeFiles.get_many(%{})
      assert {:ok, [^a, ^c]} = TreeFiles.get_many(%{"parent_id" => nil})
      assert {:ok, [^a]} = TreeFiles.get_many(%{org_id: org1.id})
      assert {:ok, [^b]} = TreeFiles.get_many(%{org_id: org1.id, parent_id: a.id})
      assert {:ok, []} = TreeFiles.get_many(%{id: b.id})
      assert {:ok, 2} = TreeFiles.count(%{})
      assert {:ok, 1} = TreeFiles.count(%{parent_id: a.id})
    end

    test ":any removes the filter of a field", %{org1: org1, a: a, b: b, c: c} do
      assert {:ok, [^a, ^b, ^c]} = TreeFiles.get_many(%{parent_id: :any})
      assert {:ok, [^a, ^b, ^c]} = TreeFiles.get_many(%{"parent_id" => :any})
      assert {:ok, [^a, ^b]} = TreeFiles.get_many(%{org_id: org1.id, parent_id: :any})
      assert {:ok, [^b]} = TreeFiles.get_many(%{id: b.id, parent_id: :any})
      assert {:ok, 3} = TreeFiles.count(%{parent_id: :any})

      # also for a plain field, and without the option
      assert {:ok, [^a, ^c]} = TreeFiles.get_many(%{org_id: :any})
      assert {:ok, [^a, ^b, ^c]} = Files.get_many(%{parent_id: :any, size: :any})

      # the string of a request is not the special value
      assert {:error, %Ecto.Changeset{errors: [parent_id: _]}} =
               TreeFiles.get_many(%{"parent_id" => "any"})
    end

    test ":any does not skip a required param of the query module" do
      assert {:error, %Ecto.Changeset{errors: [org_id: _]}} =
               CustomFiles.get_many(%{org_id: :any})
    end

    test "update and delete by id are not affected", %{b: b} do
      assert {:ok, %File{name: "x"}, ^b} = TreeFiles.update(b.id, %{name: "x"})
      assert {:ok, %File{}} = TreeFiles.delete(b.id)
    end
  end

  describe "helpers" do
    test "filter/3 adds IS NULL for a :nil_as_value field", %{a: a, b: b, c: c} do
      opts = [nil_as_value: [:parent_id]]

      assert Repo.all(File |> Durc.Ecto.filter(%{}, opts) |> order_by(:id)) == [a, c]
      assert Repo.all(Durc.Ecto.filter(File, %{parent_id: a.id}, opts)) == [b]

      assert Repo.all(File |> Durc.Ecto.filter(%{parent_id: :any}, opts) |> order_by(:id)) == [
               a,
               b,
               c
             ]

      assert Repo.all(File |> Durc.Ecto.filter(%{}) |> order_by(:id)) == [a, b, c]
    end

    test "filter/2 and paginate/2 build a query", %{org1: org1, b: b} do
      params = %{org_id: org1.id, parent_id: nil, offset: 1, limit: 5}

      query = File |> Durc.Ecto.filter(params) |> order_by(:id) |> Durc.Ecto.paginate(params)

      assert Repo.all(query) == [b]
    end
  end
end
