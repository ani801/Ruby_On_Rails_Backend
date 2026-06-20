class CreateCategories < ActiveRecord::Migration[8.1]
  def change
    create_table :categories do |t|
      t.string :name, null: false
      t.bigint :creator_id
      t.integer :usage_count, default: 0, null: false

      t.timestamps
    end

    add_index :categories, :name, unique: true
    add_foreign_key :categories, :sellers, column: :creator_id
  end
end
