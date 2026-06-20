class ApplicationMailer < ActionMailer::Base
  default from: ENV["SMTP_FROM_EMAIL"] || "noreply@inventoryapp.com"
  layout "mailer"
end
