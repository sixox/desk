class SalaryArchive < ApplicationRecord
  belongs_to :user
  belongs_to :shamsi_month

  belongs_to :manager_confirmed_by, class_name: "User", optional: true

  has_many :days, class_name: "SalaryArchiveDay", dependent: :destroy

  enum status: { draft: 0, manager_confirmed: 1 }

  validates :user_id, uniqueness: { scope: :shamsi_month_id }

  # Existing archives predate the snapshot column; never reinterpret an old
  # monthly archive as actual-hourly when someone changes their profile.
  def effective_pay_type
    return pay_type_snapshot if pay_type_snapshot.present?
    legacy = user.salary_profile&.pay_type
    legacy == "actual_hourly" ? "hourly" : (legacy || "hourly")
  end

  def actual_hourly?
    pay_type_snapshot == "actual_hourly"
  end

  def payroll_base_amount(month_days)
    if actual_hourly?
      (hourly_rate.to_d * total_work_minutes.to_i / 60).round
    else
      ((total_salary.to_f / 30.0) * month_days).round
    end
  end

  # Preserve the existing manual-override convention in the payslip and CSV.
  def payroll_overtime_minutes
    return 0 if pay_type_snapshot == "fixed"
    manual_overtime_minutes.to_i.nonzero? || overtime_minutes.to_i
  end

  def payroll_deficit_minutes
    return 0 if no_dificit == true || %w[fixed fixed_with_overtime actual_hourly].include?(pay_type_snapshot)
    manual_deficit_minutes.to_i.nonzero? || deficit_minutes.to_i
  end

  def payroll_overtime_pay
    # Legacy confirmed archives retain their original two-decimal-hour calculation.
    return (payroll_overtime_minutes / 60.0).round(2) * hourly_rate.to_f * 1.4 if pay_type_snapshot.nil?
    hourly_rate.to_d * payroll_overtime_minutes * BigDecimal("1.4") / 60
  end

  def payroll_deficit_deduction
    return (payroll_deficit_minutes / 60.0).round(2) * hourly_rate.to_f if pay_type_snapshot.nil?
    hourly_rate.to_d * payroll_deficit_minutes / 60
  end

  def total_overtime_minutes_final
    (overtime_minutes.to_i + manual_overtime_minutes.to_i)
  end

  def total_deficit_minutes_final
    (deficit_minutes.to_i + manual_deficit_minutes.to_i)
  end

  def confirmed?
    manager_confirmed_at.present?
  end

  # -----------------------------
  # ✅ NEW: Accounting adjustments totals
  # -----------------------------
  def accounting_additions_total
    acc_add_1_amount.to_i + acc_add_2_amount.to_i
  end

  def accounting_deductions_total
    acc_ded_1_amount.to_i + acc_ded_2_amount.to_i + supplementary_insurance.to_i
  end

  # convenience for showing items (avoid empty titles)
  def accounting_addition_items
    items = []
    if acc_add_1_amount.to_i != 0 || acc_add_1_title.to_s.strip.present?
      items << [acc_add_1_title.to_s.strip, acc_add_1_amount.to_i]
    end
    if acc_add_2_amount.to_i != 0 || acc_add_2_title.to_s.strip.present?
      items << [acc_add_2_title.to_s.strip, acc_add_2_amount.to_i]
    end
    items
  end

  def accounting_deduction_items
    items = []
    if acc_ded_1_amount.to_i != 0 || acc_ded_1_title.to_s.strip.present?
      items << [acc_ded_1_title.to_s.strip, acc_ded_1_amount.to_i]
    end
    if acc_ded_2_amount.to_i != 0 || acc_ded_2_title.to_s.strip.present?
      items << [acc_ded_2_title.to_s.strip, acc_ded_2_amount.to_i]
    end
    # profile-based, stored in archive at accounting confirm
    if supplementary_insurance.to_i > 0
      items << ["بیمه تکمیلی", supplementary_insurance.to_i]
    end
    items
  end

  def recalculate_totals!
    self.total_work_minutes = days.sum(:work_minutes)
    self.overtime_minutes   = days.sum(:overtime_minutes)
    self.deficit_minutes    = days.sum(:deficit_minutes)
    save!
  end
end