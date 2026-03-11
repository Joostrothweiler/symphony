defmodule SymphonyElixir.OrderService do
  @moduledoc """
  Shared persistence service for an order-service lambda.

  Orders and products are intentionally stored in one shared DynamoDB-style
  table to keep a single deployment/data ownership boundary.
  """

  @type entity_type :: :order | :product
  @type entity_id :: String.t()
  @type payload :: map()
  @type table_key :: {String.t(), String.t()}
  @type table_item :: %{
          pk: String.t(),
          sk: String.t(),
          entity_type: entity_type(),
          payload: payload()
        }
  @type table :: %{optional(table_key()) => table_item()}

  @shared_partition "ORDER_SERVICE"

  @spec new_table() :: table()
  def new_table, do: %{}

  @spec put_order(table(), entity_id(), payload()) :: table()
  def put_order(table, order_id, order_payload)
      when is_map(table) and is_binary(order_id) and is_map(order_payload) do
    put_item(table, :order, order_id, order_payload)
  end

  @spec get_order(table(), entity_id()) :: {:ok, payload()} | :error
  def get_order(table, order_id) when is_map(table) and is_binary(order_id) do
    get_item_payload(table, :order, order_id)
  end

  @spec put_product(table(), entity_id(), payload()) :: table()
  def put_product(table, product_id, product_payload)
      when is_map(table) and is_binary(product_id) and is_map(product_payload) do
    put_item(table, :product, product_id, product_payload)
  end

  @spec get_product(table(), entity_id()) :: {:ok, payload()} | :error
  def get_product(table, product_id) when is_map(table) and is_binary(product_id) do
    get_item_payload(table, :product, product_id)
  end

  defp put_item(table, entity_type, entity_id, payload) do
    {pk, sk} = table_key(entity_type, entity_id)
    item = %{pk: pk, sk: sk, entity_type: entity_type, payload: payload}
    Map.put(table, {pk, sk}, item)
  end

  defp get_item_payload(table, entity_type, entity_id) do
    key = table_key(entity_type, entity_id)

    case Map.fetch(table, key) do
      {:ok, %{payload: payload}} -> {:ok, payload}
      :error -> :error
    end
  end

  defp table_key(entity_type, entity_id) do
    {@shared_partition, "#{key_prefix(entity_type)}##{entity_id}"}
  end

  defp key_prefix(:order), do: "ORDER"
  defp key_prefix(:product), do: "PRODUCT"
end
