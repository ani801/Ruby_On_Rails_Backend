module Api
  module V1
    class ProductsController < ApplicationController
      include Rails.application.routes.url_helpers

      # Public product listing with optional filtering/sorting — no auth required.
      def index
        products = Product.includes(:category, :seller)

        products = products.where(category_id: params[:category_id]) if params[:category_id].present?
        products = products.where(seller_id: params[:seller_id])     if params[:seller_id].present?
        products = products.where("price >= ?", params[:min_price])  if params[:min_price].present?
        products = products.where("price <= ?", params[:max_price])  if params[:max_price].present?
        products = products.where("inventory_count > 0")             if params[:in_stock] == "true"

        products = case params[:sort]
                   when "price_asc"  then products.order(price: :asc)
                   when "price_desc" then products.order(price: :desc)
                   when "name_asc"   then products.order(name: :asc)
                   when "name_desc"  then products.order(name: :desc)
                   else                   products.order(created_at: :desc)
                   end

        render json: products.map { |p| product_json(p) }
      end

      # Public single-product detail view, including the long-form description.
      def show
        product = Product.includes(:category, :seller).find_by(id: params[:id])
        unless product
          Rails.logger.warn("[Products#show] Product##{params[:id]} not found")
          return render json: { error: "Product not found" }, status: :not_found
        end

        render json: product_json(product, detail: true)
      end

      private

      # Serializes a Product for API responses; `detail: true` adds the description field
      # (used on the show action but omitted from the index list for a lighter payload).
      def product_json(product, detail: false)
        data = {
          id:              product.id,
          name:            product.name,
          price:           product.price,
          inventory_count: product.inventory_count,
          in_stock:        product.in_stock?,
          category_id:     product.category_id,
          category_name:   product.category&.name,
          seller_id:       product.seller_id,
          seller_name:     product.seller&.name,
          image_url:       image_url_for(product),
          created_at:      product.created_at
        }
        data[:description] = product.description if detail
        data
      end

      # Returns a public URL for the product's attached image, or nil if none was uploaded.
      def image_url_for(product)
        return nil unless product.image.attached?
        url_for(product.image)
      end

      # Active Storage's url_for needs an explicit host since this is an API-only app
      # with no default request context for view helpers.
      def default_url_options
        { host: request.host_with_port, protocol: request.protocol }
      end
    end
  end
end
