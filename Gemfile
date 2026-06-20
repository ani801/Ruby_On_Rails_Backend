source "https://rubygems.org"

gem "rails", "~> 8.1.3"
gem "mysql2", "~> 0.5"
gem "puma", ">= 5.0"
gem "bcrypt", "~> 3.1.7"
gem "jwt"
gem "rack-cors"
gem "fcm"
gem "sidekiq"
gem "sidekiq-cron"
gem "redis"
gem "bootsnap", require: false
gem "tzinfo-data", platforms: %i[ windows jruby ]

group :development do
  gem "letter_opener"
end

group :development, :test do
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"
end
