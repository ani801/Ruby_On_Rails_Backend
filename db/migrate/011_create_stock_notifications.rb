class CreateStockNotifications < ActiveRecord::Migration[8.1]
  def change
    create_table :stock_notifications do |t|
      t.bigint :buyer_id, null: false
      t.bigint :product_id, null: false
      t.datetime :notified_at, default: nil

      t.timestamps
    end

    add_index :stock_notifications, :buyer_id
    add_index :stock_notifications, :product_id
    add_index :stock_notifications, [:buyer_id, :product_id], unique: true
    add_foreign_key :stock_notifications, :buyers
    add_foreign_key :stock_notifications, :products
  end
end
