# Queued from Product callbacks whenever a category's usage_count drops to zero
# (see Product#decrement_category_usage_count / #sync_category_usage_count_on_change).
class CleanupEmptyCategoriesJob < ApplicationJob
  queue_as :default

  # Deletes the category if it's still empty by the time the job runs.
  def perform(category_id)
    category = Category.find_by(id: category_id)
    unless category
      Rails.logger.warn("[CleanupEmptyCategoriesJob] Category##{category_id} no longer exists, skipping")
      return
    end

    # Re-check usage_count here rather than trusting the caller — another product may have
    # been filed under this category between the callback firing and this job actually running.
    if category.usage_count == 0
      Rails.logger.info("[CleanupEmptyCategoriesJob] Deleting empty category##{category.id} '#{category.name}'")
      category.destroy
    else
      Rails.logger.info("[CleanupEmptyCategoriesJob] Category##{category.id} no longer empty (usage_count=#{category.usage_count}), skipping")
    end
  end
end
