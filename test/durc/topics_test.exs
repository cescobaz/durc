defmodule Durc.TopicsTest do
  use ExUnit.Case, async: true

  doctest Durc.Topics

  alias Durc.Topics

  @keys [:id, :organization_id, :parent_id]

  test "topic/3 treats nil like a missing key" do
    assert Topics.topic("File", @keys, %{parent_id: nil}) == Topics.topic("File", @keys, %{})
  end

  test "topic/3 maps nil to nil for a :nil_as_value key" do
    keys = [:id, {:parent_id, :nil_as_value}]

    assert Topics.topic("File", keys, %{parent_id: nil}) == "File/id:*/parent_id:nil"
    assert Topics.topic("File", keys, %{"id" => "f1"}) == "File/id:f1/parent_id:nil"
    assert Topics.topic("File", keys, %{parent_id: "p1"}) == "File/id:*/parent_id:p1"
  end

  test "topic/3 maps :any to * for every kind of key" do
    keys = [:id, {:parent_id, :nil_as_value}]

    assert Topics.topic("File", keys, %{parent_id: :any}) == "File/id:*/parent_id:*"

    assert Topics.topic("File", keys, %{"id" => :any, "parent_id" => :any}) ==
             "File/id:*/parent_id:*"

    assert Topics.topic("File", keys, %{id: :any}) == "File/id:*/parent_id:nil"

    # every entity has the :any topic
    for parent_id <- [nil, "p1"] do
      topics = Topics.topics("File", keys, %{id: "f1", parent_id: parent_id})
      assert Topics.topic("File", keys, %{parent_id: :any}) in topics
    end
  end

  test "topics/3 has no duplicates when a value is * or nil" do
    assert Topics.topics("File", [:id], %{id: "*"}) == ["File/id:*"]

    assert Topics.topics("File", [{:parent_id, :nil_as_value}], %{parent_id: "nil"}) ==
             Topics.topics("File", [{:parent_id, :nil_as_value}], %{parent_id: nil})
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

  test "topics/3 treats nil like any value for a :nil_as_value key" do
    keys = [:id, {:parent_id, :nil_as_value}]

    assert Topics.topics("File", keys, %{id: "f1", parent_id: nil}) ==
             [
               "File/id:f1/parent_id:nil",
               "File/id:f1/parent_id:*",
               "File/id:*/parent_id:nil",
               "File/id:*/parent_id:*"
             ]

    # same shape as a real value
    assert Topics.topics("File", keys, %{id: "f1", parent_id: "hello"}) ==
             [
               "File/id:f1/parent_id:hello",
               "File/id:f1/parent_id:*",
               "File/id:*/parent_id:hello",
               "File/id:*/parent_id:*"
             ]

    assert Topics.topics("File", keys, %{id: "f1", parent_id: "hello"}) ==
             Topics.topics("File", [:id, :parent_id], %{id: "f1", parent_id: "hello"})
  end

  test "topics/3 holds the topic of every params that match the entity, also with nil" do
    keys = [:id, :organization_id, {:parent_id, :nil_as_value}]

    for parent_id <- [nil, "p1"] do
      file = %{id: "f1", organization_id: "o1", parent_id: parent_id}
      topics = Topics.topics("File", keys, file)

      assert length(topics) == 8

      for id <- [nil, "f1"], organization_id <- [nil, "o1"] do
        params = %{id: id, organization_id: organization_id, parent_id: parent_id}
        assert Topics.topic("File", keys, params) in topics
      end
    end

    topics = Topics.topics("File", keys, %{id: "f1", organization_id: "o1", parent_id: "p1"})
    refute Topics.topic("File", keys, %{organization_id: "o2", parent_id: "p1"}) in topics
    # missing parent_id means nil for this key
    refute Topics.topic("File", keys, %{}) in topics
  end
end
