module Api
  module V1
    module Seller
      class ProductsController < ApplicationController
        include Rails.application.routes.url_helpers

        before_action :require_verified_seller!
        before_action :set_product, only: [:update, :destroy]
        before_action :authorize_seller!, only: [:update, :destroy]

        # Creates a product owned by the authenticated seller.
        def create
          # seller_id always comes from @current_seller, never from params, so a seller
          # can't create a product on someone else's behalf.
          product = @current_seller.products.build(product_params)

          if product.save
            Rails.logger.info("[Seller::Products#create] Product##{product.id} '#{product.name}' created by seller##{@current_seller.id}")
            render json: product_json(product), status: :created
          else
            Rails.logger.warn("[Seller::Products#create] Validation failed for seller##{@current_seller.id}: #{product.errors.full_messages.join(', ')}")
            render json: { errors: product.errors.full_messages }, status: :unprocessable_entity
          end
        end

        # Updates a product already confirmed (via authorize_seller!) to belong to this seller.
        def update
          if @product.update(product_params)
            Rails.logger.info("[Seller::Products#update] Product##{@product.id} updated by seller##{@current_seller.id}: fields=#{product_params.keys.join(', ')}")
            render json: product_json(@product)
          else
            Rails.logger.warn("[Seller::Products#update] Validation failed for product##{@product.id}: #{@product.errors.full_messages.join(', ')}")
            render json: { errors: @product.errors.full_messages }, status: :unprocessable_entity
          end
        end

        # Deletes a product already confirmed to belong to this seller.
        def destroy
          Rails.logger.info("[Seller::Products#destroy] Product##{@product.id} '#{@product.name}' deleted by seller##{@current_seller.id}")
          @product.destroy
          render json: { message: "Product deleted successfully" }
        end

        private

        # Loads the target product for update/destroy, rendering 404 if it doesn't exist.
        def set_product
          @product = Product.find_by(id: params[:id])
          unless @product
            Rails.logger.warn("[Seller::Products] Product##{params[:id]} not found")
            render json: { error: "Product not found" }, status: :not_found
          end
        end

        # Blocks a seller from modifying a product they don't own.
        def authorize_seller!
          return if performed?
          unless @product.seller_id == @current_seller.id
            Rails.logger.warn("[Seller::Products] Seller##{@current_seller.id} attempted to modify product##{@product.id} owned by seller##{@product.seller_id}")
            render json: { error: "Not authorized" }, status: :forbidden
          end
        end

        # Whitelist of product attributes a seller may set directly; seller_id is deliberately excluded.
        def product_params
          params.require(:product).permit(:name, :description, :price, :inventory_count, :category_id, :image)
        end

        # Serializes a Product for the seller-facing API, including fields a seller needs to manage it.
        def product_json(product)
          {
            id:              product.id,
            name:            product.name,
            description:     product.description,
            price:           product.price,
            inventory_count: product.inventory_count,
            category_id:     product.category_id,
            seller_id:       product.seller_id,
            image_url:       product.image.attached? ? url_for(product.image) : nil
          }
        end

        # Active Storage's url_for needs an explicit host since this is an API-only app
        # with no default request context for view helpers.
        def default_url_options
          { host: request.host_with_port, protocol: request.protocol }
        end
      end
    end
  end
end
