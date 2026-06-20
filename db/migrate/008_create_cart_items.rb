class CreateCartItems < ActiveRecord::Migration[8.1]
  def change
    create_table :cart_items do |t|
      t.bigint :cart_id, null: false
      t.bigint :product_id, null: false
      t.integer :quantity, null: false, default: 1

      t.timestamps
    end

    add_index :cart_items, :cart_id
    add_index :cart_items, :product_id
    add_index :cart_items, [:cart_id, :product_id], unique: true
    add_foreign_key :cart_items, :carts
    add_foreign_key :cart_items, :products
  end
end
