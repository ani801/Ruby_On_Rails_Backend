class CreateTemporaryRegistrations < ActiveRecord::Migration[8.1]
  def change
    create_table :temporary_registrations do |t|
      t.string :name, null: false
      t.string :email, null: false
      t.string :password_digest, null: false
      t.string :role, null: false
      t.string :otp_code, null: false
      t.datetime :otp_expires_at, null: false
      t.integer :attempt_count, default: 0
      t.datetime :last_sent_at, null: false

      t.timestamps
    end

    add_index :temporary_registrations, :email, unique: true
  end
end
