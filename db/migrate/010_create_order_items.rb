class CreateOrderItems < ActiveRecord::Migration[8.1]
  def change
    create_table :order_items do |t|
      t.bigint :order_id, null: false
      t.bigint :product_id
      t.integer :quantity, null: false
      t.decimal :unit_price, precision: 10, scale: 2, null: false

      t.timestamps
    end

    add_index :order_items, :order_id
    add_foreign_key :order_items, :orders
    add_foreign_key :order_items, :products
  end
end
