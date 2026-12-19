class MemberDocument < ApplicationRecord
  belongs_to :user
  has_many_attached :files

  CATEGORIES = {
    "national_card_front" => "کارت ملی — روی کارت",
    "national_card_back" => "کارت ملی — پشت کارت",
    "birth_certificate_first" => "شناسنامه — صفحه اول",
    "birth_certificate_notes" => "شناسنامه — صفحات توضیحات",
    "birth_certificate_children" => "شناسنامه — صفحات فرزندان",
    "portrait" => "عکس پرسنلی",
    "education" => "آخرین مدرک تحصیلی",
    "military_service" => "کارت پایان خدمت یا معافیت"
  }.freeze
  OPTIONAL = %w[birth_certificate_notes birth_certificate_children military_service].freeze
  IMAGE_TYPES = %w[image/jpeg image/png image/webp image/heic image/heif].freeze
  FILE_TYPES = (IMAGE_TYPES + %w[application/pdf]).freeze
  MAX_BYTES = 10.megabytes
  MAX_FILES = 20

  validates :category, inclusion: { in: CATEGORIES.keys }, uniqueness: { scope: :user_id }
  validate :applicability_allowed

  def optional?
    OPTIONAL.include?(category)
  end

  def complete?
    files.attached? || (optional? && not_applicable?)
  end

  def self.types_for(category)
    category == "portrait" ? IMAGE_TYPES : FILE_TYPES
  end

  private

  def applicability_allowed
    errors.add(:not_applicable, "برای این مدرک مجاز نیست") if not_applicable? && !optional?
    errors.add(:not_applicable, "ابتدا فایل‌های ثبت‌شده را حذف کنید") if not_applicable? && files.attached?
  end
end
