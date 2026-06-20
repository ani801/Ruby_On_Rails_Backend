class CreateOrders < ActiveRecord::Migration[8.1]
  def change
    create_table :orders do |t|
      t.bigint :buyer_id, null: false
      t.string :status, default: "pending"
      t.decimal :total_price, precision: 10, scale: 2

      t.timestamps
    end

    add_index :orders, :buyer_id
    add_foreign_key :orders, :buyers
  end
end
