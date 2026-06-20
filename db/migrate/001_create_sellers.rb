class CreateSellers < ActiveRecord::Migration[8.1]
  def change
    create_table :sellers do |t|
      t.string :name, null: false
      t.string :email, null: false
      t.string :password_digest, null: false
      t.string :password_reset_token, default: nil
      t.datetime :reset_token_expires_at, default: nil

      t.timestamps
    end

    add_index :sellers, :email, unique: true
  end
end
