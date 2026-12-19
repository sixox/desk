# All attendance calculations use local wall-clock minutes, not elapsed UTC time.
# The same calculator is used when generating and reviewing a monthly archive.
class PayrollAttendance
  START_MINUTE = 8 * 60 + 30
  LATEST_START = 9 * 60
  GRACE_END = 9 * 60 + 15
  DAY_MINUTES = 24 * 60

  def self.minute(value)
    match = /\A([01]?\d|2[0-3]):([0-5]\d)\z/.match(value.to_s.strip)
    match && (match[1].to_i * 60 + match[2].to_i)
  end

  def self.duration(minutes)
    minutes = minutes.to_i
    sign = minutes.negative? ? "-" : ""
    format("%s%d:%02d", sign, minutes.abs / 60, minutes.abs % 60)
  end

  def self.metrics(date:, first_in:, last_out:, off_day: false, pay_type: "hourly")
    required = date.thursday? ? 240 : 480
    off_day ||= date.friday?
    arrival = minute(first_in)
    departure = minute(last_out)
    complete = !arrival.nil? && !departure.nil?
    departure += DAY_MINUTES if complete && departure < arrival
    work = complete ? departure - arrival : 0

    # Fixed salary has no device-based adjustments. Actual-hourly attendance
    # is paid once, at the base hourly rate, even on an off day.
    return result(off_day ? 0 : required, 0, []) if pay_type == "fixed"
    return result(work, 0, []) if pay_type == "actual_hourly"
    return result(work, work, []) if off_day

    expected_start = complete ? [[arrival, START_MINUTE].max, LATEST_START].min : START_MINUTE
    expected_end = expected_start + required
    unless complete && work.positive?
      deficits = pay_type == "fixed_with_overtime" ? [] : [[expected_start, expected_end]]
      return result(work, 0, deficits)
    end

    # 09:01–09:15 is grace, but the expected end stays 17:00 / 13:00.
    # After grace expires, the deficit is measured from 09:00, not 09:15.
    deficits = []
    late_end = [arrival, expected_end].min
    if arrival > GRACE_END && late_end > expected_start
      deficits << [expected_start, late_end]
    end
    early_start = [departure, expected_start].max
    if early_start < expected_end
      deficits << [early_start, expected_end]
    end

    # Credit only actual attendance outside the expected shift.
    morning_ot = [[departure, expected_start].min - arrival, 0].max
    evening_ot = [departure - [arrival, expected_end].max, 0].max
    deficits = [] if pay_type == "fixed_with_overtime"
    result(work, morning_ot + evening_ot, deficits)
  end

  def self.result(work, overtime, intervals)
    { work: work, overtime: overtime, deficit: intervals.sum { |from, to| to - from },
      deficit_intervals: intervals }
  end
  private_class_method :result
end
