# Wraps Firebase Cloud Messaging so callers don't need to know the FCM gem's API directly.
class PushNotificationService
  # Sends a push notification to a single device token via FCM, no-op if FCM credentials
  # aren't configured (e.g. in development) and never raises on delivery failure.
  def self.notify(push_token, title, body)
    key = Rails.application.credentials.fcm_server_key
    unless key.present?
      Rails.logger.warn("[PushNotificationService] FCM credentials missing, skipping push notification: '#{title}'")
      return
    end

    begin
      fcm = FCM.new(key)
      fcm.send_notification_v1({
        token: push_token,
        notification: { title: title, body: body }
      })
      Rails.logger.info("[PushNotificationService] Push notification sent: '#{title}'")
    rescue StandardError => e
      # Swallowed deliberately — a push failure (e.g. stale device token, FCM outage)
      # shouldn't block the caller's other work (like sending the matching email).
      Rails.logger.error("[PushNotificationService] Failed to send push notification '#{title}': #{e.class} #{e.message}")
    end
  end
end
