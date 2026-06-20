module Api
  module V1
    module Buyer
      class CartItemsController < ApplicationController
        before_action :require_verified_buyer!

        # Adds a product to the buyer's cart, merging quantity into an existing line if it's
        # already there rather than creating a duplicate row for the same product.
        def create
          product = Product.find_by(id: params[:product_id])
          unless product
            Rails.logger.warn("[Buyer::CartItems#create] Buyer##{@current_buyer.id} requested missing product##{params[:product_id]}")
            return render json: { error: "Product not found" }, status: :not_found
          end

          # Lazily creates the cart on first add — buyers don't get one at registration.
          cart     = @current_buyer.cart || @current_buyer.create_cart!
          quantity = params[:quantity].to_i > 0 ? params[:quantity].to_i : 1
          existing = cart.cart_items.find_by(product_id: product.id)

          if existing
            existing.quantity += quantity
            item = existing
          else
            item = cart.cart_items.build(product: product, quantity: quantity)
          end

          if item.save
            Rails.logger.info("[Buyer::CartItems#create] Buyer##{@current_buyer.id} added product##{product.id} qty=#{quantity} (cart_item##{item.id})")
            render json: cart_item_json(item), status: existing ? :ok : :created
          else
            Rails.logger.warn("[Buyer::CartItems#create] Validation failed for buyer##{@current_buyer.id}: #{item.errors.full_messages.join(', ')}")
            render json: { errors: item.errors.full_messages }, status: :unprocessable_entity
          end
        end

        # Overwrites the quantity on an existing cart line item (e.g. from a quantity stepper in the UI).
        def update
          item = @current_buyer.cart&.cart_items&.find_by(id: params[:id])
          unless item
            Rails.logger.warn("[Buyer::CartItems#update] Cart item##{params[:id]} not found for buyer##{@current_buyer.id}")
            return render json: { error: "Cart item not found" }, status: :not_found
          end

          if item.update(quantity: params[:quantity].to_i)
            Rails.logger.info("[Buyer::CartItems#update] Buyer##{@current_buyer.id} updated cart_item##{item.id} to qty=#{item.quantity}")
            render json: cart_item_json(item)
          else
            Rails.logger.warn("[Buyer::CartItems#update] Validation failed for cart_item##{item.id}: #{item.errors.full_messages.join(', ')}")
            render json: { errors: item.errors.full_messages }, status: :unprocessable_entity
          end
        end

        # Removes a single line item from the buyer's cart.
        def destroy
          item = @current_buyer.cart&.cart_items&.find_by(id: params[:id])
          unless item
            Rails.logger.warn("[Buyer::CartItems#destroy] Cart item##{params[:id]} not found for buyer##{@current_buyer.id}")
            return render json: { error: "Cart item not found" }, status: :not_found
          end

          Rails.logger.info("[Buyer::CartItems#destroy] Buyer##{@current_buyer.id} removed cart_item##{item.id}")
          item.destroy
          render json: { message: "Item removed from cart" }
        end

        private

        # Serializes a CartItem with just enough product detail for the cart-mutation responses.
        def cart_item_json(item)
          {
            id:       item.id,
            quantity: item.quantity,
            product:  {
              id:    item.product.id,
              name:  item.product.name,
              price: item.product.price
            }
          }
        end
      end
    end
  end
end
