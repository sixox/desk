# Standalone tests: ruby test/services/member_attendance_calendar_test.rb
require "minitest/autorun"
require "date"
require "ostruct"
require_relative "../../app/services/payroll_attendance"
require_relative "../../app/services/member_attendance_calendar"

class MemberAttendanceCalendarTest < Minitest::Test
  VacationRecord = Struct.new(:hourly?, :confirm, :start_at, :end_at)
  RemoteRecord = Struct.new(:confirmed)
  MissionRecord = Struct.new(:start_at, :end_at)
  OvertimeRecord = Struct.new(:hours, :confirmed)
  ArchiveRow = Struct.new(:manual_adjust_minutes)

  def day
    date = Date.new(2026, 12, 19)
    date.define_singleton_method(:in_time_zone) { Time.utc(year, month, day) }
    date
  end

  def clock(hour, minute = 0)
    Time.utc(2026, 12, 19, hour, minute)
  end

  def preview(type: "hourly", entry: "09:20", exit_at: "17:30", date: day,
              off: false, global_remote: false, remote: nil, vacations: [],
              missions: [], overtime: [], row: nil)
    service = MemberAttendanceCalendar.allocate
    service.instance_variable_set(:@pay_type, type)
    service.send(:preview_metrics, date, entry, exit_at, off, global_remote, remote,
                 vacations, missions, overtime, row)
  end

  def test_flexible_attendance_consistent_with_payroll
    result = preview
    assert_equal 490, result[:work]
    assert_equal 20, result[:deficit]
    assert_equal 30, result[:overtime]
    result = preview(entry: "08:40", exit_at: "17:00")
    assert_equal 20, result[:overtime]
    assert_equal 0, result[:deficit]
    result = preview(entry: "09:14", exit_at: "16:30")
    assert_equal 30, result[:deficit]
    assert_equal 0, result[:overtime]
  end

  def test_hourly_leave_and_mission_only_cover_actual_deficit_once
    leave = VacationRecord.new(true, true, clock(9), clock(9, 15))
    mission = MissionRecord.new(clock(9, 10), clock(9, 18))
    result = preview(vacations: [leave], missions: [mission])
    assert_equal 2, result[:deficit]
    assert_equal 30, result[:overtime]
    assert_equal 0, preview(vacations: [leave], missions: [mission], row: ArchiveRow.new(3))[:deficit]
    assert_equal 5, preview(vacations: [leave], missions: [mission], row: ArchiveRow.new(-3))[:deficit]
  end

  def test_pending_or_rejected_leave_does_not_override_attendance
    [nil, false].each do |status|
      leave = VacationRecord.new(false, status, clock(8, 30), clock(16, 30))
      assert_equal 20, preview(vacations: [leave])[:deficit]
    end
  end

  def test_approved_daily_leave_and_remote
    leave = VacationRecord.new(false, true, clock(8, 30), clock(16, 30))
    assert_equal [0, 0], preview(vacations: [leave], overtime: [OvertimeRecord.new(1, true)]).values_at(:deficit, :overtime)
    assert_equal [0, 60], preview(remote: RemoteRecord.new(true), overtime: [OvertimeRecord.new(1, true)]).values_at(:deficit, :overtime)
    assert_equal [480, 0], preview(remote: RemoteRecord.new(false)).values_at(:deficit, :overtime)
    assert_equal [0, 60], preview(global_remote: true, remote: RemoteRecord.new(false), overtime: [OvertimeRecord.new(1, true)]).values_at(:deficit, :overtime)
  end

  def test_salary_profile_types
    assert_equal [480, 0, 0], preview(type: "fixed", entry: nil, exit_at: nil).values_at(:work, :deficit, :overtime)
    assert_equal [490, 0, 30], preview(type: "fixed_with_overtime").values_at(:work, :deficit, :overtime)
    assert_equal [490, 0, 0], preview(type: "actual_hourly").values_at(:work, :deficit, :overtime)
    assert_equal [490, 0, 60], preview(type: "actual_hourly", overtime: [OvertimeRecord.new(1, true)]).values_at(:work, :deficit, :overtime)
    assert_equal [490, 0, 490], preview(off: true).values_at(:work, :deficit, :overtime)
  end

  def test_only_confirmed_overtime_is_added
    result = preview(overtime: [OvertimeRecord.new(0.5, true), OvertimeRecord.new(2, false)])
    assert_equal 60, result[:overtime]
  end
end
