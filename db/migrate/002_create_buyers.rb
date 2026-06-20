class CreateBuyers < ActiveRecord::Migration[8.1]
  def change
    create_table :buyers do |t|
      t.string :name, null: false
      t.string :email, null: false
      t.string :password_digest, null: false
      t.boolean :verified, default: false
      t.string :verification_token
      t.datetime :token_expires_at
      t.string :push_token

      t.timestamps
    end

    add_index :buyers, :email, unique: true
  end
end
