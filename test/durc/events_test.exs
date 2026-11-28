defmodule Durc.EventsTest do
  use ExUnit.Case, async: false

  alias Durc.Test.{CustomFiles, File, FileEvents, Files, Org, Repo, PlainFileEvents}
  alias Durc.Test.{TreeFileEvents, TreeFiles}
  alias Durc.Test.EventsAdapter, as: Adapter
  alias Durc.Test.{PrefixAdapter, PrefixFileEvents}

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

    assert FileEvents.get_many(params) == CustomFiles.get_many(params)
    assert {:ok, [^b, ^a]} = FileEvents.get_many(params)
    assert {:ok, 2} = FileEvents.count(params)
    assert {:ok, 2} = FileEvents.count(params, preload: [:org])
    assert {:ok, true} = FileEvents.contains(params, a)
    assert {:ok, false} = FileEvents.contains(%{org_id: -1}, a.id)
    assert {:error, :too_many_results} = FileEvents.get(params)
    assert {:ok, ^a} = FileEvents.get(%{org_id: org.id, order_by: "name", limit: 1})
    assert {:ok, %Ecto.Query{}} = FileEvents.get_query(params)
    assert {:error, %Ecto.Changeset{}} = FileEvents.get_many(%{})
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

  test "the :event option is passed to the adapter", %{a: a} do
    assert {:ok, d} = FileEvents.create(%{name: "d"}, event: [actor: 1])
    assert_received {:event, _, :create, _, _, [actor: 1]}

    assert {:ok, _, _} = FileEvents.update(d.id, %{name: "e"}, event: [actor: 2])
    assert_received {:event, _, :update, _, _, [actor: 2]}

    assert {:ok, _} = FileEvents.delete(a, event: [actor: 3])
    assert_received {:event, _, :delete, _, _, [actor: 3]}

    # any term
    assert {:ok, _} = FileEvents.create(%{name: "f"}, event: %{actor: 4})
    assert_received {:event, _, :create, _, _, %{actor: 4}}
  end

  test "the other options are passed to the CRUD module only", %{org: org, a: a} do
    opts = [changeset: :size_changeset, preload: [:org], event: [actor: 1]]

    assert {:ok, %File{name: "a", size: 5, org: ^org} = new, %File{org: ^org} = old} =
             FileEvents.update(a, %{name: "x", size: 5}, opts)

    assert_received {:event, FileEvents, :update, ^old, ^new, [actor: 1]}

    # without :event, the adapter gets []
    assert {:ok, _, _} = FileEvents.update(a, %{size: 6}, changeset: :size_changeset)
    assert_received {:event, FileEvents, :update, _, _, []}
  end

  test "the :event option does not reach the CRUD module" do
    defmodule EchoCrud do
      def create(attrs, opts), do: {:ok, {attrs, opts}}
      def update(id, attrs, opts), do: {:ok, {id, attrs, opts}, :old}
      def delete(id, opts), do: {:ok, {id, opts}}
    end

    defmodule EchoEvents do
      use Durc.Events, crud: EchoCrud, adapter: Durc.Test.NoSubscribeAdapter
    end

    opts = [x: 1, event: [actor: 1]]

    assert {:ok, {%{}, [x: 1]}} = EchoEvents.create(%{}, opts)
    assert {:ok, {1, %{}, [x: 1]}, :old} = EchoEvents.update(1, %{}, opts)
    assert {:ok, {1, [x: 1]}} = EchoEvents.delete(1, opts)
  end

  test "nothing is sent on error", %{a: a} do
    assert {:error, %Ecto.Changeset{}} = FileEvents.create(%{})
    assert {:error, %Ecto.Changeset{}} = FileEvents.update(a, %{name: nil})
    assert {:error, :not_found} = FileEvents.update(-1, %{name: "x"})
    assert {:error, :not_found} = FileEvents.delete(-1)
    refute_received {:event, _, _, _, _, _}
  end

  test "topic/1 and topics/1 use the name and the topic keys", %{org: org, a: a} do
    assert Adapter.topic(FileEvents, %{org_id: org.id}) == "File/id:*/org_id:#{org.id}"
    assert Adapter.topic(FileEvents, %{org_id: org.id}) in Adapter.topics(FileEvents, a)

    assert Adapter.topic(TreeFileEvents, %{org_id: org.id}) ==
             "File/id:*/org_id:#{org.id}/parent_id:nil"
  end

  test "topics/1 takes a list of entities and returns unique topics", %{a: a} do
    {:ok, x, ^a} = Files.update(a, %{org_id: nil})

    # id: both; org_id: each its own + *
    assert Adapter.topics(FileEvents, a) == [
             "File/id:#{a.id}/org_id:#{a.org_id}",
             "File/id:#{a.id}/org_id:*",
             "File/id:*/org_id:#{a.org_id}",
             "File/id:*/org_id:*"
           ]

    topics = Adapter.topics(FileEvents, [a, x])
    assert topics == Enum.uniq(topics)

    assert Enum.sort(topics) ==
             Enum.sort(Enum.uniq(Adapter.topics(FileEvents, a) ++ Adapter.topics(FileEvents, x)))

    assert length(topics) == 4

    # nil is skipped: the old of a create, the new of a delete
    assert Adapter.topics(FileEvents, [nil, a]) == Adapter.topics(FileEvents, a)
    assert Adapter.topics(FileEvents, [a, nil]) == Adapter.topics(FileEvents, a)
    assert Adapter.topics(FileEvents, [a, a]) == Adapter.topics(FileEvents, a)
    assert Adapter.topics(FileEvents, [nil, nil]) == []
    assert Adapter.topics(FileEvents, []) == []
  end

  test "a :nil_as_value topic key reads nil as a value", %{a: a, b: b} do
    assert Adapter.topic(TreeFileEvents, %{}) == "File/id:*/org_id:*/parent_id:nil"
    # nil is a value like any other: the value and *
    assert length(Adapter.topics(TreeFileEvents, a)) == 8
    assert length(Adapter.topics(TreeFileEvents, b)) == 8
    assert "File/id:*/org_id:*/parent_id:nil" in Adapter.topics(TreeFileEvents, a)
    assert "File/id:*/org_id:*/parent_id:*" in Adapter.topics(TreeFileEvents, a)
    assert "File/id:*/org_id:*/parent_id:#{a.id}" in Adapter.topics(TreeFileEvents, b)
    assert "File/id:*/org_id:*/parent_id:*" in Adapter.topics(TreeFileEvents, b)
  end

  # TreeFiles has nil_as_value: [:parent_id] and TreeFileEvents has the
  # {:parent_id, :nil_as_value} topic key: a correct configuration.
  # The entities of get_many(params) are the entities with topic(params) in their topics
  test "the query and the topic of the same params select the same entities",
       %{org: org, a: a, b: b} do
    {:ok, c} = Files.create(%{name: "c", org_id: org.id, parent_id: a.id})
    {:ok, d} = Files.create(%{name: "d"})
    {:ok, e} = Files.create(%{name: "e", parent_id: b.id})
    files = [a, b, c, d, e]

    all_params =
      for id <- [nil, a.id, c.id],
          org_id <- [nil, org.id],
          parent_id <- [nil, :any, a.id, b.id],
          name <- [nil, "c"] do
        %{id: id, org_id: org_id, parent_id: parent_id, name: name}
      end

    for params <- all_params do
      {:ok, by_query} = TreeFiles.get_many(params)
      topic = Adapter.topic(TreeFileEvents, params)

      # name is a filter but not a topic key: the topic is wider than the query
      by_topic =
        Enum.filter(files, fn file ->
          topic in Adapter.topics(TreeFileEvents, file) and
            (params.name == nil or file.name == params.name)
        end)

      assert by_query == by_topic, "params: #{inspect(params)}"
    end
  end

  test "without the other options: the module is the name, :id the key", %{a: a} do
    assert Adapter.topic(PlainFileEvents, %{}) == "Durc.Test.PlainFileEvents/id:*"
    assert length(Adapter.topics(PlainFileEvents, a)) == 2

    refute function_exported?(PlainFileEvents, :handle_event, 4)
    assert {:ok, x, ^a} = PlainFileEvents.update(a, %{name: "x"})
    assert_received {:event, PlainFileEvents, :update, ^a, ^x, []}
  end

  test "the events module has no topic function" do
    refute function_exported?(FileEvents, :topic, 1)
    refute function_exported?(FileEvents, :topics, 1)
  end

  test "the adapter can override topic/2 and topics/2", %{a: a} do
    assert PrefixAdapter.topic(PrefixFileEvents, %{id: a.id}) == "v2:File/id:#{a.id}"
    assert PrefixAdapter.topics(PrefixFileEvents, a) == ["v2:File/id:#{a.id}", "v2:File/id:*"]

    assert {:ok, _, ^a} = PrefixFileEvents.update(a, %{name: "x"})
    assert_received {:topics, :update, ["v2:File/id:" <> _, "v2:File/id:*"]}
  end

  test "the :adapter option is required" do
    assert_raise ArgumentError, ~r/expects the :adapter option/, fn ->
      defmodule NoAdapter do
        use Durc.Events, crud: Durc.Test.Files
      end
    end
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

  test "notify/3 of the wrapper sends the event of a CRUD result", %{a: a} do
    assert {:ok, d} = CustomFiles.create(%{name: "d"}) |> FileEvents.notify(:create)
    assert_received {:event, FileEvents, :create, nil, ^d, []}

    assert {:ok, x, ^a} =
             CustomFiles.update(a, %{name: "x"}) |> FileEvents.notify(:update, actor: 1)

    assert_received {:event, FileEvents, :update, ^a, ^x, [actor: 1]}

    assert {:ok, deleted} = CustomFiles.delete(a) |> FileEvents.notify(:delete)
    assert_received {:event, FileEvents, :delete, ^deleted, nil, []}

    assert {:error, :not_found} = CustomFiles.update(-1, %{}) |> FileEvents.notify(:update)
    refute_received {:event, _, _, _, _, _}
  end

  test "notify/3 takes the result of a transaction and removes its wrapper", %{a: a} do
    assert {:ok, d} =
             Repo.transaction(fn -> CustomFiles.create(%{name: "d"}) end)
             |> FileEvents.notify(:create)

    assert_received {:event, FileEvents, :create, nil, ^d, []}

    assert {:ok, x, ^a} =
             Repo.transaction(fn -> CustomFiles.update(a.id, %{name: "x"}) end)
             |> FileEvents.notify(:update)

    assert_received {:event, FileEvents, :update, ^a, ^x, []}

    assert {:ok, deleted} =
             Repo.transaction(fn -> CustomFiles.delete(d) end) |> FileEvents.notify(:delete)

    assert_received {:event, FileEvents, :delete, ^deleted, nil, []}

    # rolled back, or an error returned by the function: no event
    rolled_back = Repo.transaction(fn -> Repo.rollback(:oops) end)
    assert {:error, :oops} = FileEvents.notify(rolled_back, :update)

    returned = Repo.transaction(fn -> CustomFiles.update(-1, %{}) end)
    assert {:error, :not_found} = FileEvents.notify(returned, :update)

    refute_received {:event, _, _, _, _, _}
  end

  test "subscribe/2 and unsubscribe/2 call the adapter with the params", %{org: org} do
    params = %{org_id: org.id}
    topic = Adapter.topic(FileEvents, params)

    assert :ok = FileEvents.subscribe(params)
    assert_received {:subscribe, FileEvents, ^params, ^topic, []}

    string_params = %{"org_id" => org.id}
    assert :ok = FileEvents.subscribe(string_params, x: 1)
    assert_received {:subscribe, FileEvents, ^string_params, ^topic, [x: 1]}

    assert :ok = FileEvents.unsubscribe(params)
    assert_received {:unsubscribe, FileEvents, ^params, ^topic, []}
  end

  test "subscribe/2 raises without a adapter that can subscribe" do
    defmodule NoSubscribe do
      use Durc.Events, crud: Durc.Test.Files, adapter: Durc.Test.NoSubscribeAdapter
    end

    assert_raise ArgumentError, ~r/needs Durc.Test.NoSubscribeAdapter.subscribe\/3/, fn ->
      NoSubscribe.subscribe(%{})
    end

    assert_raise ArgumentError, ~r/unsubscribe\/3/, fn -> NoSubscribe.unsubscribe(%{}) end
  end

  test "notify/4 returns the errors untouched" do
    for action <- [:create, :update, :delete] do
      assert {:error, :nope} = Durc.Events.notify({:error, :nope}, FileEvents, action)
    end

    refute_received {:event, _, _, _, _, _}
  end

  test "unknown or missing options raise" do
    adapter = Durc.Test.EventsAdapter

    assert %{crud: Files, adapter: ^adapter, module: M} =
             Durc.Events.__config__(M, crud: Files, adapter: adapter)

    assert_raise ArgumentError, fn ->
      Durc.Events.__config__(M, crud: Files, adapter: adapter, x: 1)
    end

    assert_raise ArgumentError, ~r/:crud/, fn ->
      Durc.Events.__config__(M, adapter: adapter)
    end

    assert_raise ArgumentError, ~r/:adapter/, fn ->
      Durc.Events.__config__(M, crud: Files)
    end
  end
end
