# A line item within an Order. unit_price is a snapshot of the product's price at purchase
# time, so it stays correct even if the seller changes the price afterward.
class OrderItem < ApplicationRecord
  belongs_to :order
  belongs_to :product

  validates :quantity,   numericality: { greater_than: 0 }
  validates :unit_price, numericality: { greater_than_or_equal_to: 0 }
end
