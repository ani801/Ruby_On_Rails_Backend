# A single product line within a Cart, with the quantity the buyer wants to purchase.
class CartItem < ApplicationRecord
  belongs_to :cart
  belongs_to :product

  validates :quantity, numericality: { greater_than: 0 }
  validate :quantity_does_not_exceed_stock

  private

  # Prevents adding/updating a cart line to more units than the product actually has in stock.
  def quantity_does_not_exceed_stock
    return unless product && quantity
    if quantity > product.inventory_count
      errors.add(:quantity, "only #{product.inventory_count} items available in stock")
    end
  end
end
