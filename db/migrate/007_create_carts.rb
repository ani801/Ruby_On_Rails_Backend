class CreateCarts < ActiveRecord::Migration[8.1]
  def change
    create_table :carts do |t|
      t.bigint :buyer_id, null: false

      t.timestamps
    end

    add_index :carts, :buyer_id, unique: true
    add_foreign_key :carts, :buyers
  end
end
