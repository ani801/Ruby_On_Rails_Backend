# A buyer's subscription to be alerted when a specific out-of-stock product is restocked.
class StockNotification < ApplicationRecord
  belongs_to :buyer
  belongs_to :product

  # One subscription per buyer/product pair — prevents duplicate restock emails/pushes.
  validates :buyer_id, uniqueness: { scope: :product_id,
                                     message: "already subscribed to this product" }
end
