module JsonWebToken
  SECRET_KEY = Rails.application.secret_key_base

  # Signs a payload (e.g. { id:, type: }) into a JWT, stamping an expiry claim onto it.
  def self.encode(payload, expiry = 24.hours.from_now)
    payload[:exp] = expiry.to_i
    JWT.encode(payload, SECRET_KEY, "HS256")
  end

  # Verifies and decodes a JWT, returning its claims as a hash or nil if invalid/expired.
  def self.decode(token)
    return nil if token.blank?
    decoded = JWT.decode(token, SECRET_KEY, true, algorithm: "HS256")[0]
    HashWithIndifferentAccess.new(decoded)
  rescue JWT::ExpiredSignature
    Rails.logger.warn("[JWT] Token expired")
    nil
  rescue JWT::DecodeError => e
    # Catches malformed/tampered tokens; must come after the more specific
    # ExpiredSignature rescue since that's a subclass of DecodeError.
    Rails.logger.warn("[JWT] Token decode failed: #{e.class}")
    nil
  end
end
