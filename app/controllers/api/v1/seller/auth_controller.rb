module Api
  module V1
    module Seller
      class AuthController < ApplicationController
        # Starts seller signup: validates input, stores a pending TemporaryRegistration
        # with a 6-digit OTP, and emails the code. No Seller row is created yet.
        def register
          unless params[:email].to_s.match?(URI::MailTo::EMAIL_REGEXP)
            Rails.logger.warn("[Seller::Auth#register] Rejected: invalid email format")
            return render json: { error: "Email is invalid" }, status: :unprocessable_entity
          end

          if params[:password].blank? || params[:password].length < 6
            Rails.logger.warn("[Seller::Auth#register] Rejected: password too short")
            return render json: { error: "Password must be at least 6 characters" }, status: :unprocessable_entity
          end

          email = params[:email].downcase.strip

          if ::Seller.exists?(email: email)
            Rails.logger.warn("[Seller::Auth#register] Rejected: email=#{email} already registered")
            return render json: { error: "Email already registered" }, status: :unprocessable_entity
          end

          if TemporaryRegistration.exists?(email: email)
            Rails.logger.warn("[Seller::Auth#register] Rejected: email=#{email} has a pending registration")
            return render json: { error: "Verification code already sent. Check your inbox or resend." },
                          status: :unprocessable_entity
          end

          otp = rand(100000..999999).to_s

          # Password is hashed here (not via has_secure_password) because no Seller record
          # exists yet — the digest is carried over verbatim when the Seller is created in verify_otp.
          TemporaryRegistration.create!(
            name:            params[:name],
            email:           email,
            password_digest: BCrypt::Password.create(params[:password]),
            role:            "seller",
            otp_code:        otp,
            otp_expires_at:  10.minutes.from_now,
            attempt_count:   0,
            last_sent_at:    Time.current
          )

          SellerMailer.otp_email(email, otp).deliver_later
          Rails.logger.info("[Seller::Auth#register] OTP issued to email=#{email}")

          render json: { message: "Verification code sent to #{email}", expires_in_seconds: 600 }
        end

        # Confirms the OTP and, only on success, promotes the TemporaryRegistration into a real Seller.
        def verify_otp
          email = params[:email]&.downcase&.strip
          temp  = TemporaryRegistration.find_by(email: email, role: "seller")

          unless temp
            Rails.logger.warn("[Seller::Auth#verify_otp] No pending registration for email=#{email}")
            return render json: { error: "No pending registration found" }, status: :not_found
          end

          if temp.expired?
            Rails.logger.warn("[Seller::Auth#verify_otp] Expired code for email=#{email}")
            return render json: { error: "Code expired. Request a new one." }, status: :unprocessable_entity
          end

          if temp.max_attempts_reached?
            Rails.logger.warn("[Seller::Auth#verify_otp] Max attempts reached for email=#{email}, registration discarded")
            # Too many wrong guesses: discard the registration entirely rather than
            # leaving it around for further brute-force attempts.
            temp.destroy
            return render json: { error: "Too many failed attempts. Please register again." },
                          status: :unprocessable_entity
          end

          unless temp.otp_code == params[:otp].to_s
            temp.increment!(:attempt_count)
            remaining = 5 - temp.attempt_count
            Rails.logger.warn("[Seller::Auth#verify_otp] Invalid code for email=#{email}, #{remaining} attempt(s) remaining")
            return render json: { error: "Invalid code. #{remaining} attempts remaining." },
                          status: :unprocessable_entity
          end

          # Transaction ensures the Seller is only ever created together with the
          # TemporaryRegistration's removal — never both halves separately.
          ActiveRecord::Base.transaction do
            seller = ::Seller.create!(
              name:            temp.name,
              email:           temp.email,
              password_digest: temp.password_digest
            )
            temp.destroy
            token = JsonWebToken.encode({ id: seller.id, type: "seller" })
            Rails.logger.info("[Seller::Auth#verify_otp] Seller##{seller.id} created from email=#{email}")
            render json: {
              token:  token,
              seller: { id: seller.id, name: seller.name, email: seller.email }
            }
          end
        end

        # Issues a fresh OTP for an existing pending registration, subject to a 60-second cooldown.
        def resend_otp
          email = params[:email]&.downcase&.strip
          temp  = TemporaryRegistration.find_by(email: email)

          unless temp
            Rails.logger.warn("[Seller::Auth#resend_otp] No pending registration for email=#{email}")
            return render json: { error: "No pending registration found" }, status: :not_found
          end

          unless temp.resend_allowed?
            seconds_remaining = (60 - (Time.current - temp.last_sent_at)).ceil
            Rails.logger.warn("[Seller::Auth#resend_otp] Throttled for email=#{email}, #{seconds_remaining}s remaining")
            return render json: { error: "Wait #{seconds_remaining} seconds before resending." },
                          status: :unprocessable_entity
          end

          new_otp = rand(100000..999999).to_s
          # Resending resets the attempt counter too, giving the user a clean slate of 5 tries.
          temp.update!(
            otp_code:      new_otp,
            otp_expires_at: 10.minutes.from_now,
            attempt_count:  0,
            last_sent_at:   Time.current
          )

          SellerMailer.otp_email(temp.email, new_otp).deliver_later
          Rails.logger.info("[Seller::Auth#resend_otp] New OTP issued to email=#{email}")

          render json: { message: "New code sent.", expires_in_seconds: 600 }
        end

        # Authenticates an existing seller by email/password and issues a JWT.
        def login
          seller = ::Seller.find_by(email: params[:email]&.downcase&.strip)

          if seller&.authenticate(params[:password])
            token = JsonWebToken.encode({ id: seller.id, type: "seller" })
            Rails.logger.info("[Seller::Auth#login] Seller##{seller.id} logged in")
            render json: {
              token:  token,
              seller: { id: seller.id, name: seller.name, email: seller.email }
            }
          else
            Rails.logger.warn("[Seller::Auth#login] Failed login attempt for email=#{params[:email]&.downcase&.strip}")
            render json: { error: "Invalid email or password" }, status: :unauthorized
          end
        end

        # Stateless logout — JWTs aren't server-tracked, so this just acknowledges the request.
        def logout
          Rails.logger.info("[Seller::Auth#logout] Logout requested")
          render json: { message: "Logged out successfully" }
        end

        # Issues a password-reset token and emails it, but never reveals whether the email exists.
        def forgot_password
          seller = ::Seller.find_by(email: params[:email]&.downcase&.strip)

          if seller
            seller.update!(
              password_reset_token:   SecureRandom.urlsafe_base64(32),
              reset_token_expires_at: 1.hour.from_now
            )
            SellerMailer.password_reset_email(seller).deliver_later
            Rails.logger.info("[Seller::Auth#forgot_password] Reset link issued to seller##{seller.id}")
          else
            Rails.logger.info("[Seller::Auth#forgot_password] Requested for unregistered email=#{params[:email]&.downcase&.strip}")
          end

          # Same response regardless of whether the seller exists, to avoid leaking
          # which emails are registered.
          render json: { message: "If that email is registered, a reset link has been sent." }
        end

        # Consumes a password-reset token to set a new password, then invalidates the token.
        def reset_password
          seller = ::Seller.find_by(password_reset_token: params[:token])

          unless seller
            Rails.logger.warn("[Seller::Auth#reset_password] Invalid reset token presented")
            return render json: { error: "Invalid or expired link" }, status: :unprocessable_entity
          end

          if seller.reset_token_expires_at < Time.current
            Rails.logger.warn("[Seller::Auth#reset_password] Expired reset token for seller##{seller.id}")
            return render json: { error: "Reset link expired" }, status: :unprocessable_entity
          end

          if params[:password].blank? || params[:password].length < 6
            Rails.logger.warn("[Seller::Auth#reset_password] Rejected: password too short for seller##{seller.id}")
            return render json: { error: "Password must be at least 6 characters" }, status: :unprocessable_entity
          end

          # Clearing the token after use prevents it from being replayed.
          seller.update!(
            password:               params[:password],
            password_reset_token:   nil,
            reset_token_expires_at: nil
          )

          Rails.logger.info("[Seller::Auth#reset_password] Password reset completed for seller##{seller.id}")

          render json: { message: "Password reset successfully. Please log in." }
        end
      end
    end
  end
end
