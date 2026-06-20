# A pending seller signup awaiting OTP confirmation. No Seller row exists until verify_otp
# succeeds (see Seller::AuthController#verify_otp) — this table is the holding area until then.
class TemporaryRegistration < ApplicationRecord
  validates :name,           presence: true
  validates :email,          presence: true, uniqueness: true
  validates :role,           inclusion: { in: %w[seller] }
  validates :otp_code,       presence: true
  validates :otp_expires_at, presence: true
  validates :attempt_count,  numericality: { greater_than_or_equal_to: 0 }

  # True once the OTP's 10-minute validity window has passed.
  def expired?
    otp_expires_at < Time.current
  end

  # True after 5 wrong OTP guesses — registration must be discarded and restarted at this point.
  def max_attempts_reached?
    attempt_count >= 5
  end

  # Enforces a 60-second cooldown between OTP resend requests to deter abuse.
  def resend_allowed?
    last_sent_at < 60.seconds.ago
  end
end
