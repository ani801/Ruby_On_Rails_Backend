# Inventory Marketplace — Full Project Specification

---

## Table of Contents

1. [Project Overview](#1-project-overview)
2. [Tech Stack](#2-tech-stack)
3. [User Types](#3-user-types)
4. [Authentication, OTP Verification & Password Reset](#4-authentication-otp-verification--password-reset)
5. [Database Schema](#5-database-schema)
6. [Backend — Rails API](#6-backend--rails-api)
7. [Frontend — Angular](#7-frontend--angular)
8. [File & Folder Structure](#8-file--folder-structure)
9. [API Endpoints](#9-api-endpoints)
10. [Business Logic Rules](#10-business-logic-rules)
11. [Notification System](#11-notification-system)
12. [Image Upload](#12-image-upload)
13. [Gems & Packages](#13-gems--packages)
14. [Environment Variables](#14-environment-variables)
15. [Setup Instructions](#15-setup-instructions)

---

## 1. Project Overview

A multi-seller inventory marketplace where:

- **Guests** can browse all products and categories without any account
- **Buyers** can create a verified account, add products to cart, place orders, and set restock notifications
- **Sellers** can create a verified account, manage their own products and categories, and upload product images

This is a learning project. Keep all implementations simple and readable. Avoid over-engineering. Prefer clarity over cleverness.

---

## 2. Tech Stack

### Backend
- **Ruby on Rails 8.1** — API only mode (`--api` flag)
- **MySQL** — relational database (port and db name to be configured by developer)
- **Active Record** — ORM for database queries
- **Active Storage** — for product image uploads (local disk in development)
- **Action Mailer** — for sending verification and restock emails
- **Sidekiq + Redis** — background job processing for emails and push notifications
- **JWT (JSON Web Token)** — stateless authentication
- **bcrypt** — password hashing via `has_secure_password`

### Frontend
- **Angular 17** — UI framework (standalone components, no NgModules)
- **Angular CLI** — build tool and dev server (runs on port 4200)
- **Angular Router** — client-side routing with route guards
- **HttpClient** — built-in Angular HTTP client for API calls
- **Angular Services** — injectable services for auth state and API calls
- **RxJS** — reactive streams for handling async operations

### External Services
- **Firebase Cloud Messaging (FCM)** — push notifications to buyers
- **Action Mailer SMTP** — email delivery (developer configures their own SMTP in `.env`)

---

## 3. User Types

There are three types of users in this system. Each has a completely separate database table and authentication flow.

### Guest
- No account required
- Can browse all products and categories
- Can view single product detail
- Cannot add to cart, place orders, or set notifications

### Buyer
- Must register with name and email
- Must verify email before purchasing
- Can browse products (same as guest)
- After verification: can add to cart, place orders, set restock notifications
- Has a push token stored for browser push notifications via FCM

### Seller
- Must register with name, email and password
- Must verify email via OTP before account is created
- OTP is sent immediately on registration — account does not exist until OTP confirmed
- After OTP confirmed: account is created and JWT returned — can immediately manage products
- Cannot see or modify other sellers' products
- Each product belongs to the seller who created it

---

## 4. Authentication, OTP Verification & Password Reset

### JWT Strategy
- On login, Rails generates a JWT token containing `{ id, type }` where type is `"buyer"` or `"seller"`
- Token expires in 24 hours
- Angular stores the token in `localStorage`
- Every protected request sends `Authorization: Bearer <token>` header via an Angular HTTP Interceptor
- Rails decodes the token and finds the correct record from the correct table (`buyers` or `sellers`)

---

### Seller Registration — OTP Flow

Seller account is NOT created until email OTP is verified.
Registration data is stored temporarily until OTP is confirmed.

#### Step 1 — Seller Submits Registration Form
```
POST /api/v1/seller/auth/register
{ name, email, password }
```
Rails validates:
- Email format is valid
- Password minimum 6 characters
- Email does NOT already exist in `sellers` table → return 422 if taken
- Email does NOT already exist in `temporary_registrations` → return 422
  with message "Verification code already sent. Check your inbox or resend."

#### Step 2 — Rails Creates Temporary Record and Sends OTP
```ruby
otp = rand(100000..999999).to_s   # 6-digit code e.g. "847291"

TemporaryRegistration.create!(
  name:            params[:name],
  email:           params[:email].downcase,
  password_digest: BCrypt::Password.create(params[:password]),
  role:            "seller",
  otp_code:        otp,
  otp_expires_at:  10.minutes.from_now,
  attempt_count:   0,
  last_sent_at:    Time.current
)

SellerMailer.otp_email(email, otp).deliver_later
```

Response to Angular:
```json
{ "message": "Verification code sent to john@test.com", "expires_in_seconds": 600 }
```
Angular stores email in `sessionStorage`, navigates to OTP screen, starts 10-minute countdown.

#### Step 3 — Seller Submits OTP
```
POST /api/v1/seller/auth/verify_otp
{ email, otp }
```

Rails checks in order:
1. `TemporaryRegistration` exists for this email and role "seller" → 404 if not found
2. `otp_expires_at > Time.current` → 422 "Code expired. Request a new one." if expired
3. `attempt_count < 5` → if >= 5, destroy temp record and return 422
   "Too many failed attempts. Please register again."
4. `otp_code == params[:otp]` → if wrong, increment `attempt_count`, return 422
   "Invalid code. X attempts remaining." where X = 5 - attempt_count

All checks passed → create seller account:
```ruby
ActiveRecord::Base.transaction do
  seller = Seller.create!(
    name:            temp.name,
    email:           temp.email,
    password_digest: temp.password_digest
  )
  temp.destroy
  token = JsonWebToken.encode({ id: seller.id, type: "seller" })
  render json: { token: token, seller: { id: seller.id, name: seller.name, email: seller.email } }
end
```

#### Step 4 — Resend OTP
```
POST /api/v1/seller/auth/resend_otp
{ email }
```
Rails checks:
- `TemporaryRegistration` exists for this email → 404 if not
- `last_sent_at` was more than 60 seconds ago → 422 "Wait X seconds before resending" if too soon

If allowed:
```ruby
temp.update!(
  otp_code:       rand(100000..999999).to_s,
  otp_expires_at: 10.minutes.from_now,
  attempt_count:  0,
  last_sent_at:   Time.current
)
SellerMailer.otp_email(temp.email, temp.otp_code).deliver_later
```
Response: `{ "message": "New code sent.", "expires_in_seconds": 600 }`

---

### Buyer Registration — Simple Verified Flow

Buyers do NOT use OTP. They register directly and get a `verified: false` account.
Buyer must verify email via a link before purchasing. This keeps buyer registration
frictionless since purchasing requires additional trust step anyway.

```
POST /api/v1/buyer/auth/register
{ name, email, password }
        ↓
Buyer account created (verified: false)
        ↓
Verification email sent with link:
http://localhost:4200/buyer/verify?token=<token>
        ↓
Buyer clicks link → verified: true → can now purchase
```

---

### Seller Forgot Password Flow

Only available for sellers. Buyers do not have this feature in this version.

#### Step 1 — Request Reset
```
POST /api/v1/seller/auth/forgot_password
{ email }
```
Rails always returns the same response regardless of whether email exists:
```json
{ "message": "If that email is registered, a reset link has been sent." }
```
This prevents email enumeration attacks.

If seller found:
```ruby
seller.update!(
  password_reset_token:    SecureRandom.urlsafe_base64(32),
  reset_token_expires_at:  1.hour.from_now
)
SellerMailer.password_reset_email(seller).deliver_later
```

Email contains link: `http://localhost:4200/seller/reset-password?token=<token>`

#### Step 2 — Submit New Password
```
POST /api/v1/seller/auth/reset_password
{ token, password }
```
Rails checks:
1. Seller found by `password_reset_token` → 422 "Invalid or expired link" if not found
2. `reset_token_expires_at > Time.current` → 422 "Reset link expired" if expired
3. Password minimum 6 characters

If all pass:
```ruby
seller.update!(
  password:               params[:password],
  password_reset_token:   nil,
  reset_token_expires_at: nil
)
render json: { message: "Password reset successfully. Please log in." }
```

---

### `application_controller.rb` helpers
- `authenticate_buyer!` — decodes token, finds buyer, sets `@current_buyer`. Returns 401 if invalid.
- `authenticate_seller!` — decodes token, finds seller, sets `@current_seller`. Returns 401 if invalid.
- `require_verified_buyer!` — calls `authenticate_buyer!` then checks `@current_buyer.verified`. Returns 403 if not verified.
- `require_verified_seller!` — calls `authenticate_seller!` only. No verified check needed — sellers only exist in the DB after OTP is confirmed.

---

### Middleware — `json_web_token.rb`
Located at `app/middleware/json_web_token.rb`. Provides two class methods:
- `JsonWebToken.encode(payload)` — encodes a hash into a JWT string, sets expiry to 24 hours
- `JsonWebToken.decode(token)` — decodes and verifies a JWT string, returns nil on failure or expiry

---

## 5. Database Schema

### `sellers` table
```
id                       bigint, primary key
name                     string, null: false
email                    string, null: false, unique index
password_digest          string, null: false
password_reset_token     string, default: nil
reset_token_expires_at   datetime, default: nil
created_at               datetime, null: false
updated_at               datetime, null: false
```
Sellers do NOT have a `verified` column — account only exists after OTP
is confirmed. No unverified seller records ever enter this table.
`password_reset_token` and `reset_token_expires_at` are null by default
and only populated during a forgot password flow.

### `buyers` table
```
id                  bigint, primary key
name                string, null: false
email               string, null: false, unique index
password_digest     string, null: false
verified            boolean, default: false
verification_token  string
token_expires_at    datetime
push_token          string
created_at          datetime, null: false
updated_at          datetime, null: false
```
Buyers use link-based email verification (not OTP). Account is created
immediately on register with `verified: false`. Buyer must click the
link in their email before they can purchase.

### `temporary_registrations` table
```
id                  bigint, primary key
name                string, null: false
email               string, null: false, unique index
password_digest     string, null: false
role                string, null: false      # "seller" only for now
otp_code            string, null: false      # 6-digit code e.g. "847291"
otp_expires_at      datetime, null: false    # 10 minutes from creation
attempt_count       integer, default: 0      # max 5 wrong attempts
last_sent_at        datetime, null: false    # used for 60s resend cooldown
created_at          datetime, null: false
updated_at          datetime, null: false
```
Holds pending seller registrations until OTP is confirmed. Records are
destroyed immediately after successful verification. Expired records
(otp_expires_at < now) are cleaned up daily by
`CleanupExpiredRegistrationsJob`.

### `categories` table
```
id                  bigint, primary key
name                string, null: false, unique index (case insensitive)
creator_id          bigint, foreign key → sellers.id
usage_count         integer, default: 0, null: false
created_at          datetime, null: false
updated_at          datetime, null: false
```
Categories are global and shared across all sellers. `creator_id` tracks
who first created the category but does NOT imply ownership. Any verified
seller can use any existing category. A category is auto-deleted when
`usage_count` drops to zero (no products reference it anymore).

### `products` table
```
id                  bigint, primary key
name                string, null: false
description         text
price               decimal, precision: 10, scale: 2, default: 0
inventory_count     integer, default: 0
category_id         bigint, foreign key → categories.id, index
seller_id           bigint, foreign key → sellers.id, index
created_at          datetime, null: false
updated_at          datetime, null: false
```

### `carts` table
```
id                  bigint, primary key
buyer_id            bigint, foreign key → buyers.id, unique index
created_at          datetime, null: false
updated_at          datetime, null: false
```
One cart per buyer. Created automatically when buyer adds first item.

### `cart_items` table
```
id                  bigint, primary key
cart_id             bigint, foreign key → carts.id, index
product_id          bigint, foreign key → products.id, index
quantity            integer, null: false, default: 1
created_at          datetime, null: false
updated_at          datetime, null: false
```
Unique index on `[cart_id, product_id]` — no duplicate products in same cart.

### `orders` table
```
id                  bigint, primary key
buyer_id            bigint, foreign key → buyers.id, index
status              string, default: "pending"   # pending, confirmed, cancelled
total_price         decimal, precision: 10, scale: 2
created_at          datetime, null: false
updated_at          datetime, null: false
```

### `order_items` table
```
id                  bigint, primary key
order_id            bigint, foreign key → orders.id, index
product_id          bigint, foreign key → products.id
quantity            integer, null: false
unit_price          decimal, precision: 10, scale: 2, null: false
created_at          datetime, null: false
updated_at          datetime, null: false
```
`unit_price` is a snapshot of `product.price` at the time of purchase. Never read from `products.price` for order history.

### `stock_notifications` table
```
id                  bigint, primary key
buyer_id            bigint, foreign key → buyers.id, index
product_id          bigint, foreign key → products.id, index
notified_at         datetime, default: nil
created_at          datetime, null: false
updated_at          datetime, null: false
```
Unique index on `[buyer_id, product_id]` — one notification request per buyer per product.

### Active Storage tables (auto-generated by Rails)
- `active_storage_blobs`
- `active_storage_attachments`
- `active_storage_variant_records`

---

## 6. Backend — Rails API

### Models

#### `Seller`
```ruby
has_secure_password
has_many :products, dependent: :destroy
has_many :created_categories, class_name: "Category",
         foreign_key: "creator_id", dependent: :nullify
validates :name, presence: true
validates :email, presence: true, uniqueness: { case_sensitive: false },
                  format: { with: URI::MailTo::EMAIL_REGEXP }
validates :password, length: { minimum: 6 }, if: -> { new_record? || password.present? }
# No verified column — sellers only exist in this table after OTP confirmed
```

#### `TemporaryRegistration`
```ruby
validates :name,          presence: true
validates :email,         presence: true, uniqueness: true
validates :role,          inclusion: { in: %w[seller] }
validates :otp_code,      presence: true
validates :otp_expires_at, presence: true
validates :attempt_count, numericality: { greater_than_or_equal_to: 0 }

def expired?
  otp_expires_at < Time.current
end

def max_attempts_reached?
  attempt_count >= 5
end

def resend_allowed?
  last_sent_at < 60.seconds.ago
end
```

#### `Buyer`
```ruby
has_secure_password
has_one :cart, dependent: :destroy
has_many :orders, dependent: :destroy
has_many :stock_notifications, dependent: :destroy
validates :name, presence: true
validates :email, presence: true, uniqueness: { case_sensitive: false },
                  format: { with: URI::MailTo::EMAIL_REGEXP }
validates :password, length: { minimum: 6 }, if: -> { new_record? || password.present? }
```

#### `Category`
```ruby
belongs_to :creator, class_name: "Seller", foreign_key: "creator_id", optional: true
has_many :products, dependent: :nullify

validates :name, presence: true, uniqueness: { case_sensitive: false }

before_validation :normalize_name

private

def normalize_name
  return unless name.present?
  # Step 1 — strip whitespace, downcase, capitalize first letter
  normalized = name.strip.downcase.capitalize
  # Step 2 — ensure plural using Rails inflector
  self.name = normalized.pluralize
  # Examples:
  # "electronics" → "Electronics"
  # "PHONE"       → "Phones"
  # "watch"       → "Watches"
  # "battery"     → "Batteries"
end
```

#### `Product`
```ruby
belongs_to :category, optional: true
belongs_to :seller
has_one_attached :image
has_many :cart_items, dependent: :destroy
has_many :order_items, dependent: :nullify
has_many :stock_notifications, dependent: :destroy
validates :name, presence: true
validates :price, numericality: { greater_than_or_equal_to: 0 }
validates :inventory_count, numericality: { greater_than_or_equal_to: 0 }
after_save    :notify_buyers_if_restocked, if: :saved_change_to_inventory_count?
after_create  :increment_category_usage_count
after_destroy :decrement_category_usage_count
after_update  :sync_category_usage_count_on_change

def in_stock?
  inventory_count > 0
end

private

def notify_buyers_if_restocked
  if inventory_count > 0 && inventory_count_before_last_save == 0
    RestockNotificationJob.perform_later(id)
  end
end

def increment_category_usage_count
  category&.increment!(:usage_count)
end

def decrement_category_usage_count
  cat = category || Category.find_by(id: category_id_before_last_save)
  return unless cat
  cat.decrement!(:usage_count)
  # Auto-delete category when no products reference it anymore
  CleanupEmptyCategoriesJob.perform_later(cat.id) if cat.usage_count <= 0
end

def sync_category_usage_count_on_change
  return unless saved_change_to_category_id?
  old_cat = Category.find_by(id: category_id_before_last_save)
  if old_cat
    old_cat.decrement!(:usage_count)
    CleanupEmptyCategoriesJob.perform_later(old_cat.id) if old_cat.usage_count <= 0
  end
  category&.increment!(:usage_count)
end
```

#### `Cart`
```ruby
belongs_to :buyer
has_many :cart_items, dependent: :destroy
has_many :products, through: :cart_items
```

#### `CartItem`
```ruby
belongs_to :cart
belongs_to :product
validates :quantity, numericality: { greater_than: 0 }
validate :quantity_does_not_exceed_stock

private

def quantity_does_not_exceed_stock
  if quantity > product.inventory_count
    errors.add(:quantity, "only #{product.inventory_count} items available in stock")
  end
end
```

#### `Order`
```ruby
belongs_to :buyer
has_many :order_items, dependent: :destroy
validates :status, inclusion: { in: %w[pending confirmed cancelled] }
```

#### `OrderItem`
```ruby
belongs_to :order
belongs_to :product
validates :quantity, numericality: { greater_than: 0 }
validates :unit_price, numericality: { greater_than_or_equal_to: 0 }
```

#### `StockNotification`
```ruby
belongs_to :buyer
belongs_to :product
validates :buyer_id, uniqueness: { scope: :product_id,
          message: "already subscribed to this product" }
```

---

### Controllers

#### `application_controller.rb`
```
ActionController::API
include JsonWebToken

authenticate_buyer!        — decodes token, finds buyer, sets @current_buyer. Returns 401 if invalid.
authenticate_seller!       — decodes token, finds seller, sets @current_seller. Returns 401 if invalid.
require_verified_buyer!    — calls authenticate_buyer! then checks @current_buyer.verified == true.
                             Returns 403 if buyer has not clicked verification link yet.
require_verified_seller!   — calls authenticate_seller! only (no verified check needed —
                             sellers only exist in DB after OTP confirmed, so any valid
                             seller token means account is already verified)
```

#### `api/v1/buyer/auth_controller.rb`
```
POST   register          — create buyer (verified: false), send verification
                           link email, return success message
POST   login             — authenticate, return JWT token
DELETE logout            — return success (client deletes token)
GET    verify            — find buyer by token, check expiry,
                           set verified: true, clear token, return JWT
POST   resend_verify     — find buyer by email, generate new token,
                           send new verification email
PATCH  push_token        — save FCM push token to buyer record
```

#### `api/v1/seller/auth_controller.rb`
```
POST   register          — validate input, create TemporaryRegistration,
                           send OTP email, return expires_in_seconds: 600
POST   verify_otp        — check temp record, expiry, attempt limit, OTP match
                           on success: create Seller, destroy temp, return JWT
POST   resend_otp        — check 60s cooldown, generate new OTP, reset attempts
POST   login             — authenticate against sellers table, return JWT
DELETE logout            — return success (client deletes token)
POST   forgot_password   — find seller by email, store reset token (1hr expiry),
                           send reset email, always return same success message
POST   reset_password    — find seller by reset token, check expiry,
                           update password, clear reset token fields
```

#### `api/v1/products_controller.rb` (public)
```
GET    index   — list all products with filters (see filtering section)
GET    show    — single product detail with seller and category info
               — include image_url, category name, seller name in response
```

#### `api/v1/categories_controller.rb` (public)
```
GET    index   — list all global categories
GET    show    — single category with its products
```

#### `api/v1/seller/products_controller.rb` (seller only)
```
before_action :require_verified_seller!
before_action :set_product, only: [:update, :destroy]
before_action :authorize_seller!, only: [:update, :destroy]

POST   create   — create product belonging to @current_seller
PATCH  update   — update own product only
DELETE destroy  — delete own product only
```

#### `api/v1/seller/categories_controller.rb` (seller only)
```
before_action :require_verified_seller!

GET    index       — list ALL global categories (any seller can browse)
GET    show        — single category with its products
GET    suggestions — search suggestions: GET ?q=elec → returns top 5 matches
                     ranked by usage_count desc
                     uses starts-with match first, then contains match
                     minimum 2 characters required
POST   create      — find_or_create_by normalized name
                     if found: return existing category
                     if not found: create with creator_id = @current_seller.id
DELETE destroy     — only allowed if category.usage_count == 0
                     returns 422 if other products still use it
```

#### `api/v1/buyer/carts_controller.rb` (verified buyer only)
```
before_action :require_verified_buyer!

GET    show    — return current buyer's cart with items and product details
```

#### `api/v1/buyer/cart_items_controller.rb` (verified buyer only)
```
before_action :require_verified_buyer!

POST   create   — add item to cart (create cart if not exists)
                  if product already in cart, increase quantity
PATCH  update   — update quantity of a cart item
DELETE destroy  — remove item from cart
```

#### `api/v1/buyer/orders_controller.rb` (verified buyer only)
```
before_action :require_verified_buyer!

GET    index   — list own orders
GET    show    — single order with order items
POST   create  — place order from cart (see order placement logic)
```

#### `api/v1/buyer/stock_notifications_controller.rb` (verified buyer only)
```
before_action :require_verified_buyer!

POST   create   — subscribe to restock notification for a product
DELETE destroy  — unsubscribe from notification
```

---

### Product Filtering — `index` action

Accept the following query parameters:

| Param | Type | Behaviour |
|-------|------|-----------|
| `category_id` | integer | Filter by category |
| `seller_id` | integer | Filter by seller |
| `min_price` | decimal | Price >= value |
| `max_price` | decimal | Price <= value |
| `in_stock` | boolean | inventory_count > 0 only |
| `sort` | string | `price_asc`, `price_desc`, `name_asc`, `name_desc`. Default: `created_at desc` |

---

### Routes — `config/routes.rb`

```ruby
Rails.application.routes.draw do
  namespace :api do
    namespace :v1 do

      # Public — products and categories (no auth)
      resources :products, only: [:index, :show]
      resources :categories, only: [:index, :show]

      # Buyer auth
      namespace :buyer do
        post   "auth/register",      to: "auth#register"
        post   "auth/login",         to: "auth#login"
        delete "auth/logout",        to: "auth#logout"
        get    "auth/verify",        to: "auth#verify"
        post   "auth/resend_verify", to: "auth#resend_verify"
        patch  "auth/push_token",    to: "auth#update_push_token"

        resource  :cart,              only: [:show]
        resources :cart_items,        only: [:create, :update, :destroy]
        resources :orders,            only: [:index, :show, :create]
        resources :stock_notifications, only: [:create, :destroy]
      end

      # Seller auth
      namespace :seller do
        post   "auth/register",         to: "auth#register"
        post   "auth/verify_otp",       to: "auth#verify_otp"
        post   "auth/resend_otp",       to: "auth#resend_otp"
        post   "auth/login",            to: "auth#login"
        delete "auth/logout",           to: "auth#logout"
        post   "auth/forgot_password",  to: "auth#forgot_password"
        post   "auth/reset_password",   to: "auth#reset_password"

        # suggestions must be defined BEFORE :id routes
        get "categories/suggestions", to: "categories#suggestions"
        resources :categories, only: [:index, :show, :create, :destroy]
        resources :products,   only: [:create, :update, :destroy]
      end

    end
  end
end
```

---

### Order Placement Logic

When `POST /api/v1/buyer/orders` is called:

1. Find buyer's cart. Return 422 if cart is empty.
2. For each cart item, check `quantity <= product.inventory_count`. Return 422 with errors if any item is out of stock.
3. Calculate `total_price` = sum of `(cart_item.quantity * product.price)` for all items.
4. Create `Order` with `status: "pending"` and `total_price`.
5. For each cart item, create an `OrderItem` with `unit_price: product.price` (snapshot).
6. Decrease each `product.inventory_count` by the ordered quantity.
7. Destroy all cart items (clear the cart).
8. Return the created order with order items.

All steps run inside a database transaction. If any step fails, everything rolls back.

---

### Mailers

#### `BuyerMailer`
- `verification_email(buyer)` — sends link to verify email
  Link: `http://localhost:4200/buyer/verify?token=<token>`
- `restock_notification(buyer, product)` — notifies buyer that a product is back in stock

#### `SellerMailer`
- `otp_email(email, otp)` — sends 6-digit OTP code for registration verification
  Subject: "Your verification code"
  Body: "Your code is: 847291. Expires in 10 minutes."
- `password_reset_email(seller)` — sends password reset link
  Link: `http://localhost:4200/seller/reset-password?token=<token>`
  Subject: "Reset your password"

---

### Background Jobs

#### `RestockNotificationJob`
Located at `app/jobs/restock_notification_job.rb`.

```
perform(product_id):
  find product
  find all StockNotification records where product_id = product_id and notified_at is nil
  for each notification:
    send BuyerMailer.restock_notification(buyer, product)
    if buyer.push_token present:
      call PushNotificationService.send(buyer.push_token, title, body)
    update notification.notified_at = Time.current
```

#### `CleanupExpiredRegistrationsJob`
Located at `app/jobs/cleanup_expired_registrations_job.rb`.

```
perform:
  destroy all TemporaryRegistration records where otp_expires_at < Time.current
```

Schedule to run once daily via Sidekiq-cron. Prevents
`temporary_registrations` table from growing indefinitely with
abandoned registrations.

#### `CleanupEmptyCategoriesJob`
Located at `app/jobs/cleanup_empty_categories_job.rb`.

```
perform(category_id):
  find category — return if not found (already deleted)
  re-check category.usage_count
  if usage_count == 0:
    destroy category
  else:
    do nothing (products were re-assigned before job ran)
```

This job is always enqueued rather than destroying inline to avoid
slow response times when sellers bulk-delete products.

---

### Push Notification Service

Located at `app/services/push_notification_service.rb`.

```ruby
class PushNotificationService
  def self.send(push_token, title, body)
    fcm = FCM.new(Rails.application.credentials.fcm_server_key)
    fcm.send([push_token], {
      notification: { title: title, body: body }
    })
  end
end
```

---

## 7. Frontend — Angular

### Angular Key Concepts Used

| Concept | Purpose |
|---------|---------|
| Standalone Components | Each component is self-contained — no NgModules needed |
| Angular Router | Page navigation with route guards for protection |
| HttpClient | All API calls to Rails backend |
| HTTP Interceptor | Automatically attaches JWT token to every request |
| Injectable Services | Shared logic for auth, cart, products, orders |
| Route Guards | `CanActivate` guards protect buyer and seller routes |
| RxJS Observables | Handle async API responses cleanly |
| Angular Forms | Reactive forms for login, register, product forms |

---

### Pages

#### Guest / Buyer pages (public + buyer access)

| Component | Route | Access |
|-----------|-------|--------|
| `HomeComponent` | `/` | All |
| `ProductsComponent` | `/products` | All |
| `ProductDetailComponent` | `/products/:id` | All |
| `BuyerLoginComponent` | `/buyer/login` | Guest only |
| `BuyerRegisterComponent` | `/buyer/register` | Guest only |
| `VerifyEmailComponent` | `/buyer/verify` | All (handles token query param) |
| `CartComponent` | `/buyer/cart` | Verified buyer |
| `OrdersComponent` | `/buyer/orders` | Verified buyer |
| `OrderDetailComponent` | `/buyer/orders/:id` | Verified buyer |

#### Seller pages (seller access only)

| Component | Route | Access |
|-----------|-------|--------|
| `SellerLoginComponent` | `/seller/login` | Guest only |
| `SellerRegisterComponent` | `/seller/register` | Guest only |
| `SellerOtpComponent` | `/seller/verify-otp` | Guest only (post-register) |
| `SellerForgotPasswordComponent` | `/seller/forgot-password` | Guest only |
| `SellerResetPasswordComponent` | `/seller/reset-password` | Guest only (reads ?token=) |
| `SellerDashboardComponent` | `/seller/dashboard` | Verified seller |
| `SellerProductsComponent` | `/seller/products` | Verified seller |
| `SellerProductFormComponent` | `/seller/products/new` | Verified seller |
| `SellerProductEditComponent` | `/seller/products/:id/edit` | Verified seller |
| `SellerCategoriesComponent` | `/seller/categories` | Verified seller |

---

### Services

#### `BuyerAuthService`
Injectable service. Stores buyer token and profile in `localStorage`.
Methods: `register()`, `login()`, `logout()`, `verify()`, `resendVerify()`, `updatePushToken()`, `isLoggedIn()`, `isVerified()`, `getCurrentBuyer()`

#### `SellerAuthService`
Injectable service. Stores seller token and profile in `localStorage`.
Stores pending registration email in `sessionStorage` during OTP flow.
Methods: `register()`, `login()`, `logout()`, `verifyOtp()`, `resendOtp()`,
`forgotPassword()`, `resetPassword()`, `isLoggedIn()`, `getCurrentSeller()`
Note: No `isVerified()` method — sellers are always verified once logged in.

OTP screen behaviour:
- After `register()` succeeds, store email in `sessionStorage` key `pending_seller_email`
- Navigate to `/seller/verify-otp`
- `SellerOtpComponent` reads email from `sessionStorage` on init
- Two `setInterval` timers: OTP expiry (600s) and resend cooldown (60s)
- Clear both intervals in `ngOnDestroy` to prevent memory leaks
- On timer hitting 0:00 → disable verify button, show "Resend Code" button
- On successful OTP verify → clear `sessionStorage`, store JWT, navigate to dashboard

#### `ProductService`
Methods: `getProducts(filters)`, `getProduct(id)`

#### `SellerProductService`
Methods: `createProduct(formData)`, `updateProduct(id, formData)`, `deleteProduct(id)`

#### `SellerCategoryService`
Methods: `getCategories()`, `getCategory(id)`, `createCategory(data)`, `deleteCategory(id)`, `getSuggestions(query)`

`getSuggestions(query)` is called via RxJS pipe in the category form component:
```typescript
searchControl.valueChanges.pipe(
  debounceTime(300),
  distinctUntilChanged(),
  filter(q => q.length >= 2),
  switchMap(q => this.categoryService.getSuggestions(q))
)
```
Component also shows a normalized name preview below the input:
`"We'll save this as: Phones"` — computed client-side before submitting.

#### `CartService`
Methods: `getCart()`, `addToCart(productId, quantity)`, `updateCartItem(id, quantity)`, `removeCartItem(id)`

#### `OrderService`
Methods: `placeOrder()`, `getOrders()`, `getOrder(id)`

#### `NotificationService`
Methods: `subscribeToRestock(productId)`, `unsubscribeFromRestock(id)`, `requestPushPermission()`

---

### HTTP Interceptor

Located at `src/app/interceptors/auth.interceptor.ts`.

Automatically attaches the JWT token to every outgoing request:

```typescript
// Checks localStorage for buyer or seller token
// Adds Authorization: Bearer <token> header to every HttpRequest
// Handles 401 responses by clearing storage and redirecting to login
```

Register it in `app.config.ts` using `provideHttpClient(withInterceptors([authInterceptor]))`.

---

### Route Guards

#### `BuyerAuthGuard`
Located at `src/app/guards/buyer-auth.guard.ts`.
Implements `CanActivate`. Checks `BuyerAuthService.isLoggedIn()` and `isVerified()`.
Redirects to `/buyer/login` if not logged in.
Shows alert/redirect if logged in but not verified.

#### `SellerAuthGuard`
Located at `src/app/guards/seller-auth.guard.ts`.
Implements `CanActivate`. Checks `SellerAuthService.isLoggedIn()`.
Redirects to `/seller/login` if no token found in localStorage.
No `isVerified()` check needed — sellers only exist after OTP confirmed.

#### `GuestGuard`
Located at `src/app/guards/guest.guard.ts`.
Prevents logged-in buyers/sellers from accessing login and register pages.
Redirects buyer to `/buyer/cart` and seller to `/seller/dashboard` if already logged in.

---

### Product Filters UI (`ProductsComponent`)

Show a filter panel with:
- Category dropdown — fetched from `GET /api/v1/categories`
- Min price input
- Max price input
- In stock toggle
- Sort dropdown: Newest, Price low to high, Price high to low, Name A-Z, Name Z-A

Use Angular `ReactiveFormsModule` with a `FormGroup` for the filter controls.
Subscribe to `valueChanges` on the form and call `ProductService.getProducts(filters)` on every change.

---

### Image Upload (Seller product form)

Use `<input type="file" accept="image/*">` in the seller product form component.
On file select, store the file reference.
On form submit, build a `FormData` object manually:

```typescript
const formData = new FormData()
formData.append('product[name]', this.form.value.name)
formData.append('product[price]', this.form.value.price)
formData.append('product[image]', this.selectedFile)
```

Send via `HttpClient.post()` — do NOT set `Content-Type` header manually. Angular will set it automatically with the correct multipart boundary.

---

### Push Notification Setup (Frontend)

In `src/app/firebase.ts`:
1. Initialize Firebase app using environment variables from `src/environments/environment.ts`
2. Get messaging instance
3. On buyer login, call `getToken(messaging, { vapidKey })` to get FCM push token
4. Send push token to Rails via `PATCH /api/v1/buyer/auth/push_token`
5. Listen for foreground messages via `onMessage(messaging, callback)`

Place `firebase-messaging-sw.js` in the `src/` root so Angular CLI copies it to `dist/` on build.

---

## 8. File & Folder Structure

### Backend
```
inventory_app/
├── app/
│   ├── controllers/
│   │   ├── application_controller.rb
│   │   └── api/
│   │       └── v1/
│   │           ├── buyer/
│   │           │   ├── auth_controller.rb
│   │           │   ├── carts_controller.rb
│   │           │   ├── cart_items_controller.rb
│   │           │   ├── orders_controller.rb
│   │           │   └── stock_notifications_controller.rb
│   │           ├── seller/
│   │           │   ├── auth_controller.rb
│   │           │   ├── products_controller.rb
│   │           │   └── categories_controller.rb
│   │           ├── categories_controller.rb       # public — index + show only
│   │           └── products_controller.rb         # public — index + show with filters
│   ├── jobs/
│   │   ├── restock_notification_job.rb
│   │   ├── cleanup_empty_categories_job.rb
│   │   └── cleanup_expired_registrations_job.rb   # daily cleanup of temp registrations
│   ├── mailers/
│   │   ├── application_mailer.rb
│   │   ├── buyer_mailer.rb
│   │   └── seller_mailer.rb
│   ├── middleware/
│   │   └── json_web_token.rb
│   ├── models/
│   │   ├── application_record.rb
│   │   ├── buyer.rb
│   │   ├── cart.rb
│   │   ├── cart_item.rb
│   │   ├── category.rb
│   │   ├── order.rb
│   │   ├── order_item.rb
│   │   ├── product.rb
│   │   ├── seller.rb
│   │   ├── stock_notification.rb
│   │   └── temporary_registration.rb          # holds pending seller registrations
│   ├── services/
│   │   └── push_notification_service.rb
│   └── views/
│       └── mailers/
│           ├── buyer_mailer/
│           │   ├── verification_email.html.erb
│           │   └── restock_notification.html.erb
│           └── seller_mailer/
│               ├── otp_email.html.erb              # OTP registration code
│               └── password_reset_email.html.erb   # forgot password link
├── config/
│   ├── application.rb
│   ├── credentials.yml.enc
│   ├── environments/
│   │   ├── development.rb
│   │   └── production.rb
│   ├── initializers/
│   │   ├── cors.rb
│   │   └── sidekiq.rb
│   ├── schedule.yml                   # sidekiq-cron — defines daily cleanup job schedule
│   ├── routes.rb
│   └── storage.yml
├── db/
│   ├── migrate/
│   │   ├── 001_create_sellers.rb                          # no verified col, has reset token cols
│   │   ├── 002_create_buyers.rb                           # has verified, verification_token cols
│   │   ├── 003_create_temporary_registrations.rb          # otp_code, attempt_count, last_sent_at
│   │   ├── 004_create_categories.rb                       # name, creator_id, usage_count
│   │   ├── 005_create_products.rb                         # includes inventory_count
│   │   ├── 006_create_active_storage_tables.rb            # auto-generated by rails active_storage:install
│   │   ├── 007_create_carts.rb
│   │   ├── 008_create_cart_items.rb
│   │   ├── 009_create_orders.rb
│   │   ├── 010_create_order_items.rb
│   │   └── 011_create_stock_notifications.rb
│   └── schema.rb
├── storage/
├── Gemfile
└── .env
```

### Frontend
```
inventory_frontend/
├── src/
│   ├── app/
│   │   ├── components/
│   │   │   ├── navbar/
│   │   │   │   ├── navbar.component.ts
│   │   │   │   └── navbar.component.html
│   │   │   ├── product-card/
│   │   │   │   ├── product-card.component.ts
│   │   │   │   └── product-card.component.html
│   │   │   ├── product-filters/
│   │   │   │   ├── product-filters.component.ts
│   │   │   │   └── product-filters.component.html
│   │   │   └── cart-item/
│   │   │       ├── cart-item.component.ts
│   │   │       └── cart-item.component.html
│   │   │
│   │   ├── pages/
│   │   │   ├── home/
│   │   │   │   └── home.component.ts
│   │   │   ├── products/
│   │   │   │   └── products.component.ts
│   │   │   ├── product-detail/
│   │   │   │   └── product-detail.component.ts
│   │   │   ├── buyer/
│   │   │   │   ├── buyer-login/
│   │   │   │   │   └── buyer-login.component.ts
│   │   │   │   ├── buyer-register/
│   │   │   │   │   └── buyer-register.component.ts
│   │   │   │   ├── verify-email/
│   │   │   │   │   └── verify-email.component.ts
│   │   │   │   ├── cart/
│   │   │   │   │   └── cart.component.ts
│   │   │   │   ├── orders/
│   │   │   │   │   └── orders.component.ts
│   │   │   │   └── order-detail/
│   │   │   │       └── order-detail.component.ts
│   │   │   └── seller/
│   │   │       ├── seller-login/
│   │   │       │   └── seller-login.component.ts
│   │   │       ├── seller-register/
│   │   │       │   └── seller-register.component.ts
│   │   │       ├── seller-otp/
│   │   │       │   └── seller-otp.component.ts
│   │   │       ├── seller-forgot-password/
│   │   │       │   └── seller-forgot-password.component.ts
│   │   │       ├── seller-reset-password/
│   │   │       │   └── seller-reset-password.component.ts
│   │   │       ├── seller-dashboard/
│   │   │       │   └── seller-dashboard.component.ts
│   │   │       ├── seller-products/
│   │   │       │   └── seller-products.component.ts
│   │   │       ├── seller-product-form/
│   │   │       │   └── seller-product-form.component.ts
│   │   │       ├── seller-product-edit/
│   │   │       │   └── seller-product-edit.component.ts
│   │   │       └── seller-categories/
│   │   │           └── seller-categories.component.ts
│   │   │
│   │   ├── services/
│   │   │   ├── buyer-auth.service.ts
│   │   │   ├── seller-auth.service.ts
│   │   │   ├── product.service.ts
│   │   │   ├── seller-product.service.ts
│   │   │   ├── seller-category.service.ts
│   │   │   ├── cart.service.ts
│   │   │   ├── order.service.ts
│   │   │   └── notification.service.ts
│   │   │
│   │   ├── guards/
│   │   │   ├── buyer-auth.guard.ts
│   │   │   ├── seller-auth.guard.ts
│   │   │   └── guest.guard.ts
│   │   │
│   │   ├── interceptors/
│   │   │   └── auth.interceptor.ts
│   │   │
│   │   ├── models/
│   │   │   ├── buyer.model.ts
│   │   │   ├── seller.model.ts
│   │   │   ├── product.model.ts
│   │   │   ├── category.model.ts
│   │   │   ├── cart.model.ts
│   │   │   └── order.model.ts
│   │   │
│   │   ├── app.routes.ts
│   │   ├── app.component.ts
│   │   ├── app.component.html
│   │   └── app.config.ts
│   │
│   ├── environments/
│   │   ├── environment.ts
│   │   └── environment.prod.ts
│   │
│   ├── firebase.ts
│   ├── firebase-messaging-sw.js
│   ├── index.html
│   ├── main.ts
│   └── styles.css
│
├── angular.json
├── package.json
├── tsconfig.json
└── .env
```

---

## 9. API Endpoints

### Public
```
GET  /api/v1/products                 list products (with filters)
GET  /api/v1/products/:id             single product detail
```

### Buyer Auth
```
POST   /api/v1/buyer/auth/register            register (account created unverified)
POST   /api/v1/buyer/auth/login               login with email + password
DELETE /api/v1/buyer/auth/logout              logout
GET    /api/v1/buyer/auth/verify              verify email via link token
POST   /api/v1/buyer/auth/resend_verify       resend verification link email
PATCH  /api/v1/buyer/auth/push_token          save FCM push token
```

### Seller Auth
```
POST   /api/v1/seller/auth/register           submit registration form
POST   /api/v1/seller/auth/verify_otp         submit 6-digit OTP code
POST   /api/v1/seller/auth/resend_otp         resend OTP (60s cooldown)
POST   /api/v1/seller/auth/login              login with email + password
DELETE /api/v1/seller/auth/logout             logout
POST   /api/v1/seller/auth/forgot_password    request password reset email
POST   /api/v1/seller/auth/reset_password     submit new password with token
```

### Buyer Features (verified buyer only)
```
GET    /api/v1/buyer/cart
POST   /api/v1/buyer/cart_items
PATCH  /api/v1/buyer/cart_items/:id
DELETE /api/v1/buyer/cart_items/:id
GET    /api/v1/buyer/orders
GET    /api/v1/buyer/orders/:id
POST   /api/v1/buyer/orders
POST   /api/v1/buyer/stock_notifications
DELETE /api/v1/buyer/stock_notifications/:id
```

### Public — Categories
```
GET  /api/v1/categories                      list all global categories
GET  /api/v1/categories/:id                  single category with products
```

### Seller Features (verified seller only)
```
GET    /api/v1/seller/categories             list all global categories
GET    /api/v1/seller/categories/:id         single category with products
GET    /api/v1/seller/categories/suggestions search suggestions (?q=elec)
POST   /api/v1/seller/categories             find or create category
DELETE /api/v1/seller/categories/:id         delete if usage_count is zero
POST   /api/v1/seller/products               create product
PATCH  /api/v1/seller/products/:id           update own product
DELETE /api/v1/seller/products/:id           delete own product
```

---

## 10. Business Logic Rules

### Seller Registration — OTP Rules
- Seller account is NEVER created until OTP is successfully verified
- OTP is a 6-digit numeric code generated with `rand(100000..999999).to_s`
- OTP expires 10 minutes after generation — server always re-validates expiry on submit
- Maximum 5 wrong OTP attempts — temp record destroyed on 5th failure, seller must re-register
- Resend OTP requires 60-second cooldown — enforced server-side via `last_sent_at`
- Each resend generates a new OTP and resets `attempt_count` to 0
- Old OTP is immediately invalid on resend — only latest code accepted
- Angular stores pending email in `sessionStorage` to restore OTP screen if tab is closed
- Frontend countdown timer is cosmetic only — server expiry is the source of truth
- Expired temp records are cleaned up daily by `CleanupExpiredRegistrationsJob`

### Seller Forgot Password Rules
- Available for sellers only — not implemented for buyers in this version
- Always return identical success message whether email exists or not (prevent enumeration)
- Reset token generated with `SecureRandom.urlsafe_base64(32)` — 256 bits entropy
- Reset token expires in 1 hour (shorter than OTP — password resets are higher risk)
- Each new forgot password request overwrites old token — previous reset links immediately invalid
- Reset token cleared immediately after successful password change — cannot be reused
- Password minimum 6 characters enforced on reset same as registration

### Products
- A product belongs to exactly one seller and one category
- A seller can only update or delete their own products
- A seller can assign ANY existing global category to their product
- `inventory_count` can never go below 0
- When a product is updated and `inventory_count` changes from 0 to > 0, trigger restock notification job
- Changing a product's category triggers `usage_count` update on both old and new category

### Categories

#### Ownership and Sharing
- Categories are global — any verified seller can use any existing category
- `creator_id` records who first created the category — for reference only, not for access control
- No seller owns a category exclusively — categories belong to the platform once created

#### Naming Convention (enforced by system)
- First letter uppercase, rest lowercase, always plural
- Applied automatically via `before_validation :normalize_name` using Rails `.pluralize`
- Examples: `"phone"` → `"Phones"`, `"watch"` → `"Watches"`, `"battery"` → `"Batteries"`
- Angular shows a preview: `"We'll save this as: Phones"` before seller submits
- Ensures `"Electronics"`, `"electronics"`, `"ELECTRONICS"` all resolve to same record

#### Creation Flow
- Seller submits category name → system normalizes it → `find_or_create_by(name:)`
- If normalized name already exists → return existing record (no duplicate created)
- If not exists → create new with `creator_id = @current_seller.id`, `usage_count = 0`
- Unique index on `name` (case insensitive) handles race conditions at DB level

#### Usage Count Tracking
- `usage_count` increments when a product is assigned to this category
- `usage_count` decrements when a product is deleted or switched to another category
- All increments and decrements happen via `after_create`, `after_destroy`, `after_update` callbacks on `Product`
- When a seller deletes multiple products at once (e.g. account deletion), cleanup runs via `CleanupEmptyCategoriesJob` in background — not inline

#### Auto-deletion
- When `usage_count` reaches zero, `CleanupEmptyCategoriesJob` is enqueued
- Job re-checks `usage_count` before deleting (race condition safety)
- Category is destroyed only if `usage_count == 0` at job execution time
- No manual deletion by sellers needed — system manages lifecycle automatically

#### Manual Deletion (optional)
- Seller may explicitly delete a category only if `usage_count == 0`
- Returns 422 with message if other products still reference the category
- Only the creator can attempt manual deletion

#### Suggestion API
- Endpoint: `GET /api/v1/seller/categories/suggestions?q=<query>`
- Minimum 2 characters required — returns empty array otherwise
- Two-pass search: starts-with matches ranked first, then contains matches
- All matches ordered by `usage_count DESC` — most popular shown first
- Returns maximum 5 results
- Angular debounces input by 300ms using RxJS `debounceTime` + `distinctUntilChanged` + `switchMap`
- Cancels in-flight requests if seller types again before response returns

### Cart
- One cart per buyer — auto-created on first item add
- Adding the same product twice increases quantity instead of creating a new row
- Quantity of any item cannot exceed product's `inventory_count`
- Cart is cleared after a successful order

### Orders
- Order status starts as `"pending"`
- Order placement runs in a database transaction
- `unit_price` in `order_items` is always a snapshot — never linked live to `products.price`
- `inventory_count` is decremented immediately on order placement

### Stock Notifications
- One notification subscription per buyer per product
- Notification is sent when `inventory_count` changes from 0 to greater than 0
- `notified_at` is set after notification is sent
- Buyer can subscribe again after being notified (create a new record or reset `notified_at`)

---

## 11. Notification System

### Email (Action Mailer)
- Developer must configure SMTP credentials in `.env` and `config/environments/development.rb`
- Emails are sent via Sidekiq background job — not inline in the request
- Buyer emails: verification link, restock notification
- Seller emails: OTP registration code, password reset link

### Push Notifications (FCM)
- Firebase project must be created by developer
- FCM server key stored in Rails credentials: `Rails.application.credentials.fcm_server_key`
- Firebase config for frontend stored in `src/environments/environment.ts` as `environment.firebase.*`
- `firebase-messaging-sw.js` must be placed in `src/` folder so Angular CLI copies it to `dist/` on build
- Push token is requested on buyer login and stored via `PATCH /api/v1/buyer/auth/push_token`
- Push notifications are sent inside `RestockNotificationJob` only if `buyer.push_token` is present

---

## 12. Image Upload

- Rails uses Active Storage with local disk storage in development
- One image per product via `has_one_attached :image`
- Product JSON response includes `image_url` field generated with `rails_blob_url(product.image)`
- Seller uploads image via multipart form data
- In `products_controller.rb`, permit `:image` in `product_params`
- CORS must allow all origins or `http://localhost:4200` specifically for image loading

---

## 13. Gems & Packages

### Backend — Gemfile
```ruby
gem "rails", "~> 8.1"
gem "mysql2"
gem "bcrypt"
gem "jwt"
gem "rack-cors"
gem "fcm"
gem "sidekiq"
gem "sidekiq-cron"          # for scheduling CleanupExpiredRegistrationsJob daily
gem "redis"
gem "letter_opener", group: :development
```

### Frontend — package.json dependencies
```json
{
  "dependencies": {
    "@angular/common": "^17.0.0",
    "@angular/compiler": "^17.0.0",
    "@angular/core": "^17.0.0",
    "@angular/forms": "^17.0.0",
    "@angular/platform-browser": "^17.0.0",
    "@angular/router": "^17.0.0",
    "firebase": "^10.0.0",
    "rxjs": "^7.8.0",
    "zone.js": "^0.14.0"
  },
  "devDependencies": {
    "@angular/cli": "^17.0.0",
    "@angular/compiler-cli": "^17.0.0",
    "typescript": "^5.2.0"
  }
}
```

---

## 14. Environment Variables

### Backend — `.env`
```
RAILS_MASTER_KEY=<your master key>
REDIS_URL=redis://localhost:6379/0
SMTP_ADDRESS=<your smtp host>
SMTP_PORT=587
SMTP_USERNAME=<your smtp username>
SMTP_PASSWORD=<your smtp password>
SMTP_FROM_EMAIL=noreply@inventoryapp.com
FRONTEND_URL=http://localhost:4200
```

### Frontend — `src/environments/environment.ts`
```typescript
export const environment = {
  production: false,
  apiUrl: 'http://localhost:3000',
  firebase: {
    apiKey: '',
    authDomain: '',
    projectId: '',
    messagingSenderId: '',
    appId: '',
    vapidKey: ''
  }
}
```

---

## 15. Setup Instructions

### Backend
```bash
# 1. Create Rails API app
rails new inventory_app --api --database=mysql

# 2. Install gems
bundle install

# 3. Configure database.yml with your MySQL credentials

# 4. Create and migrate database
bin/rails db:create
bin/rails db:migrate

# 5. Install Active Storage
bin/rails active_storage:install
bin/rails db:migrate

# 6. Add FCM server key to credentials
bin/rails credentials:edit
# add: fcm_server_key: <your_key>

# 7. Start Redis (required for Sidekiq)
redis-server

# 8. Start Sidekiq
bundle exec sidekiq

# 9. Start Rails server
bin/rails server
```

### Frontend
```bash
# 1. Install Angular CLI globally
npm install -g @angular/cli

# 2. Create Angular app
ng new inventory_frontend --routing --style=css --standalone

# 3. Install Firebase
cd inventory_frontend
npm install firebase

# 4. Fill in environment.ts with your values

# 5. Start dev server (runs on port 4200)
ng serve
```

---

## Notes for Claude Code Agent

- Build backend first, then frontend
- Write migrations in the exact order listed — order matters due to foreign keys
- All controllers must use `render json:` — no HTML views except mailer templates
- Always use database transactions for order placement
- Keep controllers thin — business logic belongs in models or service objects
- Test each endpoint with curl or Postman before moving to the next
- The `seller_id` foreign key must be on `products` table — NOT on `categories` table
- `categories` table uses `creator_id` (not `seller_id`) — just for tracking, not ownership
- Never share authentication logic between buyer and seller — keep them completely separate
- `product.image_url` should return `nil` gracefully if no image is attached
- CORS must be configured before testing from the Angular frontend — allow `http://localhost:4200`
- Angular uses `HttpClient` not Axios — all API calls return Observables, subscribe in components
- Use Angular standalone components — no NgModules
- Register `authInterceptor` in `app.config.ts` via `provideHttpClient(withInterceptors([authInterceptor]))`
- Route guards use `CanActivateFn` functional style (Angular 17+)
- All TypeScript model interfaces must match the Rails JSON response shape exactly
- Category `name` normalization must run `before_validation` in the model — not in the controller
- Use `find_or_create_by` for category creation — never plain `create`
- `CleanupEmptyCategoriesJob` must re-check `usage_count` before destroying — never destroy inline
- The `suggestions` action in categories controller must be defined BEFORE `show` in routes to avoid `:id` conflict
- Sellers do NOT have a `verified` column — they only exist in `sellers` table after OTP confirmed
- `temporary_registrations` stores pending seller data — never create a Seller record before OTP passes
- OTP attempt limit is 5 — destroy temp record on 5th failure, return 422 with clear message
- Resend OTP cooldown is 60 seconds — enforce via `last_sent_at` on server, not just frontend
- Forgot password always returns same response message regardless of email existence
- Reset token must be cleared immediately after successful password reset — set both fields to nil
- Angular `SellerOtpComponent` must use two separate `setInterval` timers — one for OTP expiry (600s) and one for resend cooldown (60s) — clear both in `ngOnDestroy`
- Frontend OTP timer is cosmetic — server `otp_expires_at` is always the source of truth
- `require_verified_seller!` is effectively just `authenticate_seller!` — no verified flag check needed since sellers only exist after OTP
- `config/routes.rb` is explicitly defined in the spec — follow it exactly, do not generate routes differently
- Seller `products_controller` must auto-assign `seller_id = @current_seller.id` on create — NEVER permit `seller_id` from params (security risk)
- Migration `006_create_active_storage_tables` is auto-generated by `bin/rails active_storage:install` — do NOT write it manually
- Write migrations 001-005 and 007-011 manually, run `bin/rails active_storage:install` for 006, then run `bin/rails db:migrate` once
- `inventory_count` is included directly in `005_create_products.rb` — there is no separate migration for it
