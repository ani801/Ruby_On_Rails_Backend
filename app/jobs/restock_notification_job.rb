# Queued from Product#notify_buyers_if_restocked whenever a product's inventory goes from
# 0 to positive — notifies every buyer who subscribed via StockNotification.
class RestockNotificationJob < ApplicationJob
  queue_as :default

  # Emails (and pushes, if a device token is on file) every unnotified subscriber for this product.
  def perform(product_id)
    product = Product.find_by(id: product_id)
    unless product
      Rails.logger.warn("[RestockNotificationJob] Product##{product_id} no longer exists, skipping")
      return
    end

    notifications = StockNotification.where(product_id: product_id, notified_at: nil)
                                     .includes(:buyer)

    Rails.logger.info("[RestockNotificationJob] Notifying #{notifications.size} buyer(s) about product##{product.id} '#{product.name}'")

    notifications.each do |notification|
      buyer = notification.buyer

      begin
        BuyerMailer.restock_notification(buyer, product).deliver_later

        if buyer.push_token.present?
          PushNotificationService.notify(
            buyer.push_token,
            "#{product.name} is back in stock!",
            "Tap to view the product."
          )
        end

        # Marking notified_at only after a successful send means a failed notification
        # will be retried on someone else's restock event rather than being silently dropped.
        notification.update!(notified_at: Time.current)
      rescue StandardError => e
        # Caught per-buyer so one bad email/push doesn't abort the loop and leave
        # every later buyer in this batch unnotified.
        Rails.logger.error("[RestockNotificationJob] Failed to notify buyer##{buyer.id} about product##{product.id}: #{e.class} #{e.message}")
      end
    end
  end
end
