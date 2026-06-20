class BuyerMailer < ApplicationMailer
  # Templates are full standalone HTML documents, so skip ApplicationMailer's
  # "mailer" layout to avoid double-wrapping them in another <html><body>.
  layout false

  # Sends the email-verification link a newly registered buyer must click to activate their account.
  def verification_email(buyer)
    @buyer      = buyer
    @verify_url = "http://localhost:4200/buyer/verify?token=#{buyer.verification_token}"
    Rails.logger.info("[BuyerMailer] Sending verification_email to buyer##{buyer.id}")
    mail(to: buyer.email, subject: "Verify your email")
  end

  # Sends a "back in stock" alert to a buyer who subscribed via StockNotification.
  def restock_notification(buyer, product)
    @buyer   = buyer
    @product = product
    Rails.logger.info("[BuyerMailer] Sending restock_notification to buyer##{buyer.id} for product##{product.id}")
    mail(to: buyer.email, subject: "#{product.name} is back in stock!")
  end
end
