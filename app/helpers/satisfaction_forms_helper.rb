module SatisfactionFormsHelper
  # The old six-point form stored the strongest agreement as 1, not 6.
  LEGACY_LABELS = { 6 => "کاملا مخالفم", 5 => "مخالفم", 4 => "تا حدودی مخالفم", 3 => "تا حدودی موافقم", 2 => "موافقم", 1 => "کاملا موافقم" }.freeze
  PULSE_LABELS = { 1 => "کاملاً مخالفم", 2 => "مخالفم", 3 => "نظری ندارم", 4 => "موافقم", 5 => "کاملاً موافقم", "skip" => "ترجیح می‌دهم پاسخ ندهم" }.freeze

  def satisfaction_named_access?
    current_user.admin? || (current_user.hr? && current_user.is_manager == true)
  end

  def satisfaction_hr_manager?
    current_user.hr? && current_user.is_manager == true
  end

  def satisfaction_archive_key(year, half)
    [year, half].map { |v| v.nil? ? "unknown" : v.to_s }.join(":")
  end

  def satisfaction_archive_label(year, half)
    "#{year || 'Unknown year'} | #{half == 1 ? 'First Half' : half == 2 ? 'Second Half' : "Period #{half || 'unknown'}"}"
  end

  def satisfaction_legacy_label(value)
    value.nil? ? "بدون پاسخ" : LEGACY_LABELS.fetch(value, "Unknown rating (#{value})")
  end

  def satisfaction_pulse_label(value)
    value.nil? ? "بدون پاسخ" : PULSE_LABELS.fetch(value, value.to_s)
  end
end
