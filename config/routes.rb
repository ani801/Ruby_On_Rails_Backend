Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check

  namespace :api do
    namespace :v1 do

      # Public — products and categories (no auth)
      resources :products,   only: [:index, :show]
      resources :categories, only: [:index, :show]

      # Buyer auth + protected routes
      namespace :buyer do
        post   "auth/register",      to: "auth#register"
        post   "auth/login",         to: "auth#login"
        delete "auth/logout",        to: "auth#logout"
        get    "auth/verify",        to: "auth#verify"
        post   "auth/resend_verify", to: "auth#resend_verify"
        patch  "auth/push_token",    to: "auth#update_push_token"

        resource  :cart,                only: [:show]
        resources :cart_items,          only: [:create, :update, :destroy]
        resources :orders,              only: [:index, :show, :create]
        resources :stock_notifications, only: [:create, :destroy]
      end

      # Seller auth + protected routes
      namespace :seller do
        post   "auth/register",        to: "auth#register"
        post   "auth/verify_otp",      to: "auth#verify_otp"
        post   "auth/resend_otp",      to: "auth#resend_otp"
        post   "auth/login",           to: "auth#login"
        delete "auth/logout",          to: "auth#logout"
        post   "auth/forgot_password", to: "auth#forgot_password"
        post   "auth/reset_password",  to: "auth#reset_password"

        # suggestions MUST be before :id routes
        get "categories/suggestions", to: "categories#suggestions"
        resources :categories, only: [:index, :show, :create, :destroy]
        resources :products,   only: [:create, :update, :destroy]
      end

    end
  end
end
