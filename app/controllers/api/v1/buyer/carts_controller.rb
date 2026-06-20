module Api
  module V1
    module Buyer
      class CartsController < ApplicationController
        before_action :require_verified_buyer!

        # Returns the current buyer's cart with its items, or an empty cart shape if none exists yet.
        def show
          cart = Cart.includes(cart_items: { product: :seller })
                     .find_by(buyer_id: @current_buyer.id)

          # A buyer has no Cart row until their first item is added (see CartItemsController#create),
          # so a missing cart is normal and just means "nothing in it yet".
          if cart.nil?
            return render json: { id: nil, items: [] }
          end

          render json: {
            id:    cart.id,
            items: cart.cart_items.map { |item| cart_item_json(item) }
          }
        end

        private

        # Serializes a CartItem with enough product detail for the cart view (price, stock, seller).
        def cart_item_json(item)
          {
            id:       item.id,
            quantity: item.quantity,
            product:  {
              id:              item.product.id,
              name:            item.product.name,
              price:           item.product.price,
              inventory_count: item.product.inventory_count,
              in_stock:        item.product.in_stock?,
              seller_name:     item.product.seller&.name
            }
          }
        end
      end
    end
  end
end
