require "date"
require "minitest/autorun"
require_relative "../../app/services/payroll_attendance"

class PayrollAttendanceTest < Minitest::Test
  NORMAL = Date.new(2026, 12, 19) # Saturday
  THURSDAY = Date.new(2026, 12, 17)
  FRIDAY = Date.new(2026, 12, 18)

  def check_metrics(first_in, last_out, overtime:, deficit:, work: nil, date: NORMAL, **options)
    result = PayrollAttendance.metrics(date: date, first_in: first_in, last_out: last_out, **options)
    assert_equal overtime, result[:overtime], "#{date} #{first_in}–#{last_out}: OT"
    assert_equal deficit, result[:deficit], "#{date} #{first_in}–#{last_out}: deficit"
    assert_equal work, result[:work] unless work.nil?
    result
  end

  def test_requested_normal_day_examples
    check_metrics("08:30", "16:30", overtime: 0, deficit: 0, work: 480)
    check_metrics("09:00", "17:00", overtime: 0, deficit: 0, work: 480)
    check_metrics("09:20", "17:30", overtime: 30, deficit: 20, work: 490)
    check_metrics("08:20", "16:20", overtime: 10, deficit: 10, work: 480)
    check_metrics("09:14", "16:30", overtime: 0, deficit: 30, work: 436)
    check_metrics("08:40", "17:00", overtime: 20, deficit: 0, work: 500)
  end

  def test_grace_inclusive_and_cliff_from_nine
    check_metrics("09:01", "17:00", overtime: 0, deficit: 0)
    check_metrics("09:15", "17:00", overtime: 0, deficit: 0)
    check_metrics("09:16", "17:00", overtime: 0, deficit: 16)
    check_metrics("09:15", "17:15", overtime: 15, deficit: 0)
    check_metrics("08:45", "16:30", overtime: 0, deficit: 15)
    check_metrics("08:00", "18:00", overtime: 120, deficit: 0)
  end

  def test_thursday
    check_metrics("08:30", "12:30", date: THURSDAY, overtime: 0, deficit: 0, work: 240)
    check_metrics("09:00", "13:00", date: THURSDAY, overtime: 0, deficit: 0)
    check_metrics("09:15", "12:30", date: THURSDAY, overtime: 0, deficit: 30)
    check_metrics("09:20", "13:30", date: THURSDAY, overtime: 30, deficit: 20)
    check_metrics("08:20", "12:20", date: THURSDAY, overtime: 10, deficit: 10)
    check_metrics("08:40", "13:00", date: THURSDAY, overtime: 20, deficit: 0)
  end

  def test_off_days_and_incomplete_punches
    check_metrics("09:00", "14:00", date: FRIDAY, overtime: 300, deficit: 0, work: 300)
    check_metrics("09:00", "14:00", off_day: true, overtime: 300, deficit: 0)
    check_metrics("09:00", nil, date: FRIDAY, overtime: 0, deficit: 0, work: 0)
    check_metrics(nil, nil, overtime: 0, deficit: 480, work: 0)
    check_metrics(nil, "17:00", overtime: 0, deficit: 480, work: 0)
    check_metrics("09:00", "09:00", overtime: 0, deficit: 480, work: 0)
    check_metrics(nil, nil, date: THURSDAY, overtime: 0, deficit: 240)
  end

  def test_four_salary_types
    check_metrics("08:20", "16:20", pay_type: "fixed", overtime: 0, deficit: 0, work: 480)
    check_metrics("09:00", "14:00", pay_type: "fixed", off_day: true, overtime: 0, deficit: 0, work: 0)
    check_metrics("08:20", "16:20", pay_type: "fixed_with_overtime", overtime: 10, deficit: 0)
    check_metrics(nil, nil, pay_type: "fixed_with_overtime", overtime: 0, deficit: 0)
    check_metrics("09:20", "17:30", pay_type: "actual_hourly", overtime: 0, deficit: 0, work: 490)
    check_metrics("09:00", "14:00", pay_type: "actual_hourly", off_day: true, overtime: 0, deficit: 0, work: 300)
    check_metrics(nil, nil, pay_type: "actual_hourly", overtime: 0, deficit: 0, work: 0)
    check_metrics("22:00", "02:00", pay_type: "actual_hourly", overtime: 0, deficit: 0, work: 240)
  end

  def test_precise_deficit_intervals_for_leave_and_mission
    result = check_metrics("09:20", "16:30", overtime: 0, deficit: 50)
    assert_equal [[540, 560], [990, 1020]], result[:deficit_intervals]
    result = check_metrics("08:20", "16:20", overtime: 10, deficit: 10)
    assert_equal [[980, 990]], result[:deficit_intervals]
  end

  def test_exact_display
    assert_equal "0:10", PayrollAttendance.duration(10)
    assert_equal "0:20", PayrollAttendance.duration(20)
    assert_equal "163:05", PayrollAttendance.duration(9785)
  end
end
