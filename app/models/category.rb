class Category < ApplicationRecord
  belongs_to :creator, class_name: "Seller", foreign_key: "creator_id", optional: true
  has_many :products, dependent: :nullify

  validates :name, presence: true, uniqueness: { case_sensitive: false }

  before_validation :normalize_name

  private

  # Forces every category name into a consistent canonical form (singular input becomes
  # plural, capitalized) so "phone", "Phone", and "PHONES" all collapse to the same row
  # instead of creating near-duplicate categories.
  def normalize_name
    return unless name.present?
    normalized = name.strip.downcase.capitalize
    self.name = normalized.pluralize
  end
end
