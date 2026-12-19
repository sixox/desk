require "set"
require "time"
require "json"

# Read-only live attendance preview. Never builds/saves a salary archive.
class MemberAttendanceCalendar
  attr_reader :month, :today, :days, :start_date, :end_date, :archive, :pay_type

  def initialize(user:, month:, today:)
    @user = user
    @month = month
    @today = today
    # If the administrator has not registered this Shamsi month, preserve
    # calendar-based request entry using the current Gregorian month instead.
    @start_date = month&.start_at&.to_date || today.beginning_of_month
    @end_date = month&.end_at&.to_date || today.end_of_month
    @archive = month && user.salary_archives.includes(:days).find_by(shamsi_month_id: month.id)
    @pay_type = archive&.effective_pay_type || user.salary_profile&.pay_type
    @days = build_days
  end

  def finalized?
    month&.finalized? == true
  end

  def totals
    days.select { |day| day[:calculated] }.each_with_object({work: 0, overtime: 0, deficit: 0}) do |day, totals|
      totals.each_key { |key| totals[key] += day[:metrics][key].to_i }
    end
  end

  private

  def accounting_confirmed?
    archive && (archive.accounting_confirmed? || archive.accounting_confirmed_at.present?)
  end

  def build_days
    date_range = start_date..end_date
    time_start = start_date.beginning_of_day
    time_end = end_date.end_of_day
    manual = @user.manual_entries.where(occurred_at: time_start..time_end).order(:id).group_by { |entry| entry.occurred_at.to_date }
    remote = @user.remote_days.where(date: date_range).order(:id).index_by(&:date)
    overtime = @user.overtime_entries.where(date: date_range).group_by(&:date)
    vacations = @user.vacations.where("start_at <= ? AND end_at >= ?", time_end, time_start).to_a
    missions = @user.missions.where("start_at <= ? AND end_at >= ?", time_end, time_start).to_a
    archived_days = archive ? archive.days.index_by(&:work_date) : {}
    off_days = month ? month.off_dates.to_set : Set.new
    global_remote = month ? month.shamsi_month_remote_days.pluck(:day).map(&:to_date).to_set : Set.new
    device = finalized? || accounting_confirmed? ? {} : device_clocks(time_start, time_end)

    date_range.map do |date|
      row = archived_days[date]
      manual_entries = manual.fetch(date, [])
      day_vacations = vacations.select { |record| date.between?(record.start_at.to_date, record.end_at.to_date) }
      day_missions = missions.select { |record| date.between?(record.start_at.to_date, record.end_at.to_date) }
      day_overtime = overtime.fetch(date, [])
      off_day = date.friday? || off_days.include?(date)
      is_global_remote = global_remote.include?(date)

      clocks = device.fetch(date, []).sort
      entry = manual_entries.reverse.find(&:is_entry)
      exit_entry = manual_entries.reverse.find { |record| !record.is_entry }
      first_in = entry&.occurred_at&.strftime("%H:%M") || clocks.first
      last_out = exit_entry&.occurred_at&.strftime("%H:%M") || (clocks.size >= 2 ? clocks.last : nil)
      last_out = clocks.first if clocks.size == 1 && entry && !exit_entry && clocks.first > first_in

      # Finalized payroll is authoritative. Never recompute historical values.
      # For a live month with an existing reviewed row, display the saved values
      # once accounting has confirmed it; otherwise use live attendance.
      archived = row && (finalized? || accounting_confirmed?)
      if archived
        first_in = row.first_in_at
        last_out = row.last_out_at
        metrics = {work: row.work_minutes.to_i, overtime: row.overtime_minutes.to_i, deficit: row.deficit_minutes.to_i}
      else
        metrics = nil
        # The current day is still in progress. Do not mark an uncompleted workday
        # or any future date as a shortage before the user has left.
        complete = first_in.present? && last_out.present?
        eligible = month.present? && !finalized? && !accounting_confirmed? && pay_type.present? && (date < today || (date == today && complete))
        if eligible
          metrics = preview_metrics(date, first_in, last_out, off_day, is_global_remote,
            remote[date], day_vacations, day_missions, day_overtime, row)
        end
      end

      {date: date, first_in: first_in, last_out: last_out, metrics: metrics || {},
       calculated: metrics.present?, archived: !!archived, off: off_day,
       global_remote: is_global_remote, remote: remote[date], manual: manual_entries,
       vacations: day_vacations, missions: day_missions, overtime: day_overtime,
       future: date > today, incomplete: first_in.present? != last_out.present?}
    end
  end

  def device_clocks(time_start, time_end)
    mapping = @user.wdms_employee_mapping
    return {} unless mapping&.emp_code.present?
    clocks = Hash.new { |hash, key| hash[key] = [] }
    # Use the same raw wall clock used by SalaryArchiveBuilder. The indexed
    # occurred_at query covers an extra day on either side for timezone offsets.
    WdmsTransaction.where(emp_code: mapping.emp_code,
      occurred_at: (time_start - 1.day)..(time_end + 1.day)).find_each do |tx|
      begin
        raw = tx.raw_payload.is_a?(String) ? JSON.parse(tx.raw_payload) : tx.raw_payload
        time = Time.strptime(raw.fetch("action_time"), "%Y-%m-%d %H:%M:%S")
        clocks[time.to_date] << time.strftime("%H:%M") if time.to_date.between?(start_date, end_date)
      rescue JSON::ParserError, KeyError, TypeError, ArgumentError, NoMethodError
        # One malformed device row should not break a read-only profile.
        next
      end
    end
    clocks
  end

  def preview_metrics(date, first_in, last_out, off_day, global_remote, remote, vacations, missions, overtime, row)
    metrics = PayrollAttendance.metrics(date: date, first_in: first_in, last_out: last_out,
      off_day: off_day, pay_type: pay_type)
    return metrics if pay_type == "fixed"

    # Existing manager review credits confirmed OvertimeEntry records separately.
    approved_overtime = overtime.select { |entry| entry.confirmed == true }.sum { |entry| (entry.hours.to_f * 60).round }
    review_vacation = vacations.last
    confirmed_daily = review_vacation && !review_vacation.hourly? && review_vacation.confirm == true
    rejected_remote = remote && remote.confirmed == false && !global_remote
    if pay_type == "actual_hourly"
      return metrics.merge(overtime: (confirmed_daily || rejected_remote) ? 0 : approved_overtime)
    end
    return metrics.merge(deficit: 0, overtime: 0) if confirmed_daily
    return metrics.merge(deficit: 0, overtime: approved_overtime) if global_remote || remote&.confirmed == true
    if rejected_remote
      required = off_day || pay_type == "fixed_with_overtime" ? 0 : (date.thursday? ? 240 : 480)
      return metrics.merge(deficit: required, overtime: 0)
    end

    if pay_type == "hourly" && !off_day
      midnight = date.in_time_zone
      coverage = if review_vacation&.hourly? && review_vacation.confirm == true
        vacations.select { |vac| vac.hourly? && vac.confirm != false }.map { |vac| [vac.start_at, vac.end_at] }
      else
        []
      end
      coverage.concat(missions.map { |mission| [mission.start_at, mission.end_at] })
      intersections = metrics[:deficit_intervals].flat_map do |from, to|
        coverage.filter_map do |cover_start, cover_end|
          clipped_start = [midnight + from * 60, cover_start].max
          clipped_end = [midnight + to * 60, cover_end].min
          [clipped_start, clipped_end] if clipped_end > clipped_start
        end
      end
      merged = intersections.sort_by(&:first).each_with_object([]) do |(from, to), list|
        if list.empty? || from > list.last[1]
          list << [from, to]
        else
          list.last[1] = [list.last[1], to].max
        end
      end
      covered = merged.sum { |from, to| ((to - from) / 60.0).round }
      metrics[:deficit] = [[metrics[:deficit] - covered, 0].max - row&.manual_adjust_minutes.to_i, 0].max
    end
    metrics.merge(overtime: metrics[:overtime] + approved_overtime)
  end
end
