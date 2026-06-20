class Product < ApplicationRecord
  belongs_to :category, optional: true
  belongs_to :seller
  has_one_attached :image
  has_many :cart_items, dependent: :destroy
  has_many :order_items, dependent: :nullify
  has_many :stock_notifications, dependent: :destroy

  validates :name, presence: true
  validates :price, numericality: { greater_than_or_equal_to: 0 }
  validates :inventory_count, numericality: { greater_than_or_equal_to: 0 }

  after_save    :notify_buyers_if_restocked, if: :saved_change_to_inventory_count?
  after_create  :increment_category_usage_count
  after_destroy :decrement_category_usage_count
  after_update  :sync_category_usage_count_on_change

  # True when the product has units available to purchase.
  def in_stock?
    inventory_count > 0
  end

  private

  # Detects a 0 -> positive inventory transition and queues restock alerts for subscribed buyers.
  def notify_buyers_if_restocked
    if inventory_count > 0 && inventory_count_before_last_save == 0
      Rails.logger.info("[Product] Product##{id} '#{name}' restocked, queuing RestockNotificationJob")
      RestockNotificationJob.perform_later(id)
    end
  end

  # Bumps the owning category's usage_count when a new product is filed under it.
  def increment_category_usage_count
    category&.increment!(:usage_count)
  end

  # Decrements the category's usage_count when its last product is removed, and queues
  # cleanup of the category if it's now unused (category_id_before_last_save covers the
  # case where the product's category was reassigned right before destruction).
  def decrement_category_usage_count
    cat = category || Category.find_by(id: category_id_before_last_save)
    return unless cat
    cat.decrement!(:usage_count)
    if cat.usage_count <= 0
      Rails.logger.info("[Product] Category##{cat.id} usage_count reached zero, queuing CleanupEmptyCategoriesJob")
      CleanupEmptyCategoriesJob.perform_later(cat.id)
    end
  end

  # Keeps both categories' usage_count accurate when a product is moved from one category to another.
  def sync_category_usage_count_on_change
    return unless saved_change_to_category_id?
    old_cat = Category.find_by(id: category_id_before_last_save)
    if old_cat
      old_cat.decrement!(:usage_count)
      if old_cat.usage_count <= 0
        Rails.logger.info("[Product] Category##{old_cat.id} usage_count reached zero, queuing CleanupEmptyCategoriesJob")
        CleanupEmptyCategoriesJob.perform_later(old_cat.id)
      end
    end
    category&.increment!(:usage_count)
  end
end
