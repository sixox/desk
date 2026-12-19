# app/models/salary_profile.rb
class SalaryProfile < ApplicationRecord
  belongs_to :user

  # Never renumber these values: existing profiles use 0 for full monthly attendance.
  enum pay_type: { hourly: 0, fixed: 1, fixed_with_overtime: 2, actual_hourly: 3 }

  PAY_TYPE_LABELS = {
    "hourly" => "ماهانه (محاسبه کامل)",
    "fixed" => "ثابت",
    "fixed_with_overtime" => "ثابت + اضافه‌کاری",
    "actual_hourly" => "ساعتی (کارکرد واقعی)"
  }.freeze

  validates :hourly_rate, numericality: { greater_than: 0 }, if: :actual_hourly?

  def supplementary_insurance_amount
    supplementary_insurance.to_i
  end

end
