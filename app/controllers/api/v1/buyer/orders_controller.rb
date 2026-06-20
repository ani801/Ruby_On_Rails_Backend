module Api
  module V1
    module Buyer
      class OrdersController < ApplicationController
        before_action :require_verified_buyer!

        # Lists the buyer's own orders, most recent first.
        def index
          orders = @current_buyer.orders.order(created_at: :desc)
          render json: orders.map { |o| order_json(o) }
        end

        # Shows a single order belonging to the buyer, including its line items.
        def show
          order = @current_buyer.orders.find_by(id: params[:id])
          unless order
            Rails.logger.warn("[Buyer::Orders#show] Order##{params[:id]} not found for buyer##{@current_buyer.id}")
            return render json: { error: "Order not found" }, status: :not_found
          end

          render json: order_json(order, with_items: true)
        end

        # Converts the buyer's current cart into an Order: snapshots prices, decrements stock,
        # and empties the cart — all inside one transaction so a mid-way failure can't leave
        # a half-placed order or stock decremented without a matching order_item.
        def create
          cart = @current_buyer.cart

          if cart.nil? || cart.cart_items.empty?
            Rails.logger.warn("[Buyer::Orders#create] Buyer##{@current_buyer.id} attempted checkout with empty cart")
            return render json: { error: "Cart is empty" }, status: :unprocessable_entity
          end

          items = cart.cart_items.includes(:product)

          # Re-check stock at checkout time, since it may have changed since items were added to the cart.
          stock_errors = items.filter_map do |item|
            if item.quantity > item.product.inventory_count
              "#{item.product.name}: only #{item.product.inventory_count} in stock"
            end
          end

          if stock_errors.any?
            Rails.logger.warn("[Buyer::Orders#create] Buyer##{@current_buyer.id} checkout blocked by stock errors: #{stock_errors.join('; ')}")
            return render json: { errors: stock_errors }, status: :unprocessable_entity
          end

          order = nil

          ActiveRecord::Base.transaction do
            total = items.sum { |i| i.quantity * i.product.price }

            order = @current_buyer.orders.create!(
              status:      "pending",
              total_price: total
            )

            items.each do |item|
              # unit_price is captured now, as a snapshot — if the seller changes the
              # product's price later, past orders must keep showing what was actually paid.
              order.order_items.create!(
                product:    item.product,
                quantity:   item.quantity,
                unit_price: item.product.price
              )
              item.product.decrement!(:inventory_count, item.quantity)
            end

            cart.cart_items.destroy_all
          end

          Rails.logger.info("[Buyer::Orders#create] Order##{order.id} placed by buyer##{@current_buyer.id}, total=#{order.total_price}, items=#{items.size}")

          render json: order_json(order, with_items: true), status: :created
        end

        private

        # Serializes an Order; `with_items: true` nests its line items (used on show/create,
        # omitted from the index list for a lighter payload).
        def order_json(order, with_items: false)
          data = {
            id:          order.id,
            status:      order.status,
            total_price: order.total_price,
            created_at:  order.created_at
          }

          if with_items
            data[:items] = order.order_items.includes(:product).map do |oi|
              {
                id:           oi.id,
                quantity:     oi.quantity,
                unit_price:   oi.unit_price,
                product_name: oi.product&.name
              }
            end
          end

          data
        end
      end
    end
  end
end
