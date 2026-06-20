class Seller < ApplicationRecord
  has_secure_password
  has_many :products, dependent: :destroy
  has_many :created_categories, class_name: "Category",
           foreign_key: "creator_id", dependent: :nullify

  validates :name, presence: true
  validates :email, presence: true,
                    uniqueness: { case_sensitive: false },
                    format: { with: URI::MailTo::EMAIL_REGEXP }
  # No new_record? check needed here (unlike Buyer) since sellers are only ever created
  # via verify_otp with a pre-hashed password_digest already set, never a blank password.
  validates :password, length: { minimum: 6 }, if: -> { password.present? }
end
