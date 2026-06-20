module Api
  module V1
    module Buyer
      class StockNotificationsController < ApplicationController
        before_action :require_verified_buyer!

        # Subscribes the buyer to be alerted (email + push) when an out-of-stock product is restocked.
        def create
          product = Product.find_by(id: params[:product_id])
          unless product
            Rails.logger.warn("[Buyer::StockNotifications#create] Buyer##{@current_buyer.id} requested missing product##{params[:product_id]}")
            return render json: { error: "Product not found" }, status: :not_found
          end

          notification = @current_buyer.stock_notifications.build(product: product)

          if notification.save
            Rails.logger.info("[Buyer::StockNotifications#create] Buyer##{@current_buyer.id} subscribed to restock alerts for product##{product.id}")
            render json: {
              id:         notification.id,
              product_id: notification.product_id,
              message:    "Subscribed to restock notifications for #{product.name}"
            }, status: :created
          else
            # Most commonly fails because of the buyer_id/product_id uniqueness validation
            # (already subscribed) rather than a true data error.
            Rails.logger.warn("[Buyer::StockNotifications#create] Validation failed for buyer##{@current_buyer.id}: #{notification.errors.full_messages.join(', ')}")
            render json: { errors: notification.errors.full_messages }, status: :unprocessable_entity
          end
        end

        # Cancels an existing restock subscription.
        def destroy
          notification = @current_buyer.stock_notifications.find_by(id: params[:id])
          unless notification
            Rails.logger.warn("[Buyer::StockNotifications#destroy] Notification##{params[:id]} not found for buyer##{@current_buyer.id}")
            return render json: { error: "Notification not found" }, status: :not_found
          end

          Rails.logger.info("[Buyer::StockNotifications#destroy] Buyer##{@current_buyer.id} unsubscribed notification##{notification.id}")
          notification.destroy
          render json: { message: "Unsubscribed from restock notifications" }
        end
      end
    end
  end
end
