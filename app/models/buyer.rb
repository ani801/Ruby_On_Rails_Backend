class Buyer < ApplicationRecord
  has_secure_password
  has_one :cart, dependent: :destroy
  has_many :orders, dependent: :destroy
  has_many :stock_notifications, dependent: :destroy

  validates :name, presence: true
  validates :email, presence: true,
                    uniqueness: { case_sensitive: false },
                    format: { with: URI::MailTo::EMAIL_REGEXP }
  # Skips re-validating length on every update so an already-hashed password
  # (no plaintext `password` set) doesn't get rejected when other fields change.
  validates :password, length: { minimum: 6 }, if: -> { new_record? || password.present? }
end
