defmodule Durc.TopicsTest do
  use ExUnit.Case, async: true

  doctest Durc.Topics

  alias Durc.Topics

  @keys [:id, :organization_id, :parent_id]

  test "topic/3 treats nil like a missing key" do
    assert Topics.topic("File", @keys, %{parent_id: nil}) == Topics.topic("File", @keys, %{})
  end

  test "topic/3 maps nil to nil for a :nil_as_nil key" do
    keys = [:id, {:parent_id, :nil_as_nil}]

    assert Topics.topic("File", keys, %{parent_id: nil}) == "File/id:*/parent_id:nil"
    assert Topics.topic("File", keys, %{"id" => "f1"}) == "File/id:f1/parent_id:nil"
    assert Topics.topic("File", keys, %{parent_id: "p1"}) == "File/id:*/parent_id:p1"
  end

  test "topic/3 works with a struct" do
    assert Topics.topic("Range", [:first, :last], 1..3) == "Range/first:1/last:3"
  end

  test "topics/3 returns 2^n unique topics" do
    file = %{id: "f1", organization_id: "o1", parent_id: "p1"}
    topics = Topics.topics("File", @keys, file)

    assert length(topics) == 8
    assert topics == Enum.uniq(topics)
    assert hd(topics) == "File/id:f1/organization_id:o1/parent_id:p1"
    assert List.last(topics) == "File/id:*/organization_id:*/parent_id:*"
  end

  test "topics/3 has no nil topic for a plain key" do
    topics = Topics.topics("File", @keys, %{id: "f1", organization_id: "o1", parent_id: nil})

    assert length(topics) == 4
    assert Enum.all?(topics, &String.ends_with?(&1, "/parent_id:*"))
  end

  test "topics/3 has no * topic for a :nil_as_nil key" do
    keys = [:id, {:parent_id, :nil_as_nil}]

    assert Topics.topics("File", keys, %{id: "f1", parent_id: nil}) ==
             ["File/id:f1/parent_id:nil", "File/id:*/parent_id:nil"]

    assert Topics.topics("File", keys, %{id: "f1", parent_id: "p1"}) ==
             ["File/id:f1/parent_id:p1", "File/id:*/parent_id:p1"]
  end

  # topics/3 == every topic/3 of the params that match the entity
  test "topics/3 holds exactly the topics of the params that match the entity" do
    keys = [:id, :organization_id, {:parent_id, :nil_as_nil}]

    for parent_id <- [nil, "p1"] do
      file = %{id: "f1", organization_id: "o1", parent_id: parent_id}

      matching =
        for id <- [nil, "f1"], organization_id <- [nil, "o1"] do
          params = %{id: id, organization_id: organization_id, parent_id: parent_id}
          Topics.topic("File", keys, params)
        end

      assert Enum.sort(Topics.topics("File", keys, file)) == Enum.sort(matching)
    end

    topics = Topics.topics("File", keys, %{id: "f1", organization_id: "o1", parent_id: "p1"})
    refute Topics.topic("File", keys, %{organization_id: "o2", parent_id: "p1"}) in topics
    refute Topics.topic("File", keys, %{}) in topics
  end
end
