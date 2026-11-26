if Code.ensure_loaded?(Ecto) do
  defmodule Durc.Ecto.OrderBy do
    @moduledoc """
    An Ecto type that casts the `order_by` param into the order of a query.

    Use it in a query module, see `Durc.Ecto`:

        embedded_schema do
          field :order_by, Durc.Ecto.OrderBy, fields: [:name, :size]
        end

    Only the given `:fields` can be used, any other field is a cast error.

    ## Accepted values

      * a string of fields separated by a comma, `-` means descending:
        `"name"`, `"-size,name"`
      * a field or a list of fields, as atoms or strings: `:name`, `["-size", "name"]`
      * a keyword list, as in `Ecto.Query.order_by/3`: `[desc: :size, asc: :name]`

    The cast value is always a keyword list: `[desc: :size, asc: :name]`.
    """

    use Ecto.ParameterizedType

    @directions [
      :asc,
      :asc_nulls_last,
      :asc_nulls_first,
      :desc,
      :desc_nulls_last,
      :desc_nulls_first
    ]

    @impl true
    def init(opts) do
      fields = Keyword.fetch!(opts, :fields)

      (is_list(fields) and Enum.all?(fields, &is_atom/1)) ||
        raise ArgumentError, "Durc.Ecto.OrderBy expects :fields to be a list of atoms"

      %{fields: Map.new(fields, &{Atom.to_string(&1), &1})}
    end

    @impl true
    def type(_params), do: :any

    @impl true
    def cast(nil, _params), do: {:ok, nil}

    def cast(value, params) when is_binary(value) do
      value |> String.split(",", trim: true) |> Enum.map(&String.trim/1) |> cast(params)
    end

    def cast(value, params) when is_atom(value) or is_tuple(value), do: cast([value], params)

    def cast(values, %{fields: fields}) when is_list(values) do
      Enum.reduce_while(values, {:ok, []}, fn value, {:ok, acc} ->
        case cast_term(value, fields) do
          {:ok, term} -> {:cont, {:ok, [term | acc]}}
          :error -> {:halt, :error}
        end
      end)
      |> case do
        {:ok, terms} -> {:ok, Enum.reverse(terms)}
        :error -> :error
      end
    end

    def cast(_value, _params), do: :error

    @impl true
    def load(value, _loader, _params), do: {:ok, value}

    @impl true
    def dump(value, _dumper, _params), do: {:ok, value}

    defp cast_term({direction, field}, fields) when direction in @directions do
      with {:ok, field} <- cast_field(field, fields), do: {:ok, {direction, field}}
    end

    defp cast_term("-" <> field, fields), do: cast_term({:desc, field}, fields)
    defp cast_term(field, fields) when is_binary(field), do: cast_term({:asc, field}, fields)

    defp cast_term(field, fields) when is_atom(field) and field != nil do
      cast_term({:asc, field}, fields)
    end

    defp cast_term(_term, _fields), do: :error

    defp cast_field(field, fields) when is_atom(field) and field != nil do
      cast_field(Atom.to_string(field), fields)
    end

    defp cast_field(field, fields) when is_binary(field),
      do: Map.fetch(fields, String.trim(field))

    defp cast_field(_field, _fields), do: :error
  end
end
