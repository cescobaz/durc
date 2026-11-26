defmodule Durc.EventsTest do
  use ExUnit.Case, async: false

  alias Durc.Test.{CustomFiles, File, FileEvents, Files, Org, Repo, SilentFileEvents}
  alias Durc.Test.{TreeFileEvents, TreeFiles}

  setup do
    Repo.delete_all(File)
    Repo.delete_all(Org)
    org = Repo.insert!(%Org{name: "one"})
    {:ok, a} = Files.create(%{name: "a", org_id: org.id})
    {:ok, b} = Files.create(%{name: "b", org_id: org.id, parent_id: a.id})
    %{org: org, a: a, b: b}
  end

  test "implements both behaviours" do
    behaviours = Enum.flat_map(FileEvents.__info__(:attributes), &List.wrap(elem(&1, 1)))
    assert Durc.Crud in behaviours
    assert Durc.Events in behaviours
  end

  test "the CRUD module sends no event", %{a: a} do
    assert {:ok, _} = CustomFiles.create(%{name: "d"})
    assert {:ok, _, _} = CustomFiles.update(a, %{name: "x"})
    assert {:ok, _} = CustomFiles.delete(a)
    refute_received {:event, _, _, _, _, _}
  end

  test "the reads call the CRUD module", %{org: org, a: a, b: b} do
    params = %{org_id: org.id}

    assert FileEvents.get(params) == CustomFiles.get(params)
    assert {:ok, [^b, ^a]} = FileEvents.get(params)
    assert {:ok, 2} = FileEvents.count(params)
    assert {:ok, %Ecto.Query{}} = FileEvents.get_query(params)
    assert FileEvents.get_query_spec() == CustomFiles.get_query_spec()
    assert {:error, %Ecto.Changeset{}} = FileEvents.get(%{})
    refute_received {:event, _, _, _, _, _}
  end

  test "create/2 sends the new entity" do
    assert {:ok, d} = FileEvents.create(%{name: "d"})
    assert_received {:event, FileEvents, :create, nil, ^d, []}
  end

  test "update/3 sends the entity before and after", %{a: a} do
    assert {:ok, x, ^a} = FileEvents.update(a, %{name: "x"})
    assert_received {:event, FileEvents, :update, ^a, ^x, []}

    assert {:ok, y, ^x} = FileEvents.update(a.id, %{name: "y"})
    assert_received {:event, FileEvents, :update, ^x, ^y, []}
  end

  test "delete/2 sends the entity before", %{a: a, b: b} do
    # CustomFiles has a soft delete
    assert {:ok, deleted} = FileEvents.delete(a.id)
    assert_received {:event, FileEvents, :delete, ^deleted, nil, []}

    assert {:ok, deleted} = FileEvents.delete(b)
    assert_received {:event, FileEvents, :delete, ^deleted, nil, []}
  end

  test "the options of the operation are passed to the CRUD and to the handler", %{a: a} do
    assert {:ok, d} = FileEvents.create(%{name: "d"}, actor: 1)
    assert_received {:event, _, :create, _, _, [actor: 1]}

    assert {:ok, _, _} = FileEvents.update(d.id, %{name: "e"}, actor: 2)
    assert_received {:event, _, :update, _, _, [actor: 2]}

    assert {:ok, _} = FileEvents.delete(a, actor: 3)
    assert_received {:event, _, :delete, _, _, [actor: 3]}
  end

  test "nothing is sent on error", %{a: a} do
    assert {:error, %Ecto.Changeset{}} = FileEvents.create(%{})
    assert {:error, %Ecto.Changeset{}} = FileEvents.update(a, %{name: nil})
    assert {:error, :not_found} = FileEvents.update(-1, %{name: "x"})
    assert {:error, :not_found} = FileEvents.delete(-1)
    refute_received {:event, _, _, _, _, _}
  end

  test "topic/1 and topics/1 use the name and the topic keys", %{org: org, a: a} do
    assert FileEvents.topic(%{org_id: org.id}) == "File/org_id:#{org.id}"
    assert FileEvents.topic(%{org_id: org.id}) in FileEvents.topics(a)

    assert TreeFileEvents.topic(%{org_id: org.id}) == "File/id:*/org_id:#{org.id}/parent_id:nil"
  end

  test "a topic key takes its option from the query spec", %{a: a, b: b} do
    # parent_id is :nil_as_nil in TreeFiles
    assert TreeFileEvents.topic(%{}) == "File/id:*/org_id:*/parent_id:nil"
    assert length(TreeFileEvents.topics(a)) == 4
    assert Enum.all?(TreeFileEvents.topics(b), &String.ends_with?(&1, "parent_id:#{a.id}"))
  end

  test "a topic key that is not a field of the query is a compile error" do
    assert_raise ArgumentError,
                 ~r/\[:nope\] are not fields of the query of Durc.Test.Files/,
                 fn ->
                   defmodule BadKey do
                     use Durc.Events, crud: Durc.Test.Files, topic_keys: [:id, :nope]
                   end
                 end

    # the query module of CustomFiles has no id field, and [:id] is the default
    assert CustomFiles.get_query_spec() == [:org_id]

    assert_raise ArgumentError, ~r/\[:id\] are not fields/, fn ->
      defmodule DefaultKey do
        use Durc.Events, crud: Durc.Test.CustomFiles
      end
    end

    assert_raise ArgumentError, ~r/list of atoms/, fn ->
      defmodule OldKey do
        use Durc.Events, crud: Durc.Test.Files, topic_keys: [{:parent_id, :nil_as_nil}]
      end
    end

    assert_raise ArgumentError, fn ->
      defmodule NoCrud do
        use Durc.Events, crud: Durc.Test.Nope
      end
    end
  end

  # the entities of get(params) are the entities with topic(params) in their topics
  test "the query and the topic of the same params select the same entities",
       %{org: org, a: a, b: b} do
    {:ok, c} = Files.create(%{name: "c", org_id: org.id, parent_id: a.id})
    {:ok, d} = Files.create(%{name: "d"})
    {:ok, e} = Files.create(%{name: "e", parent_id: b.id})
    files = [a, b, c, d, e]

    all_params =
      for id <- [nil, a.id, c.id],
          org_id <- [nil, org.id],
          parent_id <- [nil, a.id, b.id],
          name <- [nil, "c"] do
        %{id: id, org_id: org_id, parent_id: parent_id, name: name}
      end

    for params <- all_params do
      {:ok, by_query} = TreeFiles.get(params)
      topic = TreeFileEvents.topic(params)

      # name is a filter but not a topic key: the topic is wider than the query
      by_topic =
        Enum.filter(files, fn file ->
          topic in TreeFileEvents.topics(file) and
            (params.name == nil or file.name == params.name)
        end)

      assert by_query == by_topic, "params: #{inspect(params)}"
    end
  end

  test "without options: the module is the name, :id the key, events are ignored", %{a: a} do
    assert SilentFileEvents.topic(%{}) == "Durc.Test.SilentFileEvents/id:*"
    assert length(SilentFileEvents.topics(a)) == 2

    assert :ok = SilentFileEvents.handle_event(:update, a, a, [])
    assert {:ok, _, ^a} = SilentFileEvents.update(a, %{name: "x"})
    refute_received {:event, _, _, _, _, _}
  end

  test "notify/4 sends the events after a transaction", %{a: a} do
    assert {:ok, result} =
             Repo.transaction(fn ->
               with {:error, reason} <- CustomFiles.update(a.id, %{name: "x"}) do
                 Repo.rollback(reason)
               end
             end)

    refute_received {:event, _, _, _, _, _}

    assert {:ok, x, ^a} = Durc.Events.notify(result, FileEvents, :update, actor: 1)
    assert_received {:event, FileEvents, :update, ^a, ^x, [actor: 1]}
  end

  test "notify/4 returns the errors untouched" do
    for action <- [:create, :update, :delete] do
      assert {:error, :nope} = Durc.Events.notify({:error, :nope}, FileEvents, action)
    end

    refute_received {:event, _, _, _, _, _}
  end

  test "unknown or missing options raise" do
    assert_raise ArgumentError, fn -> Durc.Events.__config__(M, crud: Files, x: 1) end
    assert_raise ArgumentError, fn -> Durc.Events.__config__(M, name: "File") end
  end
end
