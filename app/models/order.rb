# A buyer's placed order, created from their cart at checkout (see Buyer::OrdersController#create).
class Order < ApplicationRecord
  belongs_to :buyer
  has_many :order_items, dependent: :destroy

  validates :status, inclusion: { in: %w[pending confirmed cancelled] }
end
