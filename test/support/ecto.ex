defmodule Durc.Test.Repo do
  use Ecto.Repo, otp_app: :durc, adapter: Ecto.Adapters.SQLite3
end

defmodule Durc.Test.Org do
  use Ecto.Schema

  schema "orgs" do
    field(:name, :string)
  end
end

defmodule Durc.Test.File do
  use Ecto.Schema
  import Ecto.Changeset

  schema "files" do
    field(:name, :string)
    field(:size, :integer)
    field(:parent_id, :integer)
    field(:label, :string)
    field(:deleted_at, :utc_datetime)
    belongs_to(:org, Durc.Test.Org)
  end

  def changeset(file, attrs) do
    file
    |> cast(attrs, [:name, :label, :size, :parent_id, :org_id])
    |> validate_required([:name])
  end

  # only the size can change
  def size_changeset(file, attrs) do
    file
    |> cast(attrs, [:size])
    |> validate_number(:size, greater_than: 0)
  end
end

defmodule Durc.Test.FileQuery do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key false
  embedded_schema do
    field(:offset, :integer, default: 0)
    field(:limit, :integer, default: 2)
    field(:order_by, Durc.Ecto.OrderBy, fields: [:name])
    field(:org_id, :integer)
    field(:search, :string)
  end

  def validate(params) do
    %__MODULE__{}
    |> cast(params, [:offset, :limit, :order_by, :org_id, :search])
    |> validate_required([:org_id])
    |> apply_action(:validate)
  end
end

defmodule Durc.Test.EventsAdapter do
  use Durc.Events.Adapter

  @impl true
  def handle_event(events, action, old, new, opts) do
    send(self(), {:event, events, action, old, new, opts})
  end

  @impl true
  def subscribe(events, params, opts) do
    send(self(), {:subscribe, events, params, topic(events, params), opts})
    :ok
  end

  @impl true
  def unsubscribe(events, params, opts) do
    send(self(), {:unsubscribe, events, params, topic(events, params), opts})
    :ok
  end
end

defmodule Durc.Test.NoSubscribeAdapter do
  use Durc.Events.Adapter

  @impl true
  def handle_event(_events, _action, _old, _new, _opts), do: :ok
end

defmodule Durc.Test.Files do
  use Durc.Ecto, repo: Durc.Test.Repo, schema: Durc.Test.File
end

defmodule Durc.Test.CustomFiles do
  use Durc.Ecto,
    repo: Durc.Test.Repo,
    schema: Durc.Test.File,
    query: Durc.Test.FileQuery,
    order_by: [desc: :name],
    filters: [search: {:search, [:name]}]

  import Ecto.Query

  @impl true
  def get_query(params, opts) do
    {with_deleted, opts} = Keyword.pop(opts, :with_deleted, false)

    with {:ok, query} <- super(params, opts) do
      if with_deleted, do: {:ok, query}, else: {:ok, where(query, [f], is_nil(f.deleted_at))}
    end
  end

  @impl true
  def delete(%Durc.Test.File{} = file, _opts) do
    file
    |> Ecto.Changeset.change(deleted_at: ~U[2026-01-01 00:00:00Z])
    |> Durc.Test.Repo.update()
  end

  def delete(id, opts), do: super(id, opts)
end

defmodule Durc.Test.Filters do
  import Ecto.Query

  def max_size(query, size), do: where(query, [f], f.size <= ^size)
end

# no query module: the filters are params next to the fields of the schema
defmodule Durc.Test.FilteredFiles do
  use Durc.Ecto,
    repo: Durc.Test.Repo,
    schema: Durc.Test.File,
    filters: [
      search: {:search, [:name, :label]},
      min_size: :min_size,
      max_size: &Durc.Test.Filters.max_size/2
    ]

  import Ecto.Query

  def min_size(query, size), do: where(query, [f], f.size >= ^size)
end

defmodule Durc.Test.LockedFiles do
  use Durc.Ecto, repo: Durc.Test.Repo, schema: Durc.Test.File, lock: true
end

defmodule Durc.Test.FileEvents do
  use Durc.Events,
    crud: Durc.Test.CustomFiles,
    name: "File",
    topic_keys: [:id, :org_id],
    adapter: Durc.Test.EventsAdapter
end

defmodule Durc.Test.PlainFileEvents do
  use Durc.Events, crud: Durc.Test.Files, adapter: Durc.Test.EventsAdapter
end

defmodule Durc.Test.TreeFiles do
  use Durc.Ecto,
    repo: Durc.Test.Repo,
    schema: Durc.Test.File,
    nil_as_value: [:parent_id]
end

defmodule Durc.Test.TreeFileEvents do
  use Durc.Events,
    crud: Durc.Test.TreeFiles,
    name: "File",
    adapter: Durc.Test.EventsAdapter,
    topic_keys: [:id, :org_id, {:parent_id, :nil_as_value}]
end

defmodule Durc.Test.PrefixAdapter do
  use Durc.Events.Adapter

  @impl true
  def handle_event(events, action, old, new, _opts) do
    send(self(), {:topics, action, topics(events, [old, new])})
  end

  @impl true
  def topic(events, params), do: "v2:" <> super(events, params)

  @impl true
  def topics(events, entities), do: Enum.map(super(events, entities), &("v2:" <> &1))
end

defmodule Durc.Test.PrefixFileEvents do
  use Durc.Events,
    crud: Durc.Test.Files,
    name: "File",
    adapter: Durc.Test.PrefixAdapter
end
