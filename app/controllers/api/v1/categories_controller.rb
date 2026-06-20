module Api
  module V1
    class CategoriesController < ApplicationController
      # Public listing of every global category — categories are shared across all sellers.
      def index
        categories = Category.all.order(name: :asc)
        render json: categories.map { |c| category_json(c) }
      end

      # Public single-category view, including the products currently filed under it.
      def show
        category = Category.includes(products: [:seller]).find_by(id: params[:id])
        unless category
          Rails.logger.warn("[Categories#show] Category##{params[:id]} not found")
          return render json: { error: "Category not found" }, status: :not_found
        end

        render json: category_json(category, with_products: true)
      end

      private

      # Serializes a Category for API responses; `with_products: true` nests its product list
      # (used on the show action, omitted from index for a lighter payload).
      def category_json(category, with_products: false)
        data = {
          id:          category.id,
          name:        category.name,
          usage_count: category.usage_count
        }

        if with_products
          data[:products] = category.products.map do |p|
            {
              id:              p.id,
              name:            p.name,
              price:           p.price,
              inventory_count: p.inventory_count,
              in_stock:        p.in_stock?,
              seller_name:     p.seller&.name
            }
          end
        end

        data
      end
    end
  end
end
