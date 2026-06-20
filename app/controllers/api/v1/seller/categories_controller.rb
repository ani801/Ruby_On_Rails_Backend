module Api
  module V1
    module Seller
      class CategoriesController < ApplicationController
        before_action :require_verified_seller!

        # Lists every global category (categories aren't seller-scoped — any seller can browse all of them).
        def index
          categories = Category.all.order(name: :asc)
          render json: categories.map { |c| category_json(c) }
        end

        # Shows a single category along with the products currently filed under it.
        def show
          category = Category.includes(products: [:seller]).find_by(id: params[:id])
          unless category
            Rails.logger.warn("[Seller::Categories#show] Category##{params[:id]} not found")
            return render json: { error: "Category not found" }, status: :not_found
          end

          render json: category_json(category, with_products: true)
        end

        # Autocomplete search used while a seller is typing a category name.
        # Two-pass match: names starting with the query rank above names merely containing it,
        # both passes ordered by popularity (usage_count) and capped at 5 results.
        def suggestions
          q = params[:q].to_s.strip
          return render json: [] if q.length < 2

          starts_with = Category.where("name LIKE ?", "#{q}%").order(usage_count: :desc)
          contains    = Category.where("name LIKE ?", "%#{q}%")
                                .where.not(id: starts_with.select(:id))
                                .order(usage_count: :desc)

          results = (starts_with + contains).first(5)
          render json: results.map { |c| { id: c.id, name: c.name, usage_count: c.usage_count } }
        end

        # Finds an existing category by its normalized name, or creates a new one owned by this seller.
        # Reusing existing categories (rather than letting sellers create duplicates/near-duplicates)
        # is why find_or_create_by is required instead of a plain create.
        def create
          normalized = params[:name].to_s.strip.downcase.capitalize.pluralize

          category = Category.find_or_create_by(name: normalized) do |c|
            c.creator_id = @current_seller.id
          end

          if category.persisted?
            status = category.previously_new_record? ? :created : :ok
            if status == :created
              Rails.logger.info("[Seller::Categories#create] New category##{category.id} '#{category.name}' created by seller##{@current_seller.id}")
            else
              Rails.logger.info("[Seller::Categories#create] Existing category##{category.id} '#{category.name}' reused by seller##{@current_seller.id}")
            end
            render json: category_json(category), status: status
          else
            Rails.logger.warn("[Seller::Categories#create] Validation failed for seller##{@current_seller.id}: #{category.errors.full_messages.join(', ')}")
            render json: { errors: category.errors.full_messages }, status: :unprocessable_entity
          end
        end

        # Deletes a category, but only if its creator is requesting it and no products use it anymore.
        def destroy
          category = Category.find_by(id: params[:id])
          unless category
            Rails.logger.warn("[Seller::Categories#destroy] Category##{params[:id]} not found")
            return render json: { error: "Category not found" }, status: :not_found
          end

          unless category.creator_id == @current_seller.id
            Rails.logger.warn("[Seller::Categories#destroy] Seller##{@current_seller.id} attempted to delete category##{category.id} owned by seller##{category.creator_id}")
            return render json: { error: "Only the category creator can delete it" }, status: :forbidden
          end

          # usage_count > 0 means at least one product still references this category —
          # deleting it would orphan those products' category_id.
          if category.usage_count > 0
            Rails.logger.warn("[Seller::Categories#destroy] Rejected delete of category##{category.id}: usage_count=#{category.usage_count}")
            return render json: { error: "Cannot delete category that still has products" },
                          status: :unprocessable_entity
          end

          Rails.logger.info("[Seller::Categories#destroy] Category##{category.id} '#{category.name}' deleted by seller##{@current_seller.id}")
          category.destroy
          render json: { message: "Category deleted successfully" }
        end

        private

        # Serializes a Category for the seller-facing API; `with_products: true` nests its product list.
        def category_json(category, with_products: false)
          data = {
            id:          category.id,
            name:        category.name,
            usage_count: category.usage_count,
            creator_id:  category.creator_id
          }

          if with_products
            data[:products] = category.products.map do |p|
              {
                id:              p.id,
                name:            p.name,
                price:           p.price,
                inventory_count: p.inventory_count,
                seller_name:     p.seller&.name
              }
            end
          end

          data
        end
      end
    end
  end
end
