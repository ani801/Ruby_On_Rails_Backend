class ApplicationController < ActionController::API
  include JsonWebToken

  private

  # Authenticates the request as a buyer via the Bearer JWT and sets @current_buyer, or renders 401.
  def authenticate_buyer!
    token = request.headers["Authorization"]&.split(" ")&.last
    decoded = JsonWebToken.decode(token)
    # Only accept tokens explicitly typed "buyer" so a seller token can't be reused here.
    @current_buyer = Buyer.find_by(id: decoded["id"]) if decoded&.dig("type") == "buyer"
    unless @current_buyer
      Rails.logger.warn("[Auth] Buyer auth failed for #{request.method} #{request.path}")
      render json: { error: "Unauthorized" }, status: :unauthorized
    end
  end

  # Authenticates the request as a seller via the Bearer JWT and sets @current_seller, or renders 401.
  def authenticate_seller!
    token = request.headers["Authorization"]&.split(" ")&.last
    decoded = JsonWebToken.decode(token)
    @current_seller = Seller.find_by(id: decoded["id"]) if decoded&.dig("type") == "seller"
    unless @current_seller
      Rails.logger.warn("[Auth] Seller auth failed for #{request.method} #{request.path}")
      render json: { error: "Unauthorized" }, status: :unauthorized
    end
  end

  # Authenticates the buyer, then additionally blocks unverified accounts with a 403.
  def require_verified_buyer!
    authenticate_buyer!
    return if performed?
    if !@current_buyer.verified
      Rails.logger.warn("[Auth] Unverified buyer##{@current_buyer.id} blocked from #{request.method} #{request.path}")
      render json: { error: "Email not verified. Please verify your email before proceeding." },
             status: :forbidden
    end
  end

  # Sellers have no "verified" flag — existence in the sellers table already implies
  # OTP verification happened (see Seller::AuthController#verify_otp), so this is just an alias.
  def require_verified_seller!
    authenticate_seller!
  end
end
