class CreateProducts < ActiveRecord::Migration[8.1]
  def change
    create_table :products do |t|
      t.string :name, null: false
      t.text :description
      t.decimal :price, precision: 10, scale: 2, default: 0
      t.integer :inventory_count, default: 0
      t.bigint :category_id
      t.bigint :seller_id, null: false

      t.timestamps
    end

    add_index :products, :category_id
    add_index :products, :seller_id
    add_foreign_key :products, :categories
    add_foreign_key :products, :sellers
  end
end
