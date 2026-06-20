# Scheduled daily (see config/schedule.yml) to purge seller signups whose OTP expired
# without ever being verified, keeping the temporary_registrations table from growing unbounded.
class CleanupExpiredRegistrationsJob < ApplicationJob
  queue_as :default

  # Deletes every TemporaryRegistration whose OTP window has already passed.
  def perform
    expired = TemporaryRegistration.where("otp_expires_at < ?", Time.current)
    count = expired.count
    expired.destroy_all
    Rails.logger.info("[CleanupExpiredRegistrationsJob] Deleted #{count} expired registration(s)")
  end
end
