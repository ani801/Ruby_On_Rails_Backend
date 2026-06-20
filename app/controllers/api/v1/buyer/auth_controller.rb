module Api
  module V1
    module Buyer
      class AuthController < ApplicationController
        before_action :authenticate_buyer!, only: [:logout, :update_push_token]

        # Creates an unverified Buyer immediately, then emails a verification link.
        # Unlike sellers, buyers exist in the DB before verification — `verified` just gates checkout.
        def register
          buyer = ::Buyer.new(
            name:     params[:name],
            email:    params[:email]&.downcase&.strip,
            password: params[:password]
          )

          unless buyer.save
            Rails.logger.warn("[Buyer::Auth#register] Validation failed for email=#{params[:email]&.downcase&.strip}: #{buyer.errors.full_messages.join(', ')}")
            return render json: { errors: buyer.errors.full_messages }, status: :unprocessable_entity
          end

          token = SecureRandom.urlsafe_base64(32)
          buyer.update!(
            verification_token: token,
            token_expires_at:   24.hours.from_now
          )

          BuyerMailer.verification_email(buyer).deliver_later
          Rails.logger.info("[Buyer::Auth#register] Buyer##{buyer.id} registered, verification email sent")

          render json: { message: "Registration successful. Please check your email to verify your account." },
                 status: :created
        end

        # Authenticates an existing buyer by email/password and issues a JWT.
        # Note: login succeeds even if unverified — verification only gates cart/order endpoints.
        def login
          buyer = ::Buyer.find_by(email: params[:email]&.downcase&.strip)

          if buyer&.authenticate(params[:password])
            token = JsonWebToken.encode({ id: buyer.id, type: "buyer" })
            Rails.logger.info("[Buyer::Auth#login] Buyer##{buyer.id} logged in")
            render json: {
              token: token,
              buyer: { id: buyer.id, name: buyer.name, email: buyer.email, verified: buyer.verified }
            }
          else
            Rails.logger.warn("[Buyer::Auth#login] Failed login attempt for email=#{params[:email]&.downcase&.strip}")
            render json: { error: "Invalid email or password" }, status: :unauthorized
          end
        end

        # Stateless logout — JWTs aren't server-tracked, so this just acknowledges the request.
        def logout
          Rails.logger.info("[Buyer::Auth#logout] Buyer##{@current_buyer.id} logged out")
          render json: { message: "Logged out successfully" }
        end

        # Consumes a verification token (from the emailed link) to mark the buyer as verified.
        def verify
          buyer = ::Buyer.find_by(verification_token: params[:token])

          unless buyer
            Rails.logger.warn("[Buyer::Auth#verify] Invalid verification token presented")
            return render json: { error: "Invalid verification link" }, status: :unprocessable_entity
          end

          if buyer.token_expires_at < Time.current
            Rails.logger.warn("[Buyer::Auth#verify] Expired verification token for buyer##{buyer.id}")
            return render json: { error: "Verification link expired. Please request a new one." },
                          status: :unprocessable_entity
          end

          # Clearing the token after use prevents it from being replayed.
          buyer.update!(
            verified:           true,
            verification_token: nil,
            token_expires_at:   nil
          )

          Rails.logger.info("[Buyer::Auth#verify] Buyer##{buyer.id} verified")

          token = JsonWebToken.encode({ id: buyer.id, type: "buyer" })
          render json: {
            token: token,
            buyer: { id: buyer.id, name: buyer.name, email: buyer.email, verified: buyer.verified }
          }
        end

        # Re-sends a fresh verification email for a buyer who never confirmed their address.
        def resend_verify
          buyer = ::Buyer.find_by(email: params[:email]&.downcase&.strip)

          unless buyer
            Rails.logger.warn("[Buyer::Auth#resend_verify] No account for email=#{params[:email]&.downcase&.strip}")
            return render json: { error: "No account found with that email" }, status: :not_found
          end

          if buyer.verified
            Rails.logger.info("[Buyer::Auth#resend_verify] Buyer##{buyer.id} already verified, no email sent")
            return render json: { message: "Your email is already verified. Please log in." }
          end

          token = SecureRandom.urlsafe_base64(32)
          buyer.update!(
            verification_token: token,
            token_expires_at:   24.hours.from_now
          )

          BuyerMailer.verification_email(buyer).deliver_later
          Rails.logger.info("[Buyer::Auth#resend_verify] Verification email resent to buyer##{buyer.id}")

          render json: { message: "Verification email sent. Please check your inbox." }
        end

        # Stores the buyer's FCM device token so restock alerts can be pushed to their device.
        def update_push_token
          @current_buyer.update!(push_token: params[:push_token])
          Rails.logger.info("[Buyer::Auth#update_push_token] Push token updated for buyer##{@current_buyer.id}")
          render json: { message: "Push token saved" }
        end
      end
    end
  end
end
