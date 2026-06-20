# A buyer's shopping cart — created lazily on first add-to-cart, holds CartItems until checkout.
class Cart < ApplicationRecord
  belongs_to :buyer
  has_many :cart_items, dependent: :destroy
  has_many :products, through: :cart_items
end
