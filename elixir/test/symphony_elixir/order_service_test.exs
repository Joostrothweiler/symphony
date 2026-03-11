defmodule SymphonyElixir.OrderServiceTest do
  use ExUnit.Case, async: true

  alias SymphonyElixir.OrderService

  test "stores and retrieves orders" do
    table = OrderService.new_table()
    order = %{"id" => "order-1", "total_cents" => 2_150}
    updated_table = OrderService.put_order(table, "order-1", order)

    assert {:ok, order} == OrderService.get_order(updated_table, "order-1")
    assert :error == OrderService.get_order(updated_table, "missing-order")
  end

  test "stores and retrieves products" do
    table = OrderService.new_table()
    product = %{"id" => "product-1", "name" => "Mug"}
    updated_table = OrderService.put_product(table, "product-1", product)

    assert {:ok, product} == OrderService.get_product(updated_table, "product-1")
    assert :error == OrderService.get_product(updated_table, "missing-product")
  end

  test "orders and products share one table without key collisions" do
    table =
      OrderService.new_table()
      |> OrderService.put_order("42", %{"kind" => "order"})
      |> OrderService.put_product("42", %{"kind" => "product"})

    assert map_size(table) == 2
    assert {:ok, %{"kind" => "order"}} == OrderService.get_order(table, "42")
    assert {:ok, %{"kind" => "product"}} == OrderService.get_product(table, "42")
    assert :error == OrderService.get_order(table, "product-only")
    assert :error == OrderService.get_product(table, "order-only")
  end
end
